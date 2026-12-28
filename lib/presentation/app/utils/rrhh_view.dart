import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sucursal_vista.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/rrhh_pdf.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

// ---------------------------------------------------------------------------
// MÓDULO "RECURSOS HUMANOS"
// Hoy (asistencia con foto) · Personal · Pagos · Planilla · Ajustes
// Pensado para el cajero: botones grandes, pasos cortos y avisos claros.
// ---------------------------------------------------------------------------

class _Err implements Exception {
  _Err(this.m);
  final String m;
  @override
  String toString() => m;
}

class _Api {
  _Api(BuildContext c) {
    final u = c.read<Preferences>().token;
    usuarioId = u?.id ?? 0;
    final s = u?.sucursal?.id;
    sucursalId = s == null ? 0 : (int.tryParse(s.toString()) ?? 0);
    usuarioNombre = '${u?.nombre ?? ''} ${u?.apellido ?? ''}'.trim();
    dio = crearDio(BaseOptions(
      baseUrl: endPointPrincipal,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 120),
      headers: {
        'x-usuario-id': usuarioId.toString(),
        'x-usuario-nombre': Uri.encodeComponent(usuarioNombre),
      },
    ));
  }

  late final Dio dio;
  late final int usuarioId;
  late final int sucursalId;
  late final String usuarioNombre;

  dynamic _cuerpo(Response r) {
    final d = r.data;
    return d is Map ? d['body'] : d;
  }

  _Err _error(Object e) {
    if (e is DioException) {
      final data = e.response?.data;
      if (data is Map && data['message'] != null) {
        final m = data['message'];
        return _Err(m is List ? m.join('\n') : m.toString());
      }
      if (e.type == DioExceptionType.connectionError || e.type == DioExceptionType.connectionTimeout) {
        return _Err('No hay conexión con el servidor. Revisa tu internet.');
      }
      return _Err(e.message ?? 'Error de conexión');
    }
    return _Err(e.toString());
  }

  Future<dynamic> get(String path, [Map<String, dynamic>? q]) async {
    try {
      return _cuerpo(await dio.get(path, queryParameters: q));
    } catch (e) {
      throw _error(e);
    }
  }

  Future<dynamic> send(String metodo, String path, Map<String, dynamic> datos, {String? archivo, String? firma}) async {
    try {
      final limpio = <String, dynamic>{...datos}..removeWhere((k, v) => v == null);
      Response r;
      if (archivo != null || firma != null) {
        final form = FormData.fromMap({
          ...limpio.map((k, v) => MapEntry(k, v.toString())),
          if (archivo != null) 'archivo': await MultipartFile.fromFile(archivo, filename: archivo.split('/').last),
          if (firma != null) 'firma': await MultipartFile.fromFile(firma, filename: 'firma.png'),
        });
        r = await dio.request(path, data: form, options: Options(method: metodo));
      } else {
        r = await dio.request(path, data: limpio, options: Options(method: metodo));
      }
      return _cuerpo(r);
    } catch (e) {
      throw _error(e);
    }
  }

  Future<dynamic> post(String p, Map<String, dynamic> d, {String? archivo, String? firma}) => send('POST', p, d, archivo: archivo, firma: firma);

  Future<Uint8List?> bytes(String? url) async {
    if (url == null || url.isEmpty) return null;
    try {
      final r = await dio.get<List<int>>('/$url', options: Options(responseType: ResponseType.bytes));
      return r.data == null ? null : Uint8List.fromList(r.data!);
    } catch (_) {
      return null;
    }
  }
  Future<dynamic> put(String p, Map<String, dynamic> d) => send('PUT', p, d);
  Future<dynamic> borrar(String p) => send('DELETE', p, {});
}

// ------------------------------- utilidades --------------------------------
String _money(num? v) => 'S/ ${NumberFormat('#,##0.00').format(v ?? 0)}';
Map<String, dynamic> _mapa(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _lista(dynamic v) =>
    v is List ? v.map((e) => Map<String, dynamic>.from(e as Map)).toList() : <Map<String, dynamic>>[];
String _nombreDe(Map t) => '${t['nombres'] ?? ''} ${t['apellidos'] ?? ''}'.trim();
String _hoy() => DateFormat('yyyy-MM-dd').format(DateTime.now());
String _mesActual() => DateFormat('yyyy-MM').format(DateTime.now());
String _hora(dynamic iso) {
  if (iso == null) return '--:--';
  final d = DateTime.tryParse(iso.toString())?.toLocal();
  return d == null ? '--:--' : DateFormat('HH:mm').format(d);
}

String _fechaCorta(dynamic iso) {
  final d = DateTime.tryParse(iso?.toString() ?? '')?.toLocal();
  return d == null ? '' : DateFormat('dd/MM/yyyy').format(d);
}

String _mesTexto(String periodo) {
  final d = DateTime.tryParse('$periodo-01');
  if (d == null) return periodo;
  const m = ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'];
  return '${m[d.month - 1]} ${d.year}';
}

String _mesMas(String periodo, int delta) {
  final d = DateTime.parse('$periodo-01');
  return DateFormat('yyyy-MM').format(DateTime(d.year, d.month + delta, 1));
}

void _aviso(BuildContext c, String m, {bool error = false}) {
  ScaffoldMessenger.of(c).hideCurrentSnackBar();
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(
    content: Text(m),
    backgroundColor: error ? Colors.red.shade700 : Colors.green.shade700,
    duration: Duration(seconds: error ? 6 : 3),
  ));
}

Future<bool> _confirmar(BuildContext c, String titulo, String texto, {String si = 'Sí, continuar', Color? color}) async {
  final r = await showDialog<bool>(
    context: c,
    builder: (_) => AlertDialog(
      title: Text(titulo),
      content: Text(texto),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(
          style: color == null ? null : FilledButton.styleFrom(backgroundColor: color),
          onPressed: () => Navigator.pop(c, true),
          child: Text(si),
        ),
      ],
    ),
  );
  return r ?? false;
}

Future<String?> _pedirTexto(BuildContext c, String titulo, {String? hint, String inicial = '', TextInputType? tipo}) async {
  final ctl = TextEditingController(text: inicial);
  final r = await showDialog<String>(
    context: c,
    builder: (_) => AlertDialog(
      title: Text(titulo),
      content: TextField(controller: ctl, autofocus: true, keyboardType: tipo, decoration: InputDecoration(hintText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: const Text('Aceptar')),
      ],
    ),
  );
  return r;
}

/// Toma una foto con la cámara (o elige de la galería). Devuelve la ruta del archivo.
Future<String?> _foto(BuildContext c, {bool selfie = false, bool soloCamara = false}) async {
  ImageSource? fuente = ImageSource.camera;
  if (!soloCamara) {
    fuente = await showModalBottomSheet<ImageSource>(
      context: c,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera), title: const Text('Tomar foto ahora'), onTap: () => Navigator.pop(c, ImageSource.camera)),
          ListTile(leading: const Icon(Icons.photo_library), title: const Text('Elegir de la galería'), onTap: () => Navigator.pop(c, ImageSource.gallery)),
        ]),
      ),
    );
  }
  if (fuente == null) return null;
  final f = await ImagePicker().pickImage(
    source: fuente,
    imageQuality: 70,
    maxWidth: 1600,
    preferredCameraDevice: selfie ? CameraDevice.front : CameraDevice.rear,
  );
  return f?.path;
}

/// Archivo cualquiera (foto o PDF) para el legajo.
Future<String?> _archivo(BuildContext c) async {
  final op = await showModalBottomSheet<String>(
    context: c,
    builder: (_) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.photo_camera), title: const Text('Tomar foto del documento'), onTap: () => Navigator.pop(c, 'cam')),
        ListTile(leading: const Icon(Icons.photo_library), title: const Text('Elegir foto de la galería'), onTap: () => Navigator.pop(c, 'gal')),
        ListTile(leading: const Icon(Icons.picture_as_pdf), title: const Text('Elegir un PDF u otro archivo'), onTap: () => Navigator.pop(c, 'pdf')),
      ]),
    ),
  );
  if (op == null) return null;
  if (op == 'pdf') {
    final r = await FilePicker.platform.pickFiles();
    return (r == null || r.files.isEmpty) ? null : r.files.first.path;
  }
  final f = await ImagePicker().pickImage(source: op == 'cam' ? ImageSource.camera : ImageSource.gallery, imageQuality: 75, maxWidth: 2000);
  return f?.path;
}

String _urlArchivo(String url) => '$endPointPrincipal/$url';
bool _esImagen(String url) {
  final u = url.toLowerCase();
  return u.endsWith('.jpg') || u.endsWith('.jpeg') || u.endsWith('.png') || u.endsWith('.webp') || u.endsWith('.heic');
}

Future<void> _verArchivo(BuildContext c, String? url, {String titulo = ''}) async {
  if (url == null || url.isEmpty) return;
  if (_esImagen(url)) {
    await showDialog(
      context: c,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (titulo.isNotEmpty) Padding(padding: const EdgeInsets.all(10), child: Text(titulo, style: const TextStyle(fontWeight: FontWeight.bold))),
          Flexible(
            child: InteractiveViewer(
              child: Image.network(_urlArchivo(url), fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(padding: EdgeInsets.all(24), child: Text('No se pudo cargar la imagen'))),
            ),
          ),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cerrar')),
        ]),
      ),
    );
  } else {
    await launchUrl(Uri.parse(_urlArchivo(url)), mode: LaunchMode.externalApplication);
  }
}

Widget _avatar(Map t, {double r = 24}) {
  final url = t['fotoUrl']?.toString();
  final ini = (_nombreDe(t).isEmpty ? '?' : _nombreDe(t)[0]).toUpperCase();
  return CircleAvatar(
    radius: r,
    backgroundColor: Colors.blueGrey.shade100,
    backgroundImage: (url != null && url.isNotEmpty && _esImagen(url)) ? NetworkImage(_urlArchivo(url)) : null,
    child: (url != null && url.isNotEmpty && _esImagen(url)) ? null : Text(ini, style: TextStyle(fontSize: r * 0.8, color: Colors.blueGrey.shade800)),
  );
}

const _vinculoTxt = {'PLANILLA': 'En planilla', 'POR_DIAS': 'Por días', 'LOCACION': 'Recibo por honorarios'};
/// Pregunta qué parte del día trabajó: una fracción (½, ¼, ¾, otra) o las horas exactas.
/// Devuelve {'fraccion': x} o {'horas': h}
Future<Map<String, double>?> _pedirFraccion(BuildContext c) async {
  final ctl = TextEditingController();
  final horasCtl = TextEditingController();
  final r = await showDialog<Map<String, double>>(
    context: c,
    builder: (_) => AlertDialog(
      title: const Text('¿Cuánto trabajó ese día?'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in const [['Medio día (½)', 0.5], ['Un cuarto (¼)', 0.25], ['Tres cuartos (¾)', 0.75]])
              ActionChip(label: Text(o[0] as String), onPressed: () => Navigator.pop(c, {'fraccion': o[1] as double})),
          ]),
          const SizedBox(height: 14),
          const Text('O escribe cuántas HORAS trabajó (se paga lo proporcional a su jornada):', style: TextStyle(fontSize: 12, color: Colors.black54)),
          TextField(controller: horasCtl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(hintText: 'Ej: 5', suffixText: 'horas')),
          const SizedBox(height: 10),
          const Text('O escribe otra parte del día (entre 0.1 y 0.9):', style: TextStyle(fontSize: 12, color: Colors.black54)),
          TextField(controller: ctl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(hintText: 'Ej: 0.4')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            final h = double.tryParse(horasCtl.text.trim().replaceAll(',', '.'));
            if (h != null && h > 0) {
              Navigator.pop(c, {'horas': h});
              return;
            }
            final v = double.tryParse(ctl.text.trim().replaceAll(',', '.'));
            if (v == null || v <= 0 || v >= 1) return;
            Navigator.pop(c, {'fraccion': v});
          },
          child: const Text('Usar este'),
        ),
      ],
    ),
  );
  return r;
}

const _estadoAsisTxt = {
  'SIN_MARCA': 'Sin marca',
  'PRESENTE': 'Presente',
  'TARDANZA': 'Tardanza',
  'FALTA': 'Faltó',
  'FALTA_JUSTIFICADA': 'Falta justificada',
  'PERMISO': 'Permiso',
  'VACACIONES': 'Vacaciones',
  'DESCANSO_MEDICO': 'Descanso médico',
  'FERIADO': 'Feriado',
  'DESCANSO': 'Descanso',
  'MEDIO_DIA': 'Medio día',
};
Color _colorAsis(String e) {
  switch (e) {
    case 'PRESENTE':
      return Colors.green.shade700;
    case 'TARDANZA':
      return Colors.orange.shade800;
    case 'FALTA':
      return Colors.red.shade700;
    case 'MEDIO_DIA':
      return Colors.amber.shade800;
    default:
      return Colors.blueGrey.shade600;
  }
}

Widget _esperaW() => const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()));

Widget _errorBox(String msg, VoidCallback reintentar) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.error_outline, size: 40, color: Colors.red),
          const SizedBox(height: 8),
          Text(msg, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          FilledButton(onPressed: reintentar, child: const Text('Reintentar')),
        ]),
      ),
    );

Widget _seccion(String titulo, {List<Widget> children = const [], Widget? accion, IconData? icono, bool plegable = false, bool abierta = true}) {
  final tituloW = Row(children: [
    if (icono != null) Padding(padding: const EdgeInsets.only(right: 8), child: Icon(icono, size: 20, color: Colors.blueGrey)),
    Expanded(child: Text(titulo, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold))),
  ]);
  if (!plegable) {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: tituloW), if (accion != null) accion]),
          const SizedBox(height: 6),
          ...children,
        ]),
      ),
    );
  }
  return Card(
    margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
    child: Builder(
      builder: (c) => Theme(
        data: Theme.of(c).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: abierta,
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          title: tituloW,
          children: [if (accion != null) Align(alignment: Alignment.centerRight, child: accion), ...children],
        ),
      ),
    ),
  );
}

Future<String?> _pickFecha(BuildContext c, {String? inicial, DateTime? min, DateTime? max}) async {
  final ini = DateTime.tryParse(inicial ?? '') ?? DateTime.now();
  final d = await showDatePicker(
    context: c,
    initialDate: ini,
    firstDate: min ?? DateTime(2000),
    lastDate: max ?? DateTime(2100),
    helpText: 'Elige la fecha',
  );
  return d == null ? null : DateFormat('yyyy-MM-dd').format(d);
}

// ---------------------------------------------------------------------------
// FIRMA DIGITAL: el trabajador firma con el dedo en la pantalla
// ---------------------------------------------------------------------------
Future<String?> _pedirFirma(BuildContext c, {required String titulo, String detalle = ''}) {
  return Navigator.of(c).push<String>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => _FirmaPage(titulo: titulo, detalle: detalle)));
}

class _FirmaPage extends StatefulWidget {
  const _FirmaPage({required this.titulo, required this.detalle});
  final String titulo;
  final String detalle;
  @override
  State<_FirmaPage> createState() => _FirmaPageState();
}

class _FirmaPageState extends State<_FirmaPage> {
  final GlobalKey _clave = GlobalKey();
  final List<List<Offset>> _trazos = [];
  bool _guardando = false;

  Future<void> _aceptar() async {
    if (_trazos.isEmpty || _trazos.fold<int>(0, (a, t) => a + t.length) < 8) {
      _aviso(context, 'Pide al trabajador que firme en el recuadro', error: true);
      return;
    }
    setState(() => _guardando = true);
    try {
      final b = _clave.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2.5);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      final f = File('${Directory.systemTemp.path}/firma-${DateTime.now().millisecondsSinceEpoch}.png');
      await f.writeAsBytes(data!.buffer.asUint8List());
      if (mounted) Navigator.pop(context, f.path);
    } catch (e) {
      if (mounted) {
        _aviso(context, 'No se pudo guardar la firma: $e', error: true);
        setState(() => _guardando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.titulo)),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(children: [
          if (widget.detalle.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(widget.detalle, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15))),
          const Text('Firme dentro del recuadro con el dedo', style: TextStyle(color: Colors.black54)),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              decoration: BoxDecoration(border: Border.all(color: Colors.blueGrey, width: 2), borderRadius: BorderRadius.circular(8)),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: RepaintBoundary(
                  key: _clave,
                  child: GestureDetector(
                    onPanStart: (d) => setState(() => _trazos.add([d.localPosition])),
                    onPanUpdate: (d) => setState(() => _trazos.last.add(d.localPosition)),
                    child: CustomPaint(painter: _FirmaPainter(_trazos), child: const SizedBox.expand()),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () => setState(_trazos.clear), icon: const Icon(Icons.delete_outline), label: const Text('Borrar'))),
            const SizedBox(width: 10),
            Expanded(flex: 2, child: FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: _guardando ? null : _aceptar, icon: const Icon(Icons.check), label: const Text('Aceptar firma'))),
          ]),
        ]),
      ),
    );
  }
}

class _FirmaPainter extends CustomPainter {
  _FirmaPainter(this.trazos);
  final List<List<Offset>> trazos;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final p = Paint()
      ..color = Colors.black
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final t in trazos) {
      if (t.length == 1) {
        canvas.drawCircle(t.first, 1.3, p..style = PaintingStyle.fill);
        p.style = PaintingStyle.stroke;
        continue;
      }
      final path = Path()..moveTo(t.first.dx, t.first.dy);
      for (final o in t.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _FirmaPainter old) => true;
}

/// Botón reutilizable "Firma del trabajador"
Widget _botonFirma(String? firma, VoidCallback onTap, {bool obligatoria = true}) => OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(firma == null ? Icons.draw : Icons.check_circle, color: firma == null ? null : Colors.green),
      label: Text(firma == null ? 'Firma del trabajador${obligatoria ? ' (obligatoria)' : ''}' : 'Firma lista · tocar para cambiar'),
    );

/// Recibo de entrega en PDF (con foto y firma si existen)
Future<void> _reciboPago(BuildContext c, _Api api, Map<String, dynamic> pago, [Map<String, dynamic>? trab]) async {
  try {
    final t = trab ?? _mapa(_mapa(await api.get('/rrhh/trabajadores/${pago['trabajadorId']}'))['trabajador']);
    final foto = await api.bytes(pago['fotoUrl']?.toString());
    final firma = await api.bytes(pago['firmaUrl']?.toString());
    await mostrarPdf(await pdfRecibo(pago, t, foto: foto, firma: firma), 'Recibo ${_nombreDe(t)}');
  } catch (e) {
    if (c.mounted) _aviso(c, 'No se pudo abrir el recibo: $e', error: true);
  }
}

// ===========================================================================
// Pantalla principal
// ===========================================================================
class RrhhView extends StatefulWidget {
  const RrhhView({Key? key}) : super(key: key);

  @override
  State<RrhhView> createState() => _RrhhViewState();
}

class _RrhhViewState extends State<RrhhView> {
  late final _Api _api = _Api(context);

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 6,
      child: Column(children: [
        Container(
          color: Colors.blueGrey.shade50,
          child: const TabBar(
            isScrollable: true,
            labelColor: Colors.black87,
            tabs: [
              Tab(icon: Icon(Icons.how_to_reg), text: 'Hoy'),
              Tab(icon: Icon(Icons.badge), text: 'Personal'),
              Tab(icon: Icon(Icons.payments), text: 'Pagos'),
              Tab(icon: Icon(Icons.receipt_long), text: 'Planilla'),
              Tab(icon: Icon(Icons.person_search), text: 'Postulantes'),
              Tab(icon: Icon(Icons.settings), text: 'Ajustes'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _HoyTab(api: _api),
              _PersonalTab(api: _api),
              _PagosTab(api: _api),
              _PlanillaTab(api: _api),
              _PostulantesTab(api: _api),
              _AjustesTab(api: _api),
            ],
          ),
        ),
      ]),
    );
  }
}

// ===========================================================================
// PESTAÑA "HOY": asistencia del día con foto
// ===========================================================================
class _HoyTab extends StatefulWidget {
  const _HoyTab({required this.api});
  final _Api api;
  @override
  State<_HoyTab> createState() => _HoyTabState();
}

class _HoyTabState extends State<_HoyTab> with AutomaticKeepAliveClientMixin {
  Map<String, dynamic> _dia = {};
  Map<String, dynamic> _resumen = {};
  Map<String, dynamic> _refri = {};
  String _fecha = _hoy();
  bool _cargando = true;
  String? _error;
  int? _ocupado;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final suc = widget.api.sucursalId;
      final r = await Future.wait([
        widget.api.get('/rrhh/asistencia/dia', {'fecha': _fecha, if (suc > 0) 'sucursalId': suc}),
        widget.api.get('/rrhh/resumen', {if (suc > 0) 'sucursalId': suc}),
        widget.api.get('/rrhh/refrigerio', {'fecha': _fecha, if (suc > 0) 'sucursalId': suc}),
      ]);
      _dia = _mapa(r[0]);
      _resumen = _mapa(r[1]);
      _refri = _mapa(r[2]);
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _marcar(Map item, String tipo) async {
    final t = _mapa(item['trabajador']);
    final exigir = _mapa(_dia['config'])['exigirFoto'] != false;
    String? foto;
    if (exigir) {
      foto = await _foto(context, selfie: true, soloCamara: true);
      if (foto == null) {
        if (mounted) _aviso(context, 'Para marcar hay que tomar la foto del trabajador', error: true);
        return;
      }
    }
    setState(() => _ocupado = t['id'] as int?);
    try {
      final r = _mapa(await widget.api.post('/rrhh/asistencia/marcar',
          {'trabajadorId': t['id'], 'tipo': tipo, 'usuarioId': widget.api.usuarioId}, archivo: foto));
      if (mounted) {
        final tarde = (r['minutosTarde'] as num?) ?? 0;
        _aviso(context, tipo == 'ENTRADA'
            ? '${t['nombres']}: entrada ${_hora(r['horaEntrada'])}${tarde > 0 ? ' (llegó $tarde min tarde)' : ''}'
            : '${t['nombres']}: salida ${_hora(r['horaSalida'])} · ${r['horas'] ?? ''} horas');
      }
      await _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _ocupado = null);
  }

  Future<void> _manual(Map item, String estado, {String? horaEntrada}) async {
    final t = _mapa(item['trabajador']);
    int dias = 1;
    String? nota;
    Map<String, double>? fraccion;
    if (estado == 'MEDIO_DIA') {
      fraccion = await _pedirFraccion(context);
      if (fraccion == null) return;
    }
    if (estado == 'SIN_MARCA') {
      if (!await _confirmar(context, 'Quitar la marca', '${_nombreDe(t)}: se borra lo marcado el $_fecha y queda como que NO trabajó (sin marcar). Queda guardado en el historial de cambios.', si: 'Sí, quitar', color: Colors.red)) return;
    }
    if (['VACACIONES', 'DESCANSO_MEDICO', 'PERMISO'].contains(estado)) {
      final d = await _pedirTexto(context, '¿Cuántos días? (${_estadoAsisTxt[estado]})', inicial: '1', tipo: TextInputType.number);
      if (d == null) return;
      dias = int.tryParse(d) ?? 1;
    }
    if (estado == 'FALTA_JUSTIFICADA' || estado == 'PERMISO' || estado == 'FALTA') {
      nota = await _pedirTexto(context, 'Motivo (opcional)', hint: 'Ej: enfermedad, trámite…');
      if (nota == null) return;
    }
    try {
      await widget.api.post('/rrhh/asistencia/manual', {
        'trabajadorId': t['id'], 'estado': estado, 'fecha': _fecha, 'dias': dias, 'nota': nota, 'usuarioId': widget.api.usuarioId,
        if (horaEntrada != null) 'horaEntrada': horaEntrada,
        if (fraccion != null) ...fraccion,
      });
      if (mounted) _aviso(context, '${t['nombres']}: ${_estadoAsisTxt[estado]}');
      await _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _entregarRefrigerio() async {
    bool caja = true;
    final n = _refri['cantidadPendiente'];
    final total = _refri['totalPendiente'] as num?;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Entregar refrigerio'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$n persona(s) que asistieron hoy. Total ${_money(total)}.'),
            const SizedBox(height: 6),
            for (final i in _lista(_refri['items']).where((i) => i['pagado'] != true)) Text('• ${i['nombre']}  ${_money(i['monto'] as num?)}', style: const TextStyle(fontSize: 13)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Sale de la caja de hoy'), value: caja, onChanged: (v) => set(() => caja = v)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Entregar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await widget.api.post('/rrhh/refrigerio/entregar', {
        'fecha': _fecha, 'desdeCaja': caja, 'usuarioId': widget.api.usuarioId, 'usuarioNombre': widget.api.usuarioNombre,
        'sucursalId': widget.api.sucursalId > 0 ? widget.api.sucursalId : null,
      });
      if (mounted) _aviso(context, 'Refrigerio registrado como gasto de caja');
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _paraTodos(String estado, String nombre) async {
    if (!await _confirmar(context, '$nombre para todos', 'Se marca "$nombre" el $_fecha a todo el personal que aún no tiene asistencia ese día. ¿Seguro?')) return;
    try {
      final r = _mapa(await widget.api.post('/rrhh/asistencia/todos', {'fecha': _fecha, 'estado': estado, 'usuarioId': widget.api.usuarioId}));
      if (mounted) _aviso(context, 'Listo: ${r['creados']} persona(s) marcadas');
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  /// Bono de refrigerio a mano: para quien se quedó (planilla o por días), aunque no tenga monto fijo.
  Future<void> _bonoRefrigerioManual() async {
    final items = _lista(_dia['items']);
    if (items.isEmpty) {
      _aviso(context, 'No hay personal en la lista de hoy', error: true);
      return;
    }
    Map? sel;
    final monto = TextEditingController();
    final motivo = TextEditingController(text: 'Se quedó una hora más');
    bool caja = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Bono de refrigerio'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Para cualquier persona que se quedó trabajando (planilla o por días). No se descuenta de su sueldo.', style: TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 10),
              DropdownButtonFormField<Map>(
                isExpanded: true,
                decoration: const InputDecoration(labelText: '¿A quién?', border: OutlineInputBorder(), isDense: true),
                items: [for (final i in items) DropdownMenuItem<Map>(value: i, child: Text(_nombreDe(_mapa(i['trabajador'])), overflow: TextOverflow.ellipsis))],
                onChanged: (v) => set(() {
                  sel = v;
                  final r = ((_mapa(v?['trabajador'])['refrigerioDia']) as num?) ?? 0;
                  if (r > 0 && monto.text.isEmpty) monto.text = r.toString();
                }),
              ),
              const SizedBox(height: 10),
              TextField(controller: monto, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Monto', prefixText: 'S/. ', border: OutlineInputBorder(), isDense: true)),
              const SizedBox(height: 10),
              TextField(controller: motivo, decoration: const InputDecoration(labelText: 'Motivo (opcional)', border: OutlineInputBorder(), isDense: true)),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Sale de la caja de hoy'), value: caja, onChanged: (v) => set(() => caja = v)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Dar bono')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (sel == null) {
      if (mounted) _aviso(context, 'Elige a quién se le da el bono', error: true);
      return;
    }
    var confirmarSucursal = false;
    while (mounted) {
      try {
        await widget.api.post('/rrhh/refrigerio/manual', {
          'trabajadorId': _mapa(sel!['trabajador'])['id'], 'monto': double.tryParse(monto.text.replaceAll(',', '.')) ?? 0,
          'motivo': motivo.text.trim(), 'fecha': _fecha, 'desdeCaja': caja, 'usuarioId': widget.api.usuarioId, 'usuarioNombre': widget.api.usuarioNombre,
          'sucursalId': widget.api.sucursalId > 0 ? widget.api.sucursalId : null,
          if (confirmarSucursal) 'confirmarSucursal': true,
        });
        if (mounted) _aviso(context, 'Bono de refrigerio registrado');
        _cargar();
        break;
      } catch (e) {
        final m = e.toString();
        if (m.contains('CONFIRMAR_SUCURSAL') && mounted) {
          final si = await _confirmar(context, 'Otra sucursal', m.substring(m.indexOf('CONFIRMAR_SUCURSAL')).replaceFirst('CONFIRMAR_SUCURSAL: ', ''), si: 'Sí, registrar');
          if (si) {
            confirmarSucursal = true;
            continue;
          }
          break;
        }
        if (mounted) _aviso(context, m, error: true);
        break;
      }
    }
  }

  Widget _tarjetaRefrigerio() {
    final conf = (_refri['configurados'] as num?) ?? 0;
    final pend = (_refri['cantidadPendiente'] as num?) ?? 0;
    final items = _lista(_refri['items']);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      color: Colors.orange.shade50,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.restaurant, color: Colors.deepOrange),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                conf == 0
                    ? 'Bono de refrigerio'
                    : pend > 0
                        ? 'Refrigerio de hoy: $pend persona(s) · ${_money(_refri['totalPendiente'] as num?)}'
                        : items.isEmpty ? 'Refrigerio: nadie ha asistido aún' : 'Refrigerio de hoy ya entregado ✓',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (pend > 0) FilledButton(onPressed: _entregarRefrigerio, child: const Text('Entregar')),
          ]),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _bonoRefrigerioManual,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Dar bono de refrigerio a quien se quedó'),
            ),
          ),
        ]),
      ),
    );
  }

  void _detalle(Map item) {
    final t = _mapa(item['trabajador']);
    final a = _mapa(item['asistencia']);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_nombreDe(t), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text('${_estadoAsisTxt[a['estado']] ?? 'Sin marcar'} · $_fecha'),
            const SizedBox(height: 10),
            if (a.isNotEmpty) ...[
              Text('Entrada: ${_hora(a['horaEntrada'])}    Salida: ${_hora(a['horaSalida'])}'),
              if (a['horas'] != null) Text('Horas trabajadas: ${a['horas']}'),
              if ((a['minutosTarde'] ?? 0) > 0) Text('Minutos de tardanza: ${a['minutosTarde']}'),
              if (a['nota'] != null) Text('Nota: ${a['nota']}'),
              const SizedBox(height: 10),
              Row(children: [
                if (a['fotoEntrada'] != null) Expanded(child: _miniFoto('Foto entrada', a['fotoEntrada'].toString())),
                if (a['fotoSalida'] != null) Expanded(child: _miniFoto('Foto salida', a['fotoSalida'].toString())),
              ]),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _miniFoto(String t, String url) => InkWell(
        onTap: () => _verArchivo(context, url, titulo: t),
        child: Column(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(_urlArchivo(url), height: 140, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(height: 140, child: Icon(Icons.broken_image))),
          ),
          Text(t, style: const TextStyle(fontSize: 12)),
        ]),
      );

  Widget _alertas() {
    final al = _lista(_resumen['alertas']);
    if (al.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      for (final a in al)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: a['nivel'] == 'rojo' ? Colors.red.shade50 : a['nivel'] == 'amarillo' ? Colors.amber.shade50 : Colors.blue.shade50,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            Icon(a['nivel'] == 'azul' ? Icons.cake : Icons.warning_amber_rounded, size: 18, color: a['nivel'] == 'rojo' ? Colors.red : a['nivel'] == 'amarillo' ? Colors.orange.shade800 : Colors.blue),
            const SizedBox(width: 8),
            Expanded(child: Text(a['texto'].toString(), style: const TextStyle(fontSize: 13))),
          ]),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_cargando && _dia.isEmpty) return _esperaW();
    if (_error != null && _dia.isEmpty) return _errorBox(_error!, _cargar);
    final items = _lista(_dia['items']);
    final res = _mapa(_dia['resumen']);
    final esHoy = _fecha == _hoy();
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Row(children: [
              IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => _cambiarDia(-1)),
              Expanded(
                child: InkWell(
                  onTap: () async {
                    final f = await _pickFecha(context, inicial: _fecha, max: DateTime.now());
                    if (f != null) {
                      _fecha = f;
                      _cargar();
                    }
                  },
                  child: Text(
                    esHoy ? 'HOY · ${_nomDias[DateTime.now().weekday % 7]} ${DateFormat('dd/MM/yyyy').format(DateTime.now())}' : '${_nomDias[DateTime.parse(_fecha).weekday % 7]} ${DateFormat('dd/MM/yyyy').format(DateTime.parse(_fecha))}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              IconButton(icon: const Icon(Icons.chevron_right), onPressed: esHoy ? null : () => _cambiarDia(1)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(spacing: 8, runSpacing: 4, children: [
              _chip('Presentes', res['presentes'], Colors.green),
              _chip('Tardanzas', res['tardanzas'], Colors.orange),
              _chip('Faltas', res['faltas'], Colors.red),
              _chip('Sin marcar', res['sinMarcar'], Colors.blueGrey),
              if (esHoy) _chip('Sin salida', res['sinSalida'], Colors.purple),
            ]),
          ),
          if (_dia['feriado'] != null)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.indigo.shade50, borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                const Icon(Icons.celebration, color: Colors.indigo),
                const SizedBox(width: 8),
                Expanded(child: Text('FERIADO: ${_dia['feriado']}. En planilla se paga el día completo; quien trabaje cobra extra.', style: const TextStyle(fontSize: 13))),
              ]),
            ),
          if (esHoy) _alertas(),
          _tarjetaRefrigerio(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Wrap(spacing: 8, children: [
              ActionChip(avatar: const Icon(Icons.celebration, size: 16), label: const Text('Feriado para todos'), onPressed: () => _paraTodos('FERIADO', 'Feriado')),
              ActionChip(avatar: const Icon(Icons.weekend, size: 16), label: const Text('Descanso para todos'), onPressed: () => _paraTodos('DESCANSO', 'Descanso')),
              if (((_resumen['saldoPorPagar'] as num?) ?? 0) > 0) Chip(avatar: const Icon(Icons.account_balance_wallet, size: 16), label: Text('Por pagar al personal: ${_money(_resumen['saldoPorPagar'] as num?)}')),
            ]),
          ),
          if (!esHoy)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              padding: const EdgeInsets.all(8),
              color: Colors.amber.shade50,
              child: const Text('Estás viendo otro día. Aquí solo se pueden corregir faltas, permisos, etc. La entrada y salida con foto se marcan el mismo día.', style: TextStyle(fontSize: 12)),
            ),
          if (items.isEmpty)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('Aún no hay personal activo.\nVe a la pestaña "Personal" para agregar al primero.', textAlign: TextAlign.center))),
          for (final it in items) _fila(it, esHoy),
        ],
      ),
    );
  }

  void _cambiarDia(int d) {
    final f = DateTime.parse(_fecha).add(Duration(days: d));
    if (f.isAfter(DateTime.now())) return;
    _fecha = DateFormat('yyyy-MM-dd').format(f);
    _cargar();
  }

  Widget _chip(String t, dynamic n, MaterialColor c) => Chip(
        visualDensity: VisualDensity.compact,
        backgroundColor: c.shade50,
        label: Text('$t: ${n ?? 0}', style: TextStyle(color: c.shade800, fontSize: 12)),
      );

  Widget _fila(Map<String, dynamic> it, bool esHoy) {
    final t = _mapa(it['trabajador']);
    final a = it['asistencia'] == null ? null : _mapa(it['asistencia']);
    final estado = a?['estado']?.toString();
    final tieneEntrada = a?['horaEntrada'] != null;
    final tieneSalida = a?['horaSalida'] != null;
    final ocupado = _ocupado == t['id'];
    Widget accion;
    if (ocupado) {
      accion = const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2));
    } else if (esHoy && (a == null || (a['auto'] == true && (estado == 'FERIADO' || estado == 'DESCANSO')))) {
      accion = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.green.shade700),
          onPressed: () => _marcar(it, 'ENTRADA'),
          icon: const Icon(Icons.login, size: 18),
          label: const Text('ENTRADA'),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero),
          onPressed: () => _manual(it, 'PRESENTE'),
          icon: const Icon(Icons.check_circle_outline, size: 16),
          label: const Text('Trabajó hoy (sin foto)', style: TextStyle(fontSize: 12)),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero),
          onPressed: () => _manual(it, 'PRESENTE', horaEntrada: '08:00'),
          icon: const Icon(Icons.wb_sunny_outlined, size: 16),
          label: const Text('Asistió 8:00 am', style: TextStyle(fontSize: 12)),
        ),
      ]);
    } else if (esHoy && tieneEntrada && !tieneSalida) {
      accion = FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: Colors.indigo),
        onPressed: () => _marcar(it, 'SALIDA'),
        icon: const Icon(Icons.logout, size: 18),
        label: const Text('SALIDA'),
      );
    } else if (!esHoy && a == null) {
      accion = FilledButton.tonalIcon(onPressed: () => _manual(it, 'PRESENTE', horaEntrada: '08:00'), icon: const Icon(Icons.check, size: 18), label: const Text('Asistió 8:00'));
    } else {
      accion = const SizedBox.shrink();
    }
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: InkWell(
        onTap: a?['auto'] == true ? null : () => _detalle(it),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            _avatar(t),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_nombreDe(t), style: const TextStyle(fontWeight: FontWeight.bold)),
                Text('${t['cargo'] ?? _vinculoTxt[t['vinculo']] ?? ''}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                const SizedBox(height: 2),
                if (estado == null)
                  Text('Sin marcar · entra ${t['horaEntrada']}', style: const TextStyle(fontSize: 12, color: Colors.black54))
                else
                  Text(
                    '${a?['auto'] == true ? '${_estadoAsisTxt[estado] ?? estado} (automático)' : (_estadoAsisTxt[estado] ?? estado)}${tieneEntrada ? ' · ${_hora(a!['horaEntrada'])}' : ''}${tieneSalida ? ' → ${_hora(a!['horaSalida'])}' : ''}',
                    style: TextStyle(fontSize: 13, color: _colorAsis(estado), fontWeight: FontWeight.w600),
                  ),
              ]),
            ),
            accion,
            PopupMenuButton<String>(
              tooltip: 'Más',
              onSelected: (v) => v == 'MANANA' ? _manual(it, 'PRESENTE', horaEntrada: '08:00') : _manual(it, v),
              itemBuilder: (_) => [
                if (a != null && a['auto'] != true) const PopupMenuItem(value: 'SIN_MARCA', child: Text('✖ Quitar marca (no trabajó)', style: TextStyle(color: Colors.red))),
                const PopupMenuItem(value: 'MANANA', child: Text('☀ Asistió en la mañana (8:00 am)')),
                const PopupMenuItem(value: 'PRESENTE', child: Text('Presente (sin foto)')),
                PopupMenuItem(value: 'FALTA', child: Text('Faltó')),
                PopupMenuItem(value: 'MEDIO_DIA', child: Text('Medio día')),
                PopupMenuItem(value: 'FALTA_JUSTIFICADA', child: Text('Falta justificada')),
                PopupMenuItem(value: 'PERMISO', child: Text('Permiso')),
                PopupMenuItem(value: 'VACACIONES', child: Text('Vacaciones')),
                PopupMenuItem(value: 'DESCANSO_MEDICO', child: Text('Descanso médico')),
                PopupMenuItem(value: 'DESCANSO', child: Text('Día de descanso')),
                PopupMenuItem(value: 'FERIADO', child: Text('Feriado')),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}

// ===========================================================================
// PESTAÑA "PERSONAL"
// ===========================================================================
class _PersonalTab extends StatefulWidget {
  const _PersonalTab({required this.api});
  final _Api api;
  @override
  State<_PersonalTab> createState() => _PersonalTabState();
}

class _PersonalTabState extends State<_PersonalTab> with AutomaticKeepAliveClientMixin {
  final TextEditingController _busca = TextEditingController();
  List<Map<String, dynamic>> _lista_ = [];
  String _filtro = 'ACTIVOS';
  bool _cargando = true;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final q = <String, dynamic>{
        if (_busca.text.trim().isNotEmpty) 'q': _busca.text.trim(),
        if (_filtro == 'POR_DIAS') 'vinculo': 'POR_DIAS',
        if (_filtro == 'CESADOS') 'estado': 'CESADO',
        if (_filtro == 'TODOS') 'estado': 'TODOS',
      };
      _lista_ = _lista(await widget.api.get('/rrhh/trabajadores', q));
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _nuevo() async {
    final id = await Navigator.of(context).push<int>(MaterialPageRoute(builder: (_) => _TrabajadorForm(api: widget.api)));
    if (id != null) {
      await _cargar();
      if (mounted) await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _FichaPage(api: widget.api, id: id)));
      _cargar();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _busca,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _cargar(),
              decoration: InputDecoration(
                hintText: 'Buscar por nombre o DNI',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(onPressed: _nuevo, icon: const Icon(Icons.person_add), label: const Text('Agregar')),
        ]),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          for (final f in const [['ACTIVOS', 'Activos'], ['POR_DIAS', 'Por días'], ['CESADOS', 'Cesados'], ['TODOS', 'Todos']])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(f[1]),
                selected: _filtro == f[0],
                onSelected: (_) {
                  _filtro = f[0];
                  _cargar();
                },
              ),
            ),
        ]),
      ),
      Expanded(
        child: _cargando
            ? _esperaW()
            : _error != null
                ? _errorBox(_error!, _cargar)
                : RefreshIndicator(
                    onRefresh: _cargar,
                    child: _lista_.isEmpty
                        ? ListView(children: const [Padding(padding: EdgeInsets.all(40), child: Center(child: Text('No hay personal en esta lista.\nToca "Agregar" para registrar al primero.', textAlign: TextAlign.center)))])
                        : ListView.builder(
                            padding: const EdgeInsets.only(bottom: 30),
                            itemCount: _lista_.length,
                            itemBuilder: (_, i) => _tarjeta(_lista_[i]),
                          ),
                  ),
      ),
    ]);
  }

  Widget _tarjeta(Map<String, dynamic> t) {
    final pend = (t['adelantosPendientes'] as num?) ?? 0;
    final porDia = t['vinculo'] == 'POR_DIAS' || t['modalidadPago'] == 'DIARIO';
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: ListTile(
        leading: _avatar(t),
        title: Text(_nombreDe(t), style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          '${t['cargo'] ?? 'Sin cargo'} · ${_vinculoTxt[t['vinculo']] ?? ''}\n'
          '${porDia ? '${_money(t['pagoDia'])} por día' : _money(t['sueldoMensual'])}'
          '${t['estado'] != 'ACTIVO' ? ' · ${t['estado']}' : ''}',
        ),
        isThreeLine: true,
        trailing: t['saldo'] != null
            ? Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                const Text('Saldo hoy', style: TextStyle(fontSize: 11, color: Colors.black54)),
                if (_mapa(t['saldo'])['enCurso'] == true && (((_mapa(t['saldo'])['saldo'] as num?) ?? 0) >= 0))
                  const Text('Mes en curso', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey))
                else
                  Text(_money(_mapa(t['saldo'])['saldo'] as num?), style: TextStyle(fontWeight: FontWeight.bold, color: (((_mapa(t['saldo'])['saldo'] as num?) ?? 0) >= 0) ? Colors.green.shade800 : Colors.red)),
                if (pend > 0) Text('debe ${_money(pend)}', style: const TextStyle(fontSize: 10, color: Colors.red)),
              ])
            : const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _FichaPage(api: widget.api, id: t['id'] as int)));
          _cargar();
        },
      ),
    );
  }
}

// ===========================================================================
// FORMULARIO: agregar / editar trabajador
// ===========================================================================
class _TrabajadorForm extends StatefulWidget {
  const _TrabajadorForm({required this.api, this.t, this.prefill});
  final _Api api;
  final Map<String, dynamic>? t;
  final Map<String, dynamic>? prefill;
  @override
  State<_TrabajadorForm> createState() => _TrabajadorFormState();
}

class _TrabajadorFormState extends State<_TrabajadorForm> {
  final _f = GlobalKey<FormState>();
  late final Map<String, dynamic> _t = widget.t ?? widget.prefill ?? {};
  late final Map<String, TextEditingController> _c = {
    for (final k in ['dni', 'nombres', 'apellidos', 'celular', 'cargo', 'sueldoMensual', 'pagoDia', 'refrigerioDia', 'vacacionesDiasAnio', 'valorHoraExtra', 'hijos', 'banco', 'cuentaBancaria', 'emergenciaNombre', 'emergenciaTelefono', 'domicilio', 'observaciones', 'cuspp'])
      k: TextEditingController(text: (_t[k] == null || (_t[k] is num && _t[k] == 0)) ? '' : _t[k].toString()),
  };
  late String _vinculo = (_t['vinculo'] ?? 'PLANILLA').toString();
  late String _pension = (_t['pension'] ?? 'ONP').toString();
  late String? _afp = _t['afp']?.toString();
  late String _regimen = (_t['regimen'] ?? 'MYPE_PEQUENA').toString();
  late bool _asigFam = _t['asignacionFamiliar'] == true;
  late bool _essalud = _t['essalud'] != false;
  late String _modalidad = (_t['modalidadPago'] ?? (_vinculo == 'POR_DIAS' ? 'DIARIO' : 'MENSUAL')).toString();
  late int _diaInicio = (_t['diaInicioPago'] as num?)?.toInt() ?? 1;
  late int? _diaDescanso = _edita ? (_t['diaDescanso'] as num?)?.toInt() : (_vinculo == 'POR_DIAS' ? null : 0);
  late bool _pagaDesc = _edita ? _t['pagaDescanso'] != false : _vinculo != 'POR_DIAS';
  bool get _diario => _vinculo == 'POR_DIAS' || _modalidad == 'DIARIO';
  late String _ingreso = (_t['fechaIngreso'] ?? _hoy()).toString().substring(0, 10);
  String? _nacimiento;
  String? _finContrato;
  String? _horaEnt;
  String? _horaSal;
  bool _guardando = false;
  bool _marcarAsistidos = true;
  late int? _sucursal = (_t['sucursalId'] as num?)?.toInt() ?? (widget.api.sucursalId > 0 ? widget.api.sucursalId : null);
  List<Map<String, dynamic>> _sucursales = [];

  bool get _edita => widget.t != null;

  @override
  void initState() {
    super.initState();
    _nacimiento = _t['fechaNacimiento']?.toString().substring(0, 10);
    _horaEnt = _t['horaEntrada']?.toString();
    _horaSal = _t['horaSalida']?.toString();
    cargarSucursales().then((l) {
      if (mounted) setState(() => _sucursales = l);
    }).catchError((_) {});
    if (!_edita) {
      widget.api.get('/rrhh/config').then((v) {
        final r = _mapa(v)['regimenEmpresa']?.toString();
        if (r != null && mounted) setState(() => _regimen = r);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _hora(bool entrada) async {
    final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 8, minute: 0));
    if (t == null) return;
    final s = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    setState(() => entrada ? _horaEnt = s : _horaSal = s);
  }

  Future<void> _guardar() async {
    if (!_f.currentState!.validate()) return;
    if (_pension == 'AFP' && _afp == null) {
      _aviso(context, 'Elige la AFP del trabajador', error: true);
      return;
    }
    setState(() => _guardando = true);
    try {
      final datos = <String, dynamic>{
        'vinculo': _vinculo,
        'dni': _c['dni']!.text.trim(),
        'nombres': _c['nombres']!.text.trim(),
        'apellidos': _c['apellidos']!.text.trim(),
        'celular': _c['celular']!.text.trim(),
        'cargo': _c['cargo']!.text.trim(),
        'sucursalId': _sucursal,
        if (!_edita) 'marcarAsistidos': _marcarAsistidos,
        'domicilio': _c['domicilio']!.text.trim(),
        'banco': _c['banco']!.text.trim(),
        'cuentaBancaria': _c['cuentaBancaria']!.text.trim(),
        'emergenciaNombre': _c['emergenciaNombre']!.text.trim(),
        'emergenciaTelefono': _c['emergenciaTelefono']!.text.trim(),
        'observaciones': _c['observaciones']!.text.trim(),
        'fechaIngreso': _ingreso,
        'fechaNacimiento': _nacimiento,
        'horaEntrada': _horaEnt,
        'horaSalida': _horaSal,
        'modalidadPago': _diario ? 'DIARIO' : _modalidad,
        'diaInicioPago': _diaInicio,
        'diaDescanso': _diaDescanso ?? 'null',
        'pagaDescanso': _pagaDesc,
        'refrigerioDia': double.tryParse(_c['refrigerioDia']!.text.replaceAll(',', '.')) ?? 0,
        'valorHoraExtra': double.tryParse(_c['valorHoraExtra']!.text.replaceAll(',', '.')) ?? 'null',
        'vacacionesDiasAnio': int.tryParse(_c['vacacionesDiasAnio']!.text) ?? 'null',
        if (_diario) 'pagoDia': double.tryParse(_c['pagoDia']!.text.replaceAll(',', '.')) ?? 0,
        if (!_diario) 'sueldoMensual': double.tryParse(_c['sueldoMensual']!.text.replaceAll(',', '.')) ?? 0,
        if (_vinculo == 'PLANILLA') ...{
          'pension': _pension,
          'afp': _pension == 'AFP' ? _afp : null,
          'cuspp': _c['cuspp']!.text.trim(),
          'hijos': int.tryParse(_c['hijos']!.text) ?? 0,
          'asignacionFamiliar': _asigFam,
          'essalud': _essalud,
          'regimen': _regimen,
        },
        if (!_edita) 'fechaFinContrato': _finContrato,
        if (!_edita) 'usuarioId': widget.api.usuarioId,
      };
      final r = _mapa(_edita ? await widget.api.put('/rrhh/trabajadores/${_t['id']}', datos) : await widget.api.post('/rrhh/trabajadores', datos));
      final id = _mapa(r['trabajador'])['id'] as int?;
      if (mounted) Navigator.pop(context, id ?? (_t['id'] as int?));
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _guardando = false);
  }

  static const _diasSemana = ['Domingo', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado'];

  Widget _seccionPago() {
    final ayuda = _diario
        ? 'Cada día que asista se le suma su pago diario. Cuando le pagues, se le paga lo acumulado y se descuentan sus adelantos.'
        : _modalidad == 'SEMANAL'
            ? 'Cobra por semana. Se le va sumando sueldo ÷ 30 por cada día asistido.'
            : _modalidad == 'QUINCENAL'
                ? 'Cobra cada quincena. Se le va sumando sueldo ÷ 30 por cada día asistido.'
                : 'Cobra una vez al mes. Se le va sumando sueldo ÷ 30 por cada día asistido (las faltas no suman).';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.green.shade50, borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('¿Cómo se le paga?', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        if (_vinculo == 'POR_DIAS')
          const Text('Por días: se le paga lo que ganó según los días que vino.')
        else
          Wrap(spacing: 6, children: [
            for (final m in const [['MENSUAL', 'Mensual'], ['QUINCENAL', 'Quincenal'], ['SEMANAL', 'Semanal'], ['DIARIO', 'Diario']])
              ChoiceChip(label: Text(m[1]), selected: _modalidad == m[0], onSelected: (_) => setState(() {
                    _modalidad = m[0];
                    if (m[0] == 'SEMANAL') _diaInicio = 1;
                    if (m[0] != 'SEMANAL' && _diaInicio > 28) _diaInicio = 1;
                  })),
          ]),
        const SizedBox(height: 4),
        Text(ayuda, style: const TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 10),
        if (_diario)
          _campo('pagoDia', 'Pago por día (S/)', tipo: const TextInputType.numberWithOptions(decimal: true), obligatorio: true)
        else
          _campo('sueldoMensual', _vinculo == 'LOCACION' ? 'Pago mensual (S/)' : 'Sueldo mensual (S/)', tipo: const TextInputType.numberWithOptions(decimal: true), obligatorio: true),
        if (!_diario && _modalidad == 'SEMANAL')
          DropdownButtonFormField<int>(
            value: _diaInicio.clamp(1, 7),
            decoration: const InputDecoration(labelText: 'Su semana empieza el', border: OutlineInputBorder(), isDense: true),
            items: [for (var i = 1; i <= 7; i++) DropdownMenuItem(value: i, child: Text(_diasSemana[i % 7]))],
            onChanged: (v) => setState(() => _diaInicio = v ?? 1),
          )
        else if (!_diario)
          DropdownButtonFormField<int>(
            value: _diaInicio.clamp(1, 28),
            decoration: const InputDecoration(labelText: 'Su periodo de pago empieza el día…', helperText: 'Ej: si entró el 15, su mes va del 15 al 14', border: OutlineInputBorder(), isDense: true),
            items: [for (var i = 1; i <= 28; i++) DropdownMenuItem(value: i, child: Text('Día $i de cada mes'))],
            onChanged: (v) => setState(() => _diaInicio = v ?? 1),
          ),
        const SizedBox(height: 10),
        DropdownButtonFormField<int?>(
          value: _diaDescanso,
          decoration: const InputDecoration(labelText: 'Día de descanso semanal', border: OutlineInputBorder(), isDense: true),
          items: [
            const DropdownMenuItem<int?>(value: null, child: Text('Ninguno fijo')),
            for (var i = 0; i < 7; i++) DropdownMenuItem<int?>(value: i, child: Text(_diasSemana[i])),
          ],
          onChanged: (v) => setState(() => _diaDescanso = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Se le paga el día de descanso, feriado y permiso'),
          subtitle: const Text('Sueldos: sí. Jornaleros: normalmente no.'),
          value: _pagaDesc,
          onChanged: (v) => setState(() => _pagaDesc = v),
        ),
        _campo('refrigerioDia', 'Refrigerio diario (S/) — déjalo vacío si no le das', tipo: const TextInputType.numberWithOptions(decimal: true)),
        _campo('valorHoraExtra', 'Pago por hora extra (S/) — vacío = automático', tipo: const TextInputType.numberWithOptions(decimal: true), ayuda: 'Automático: sube 25% las 2 primeras horas y 35% las demás. Si pones un monto, se paga ese monto por hora.'),
        if (_vinculo == 'PLANILLA') _campo('vacacionesDiasAnio', 'Vacaciones al año (días) — vacío = según ley', tipo: TextInputType.number, ayuda: 'Ej: 30 si le das un mes completo. Se pueden tomar partidas (15 y 15).'),
      ]),
    );
  }

  Widget _campo(String k, String label, {TextInputType? tipo, bool obligatorio = false, String? ayuda, int? max}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextFormField(
          controller: _c[k],
          keyboardType: tipo,
          maxLength: max,
          textCapitalization: (k == 'nombres' || k == 'apellidos' || k == 'cargo') ? TextCapitalization.words : TextCapitalization.none,
          decoration: InputDecoration(labelText: label, helperText: ayuda, border: const OutlineInputBorder(), isDense: true, counterText: ''),
          validator: obligatorio ? (v) => (v == null || v.trim().isEmpty) ? 'Obligatorio' : null : null,
        ),
      );

  Widget _fechaBtn(String label, String? valor, ValueChanged<String?> onSel, {bool max = true, bool limpiar = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: OutlinedButton.icon(
          icon: const Icon(Icons.event),
          label: Align(alignment: Alignment.centerLeft, child: Text('$label: ${valor ?? 'sin fecha'}')),
          onPressed: () async {
            final f = await _pickFecha(context, inicial: valor, max: max ? DateTime.now().add(const Duration(days: 3650)) : null);
            if (f != null) setState(() => onSel(f));
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_edita ? 'Editar datos' : 'Agregar personal')),
      body: Form(
        key: _f,
        child: ListView(padding: const EdgeInsets.all(14), children: [
          const Text('¿Cómo trabaja?', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, children: [
            for (final v in const [['PLANILLA', 'En planilla (tiene sueldo y beneficios)'], ['POR_DIAS', 'Por días (viene, trabaja y se va)'], ['LOCACION', 'Recibo por honorarios']])
              ChoiceChip(label: Text(v[1]), selected: _vinculo == v[0], onSelected: _edita ? null : (_) => setState(() {
                  _vinculo = v[0];
                  _modalidad = v[0] == 'POR_DIAS' ? 'DIARIO' : 'MENSUAL';
                  _pagaDesc = v[0] != 'POR_DIAS';
                  _diaDescanso = v[0] == 'POR_DIAS' ? null : 0;
                })),
          ]),
          const SizedBox(height: 14),
          _campo('dni', 'DNI', tipo: TextInputType.number, obligatorio: true, max: 12),
          _campo('nombres', 'Nombres', obligatorio: true),
          _campo('apellidos', 'Apellidos', obligatorio: true),
          _campo('celular', 'Celular', tipo: TextInputType.phone),
          _campo('cargo', 'Cargo o función', ayuda: 'Ej: Cajero, Tasador, Limpieza, Seguridad'),
          if (_sucursales.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: DropdownButtonFormField<int?>(
                value: _sucursales.any((x) => (x['id'] as num).toInt() == _sucursal) ? _sucursal : null,
                decoration: const InputDecoration(labelText: 'Sucursal donde trabaja', helperText: 'Sus pagos salen de la caja de su sucursal', border: OutlineInputBorder(), isDense: true),
                items: [for (final x in _sucursales) DropdownMenuItem<int?>(value: (x['id'] as num).toInt(), child: Text('${x['nombre']}'))],
                onChanged: (v) => setState(() => _sucursal = v),
              ),
            ),
          _seccionPago(),
          _fechaBtn('Empezó a trabajar el (desde este día se le paga)', _ingreso, (v) => _ingreso = v ?? _ingreso),
          if (!_edita && _ingreso.compareTo(_hoy()) < 0)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ya viene trabajando: dar por asistidos esos días'),
              subtitle: const Text('Se marcan como asistidos desde ese día hasta ayer, para que el mes se le pague completo. Los descansos y feriados quedan como tales; las faltas las corriges en su Hoja del mes.'),
              value: _marcarAsistidos,
              onChanged: (v) => setState(() => _marcarAsistidos = v),
            ),
          _fechaBtn('Fecha de nacimiento', _nacimiento, (v) => _nacimiento = v),
          if (!_edita && _vinculo != 'POR_DIAS')
            _fechaBtn('Contrato termina el (déjalo vacío si es indefinido)', _finContrato, (v) => _finContrato = v),
          if (_vinculo == 'PLANILLA') ...[
            const Divider(height: 26),
            const Text('Pensión y seguro', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, children: [
              for (final v in const [['ONP', 'ONP (13%)'], ['AFP', 'AFP'], ['NINGUNA', 'Aún no tiene']])
                ChoiceChip(label: Text(v[1]), selected: _pension == v[0], onSelected: (_) => setState(() => _pension = v[0])),
            ]),
            if (_pension == 'AFP') ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _afp,
                decoration: const InputDecoration(labelText: 'Cuál AFP', border: OutlineInputBorder(), isDense: true),
                items: const ['HABITAT', 'INTEGRA', 'PRIMA', 'PROFUTURO'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
                onChanged: (v) => setState(() => _afp = v),
              ),
              const SizedBox(height: 10),
              _campo('cuspp', 'Código CUSPP (opcional)'),
            ],
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Tiene EsSalud (seguro de salud)'), value: _essalud, onChanged: (v) => setState(() => _essalud = v)),
            _campo('hijos', 'Número de hijos menores de 18', tipo: TextInputType.number),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Cobra asignación familiar'),
              subtitle: const Text('Corresponde si tiene hijos menores de 18 años (o estudiando)'),
              value: _asigFam,
              onChanged: (v) => setState(() => _asigFam = v),
            ),
            DropdownButtonFormField<String>(
              value: _regimen,
              decoration: const InputDecoration(labelText: 'Régimen laboral', border: OutlineInputBorder(), isDense: true, helperText: 'Define gratificación, CTS y vacaciones. Si dudas, deja el que viene.'),
              items: const [
                DropdownMenuItem(value: 'MYPE_PEQUENA', child: Text('Pequeña empresa (MYPE)')),
                DropdownMenuItem(value: 'MYPE_MICRO', child: Text('Microempresa (MYPE)')),
                DropdownMenuItem(value: 'GENERAL', child: Text('Régimen general')),
              ],
              onChanged: (v) => setState(() => _regimen = v ?? _regimen),
            ),
            const SizedBox(height: 10),
          ],
          const Divider(height: 26),
          const Text('Horario propio (opcional)', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => _hora(true), child: Text('Entrada: ${_horaEnt ?? 'general'}'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(onPressed: () => _hora(false), child: Text('Salida: ${_horaSal ?? 'general'}'))),
          ]),
          const Divider(height: 26),
          _campo('domicilio', 'Dirección'),
          _campo('banco', 'Banco (para depósitos)'),
          _campo('cuentaBancaria', 'N° de cuenta o CCI'),
          _campo('emergenciaNombre', 'Contacto de emergencia'),
          _campo('emergenciaTelefono', 'Teléfono de emergencia', tipo: TextInputType.phone),
          _campo('observaciones', 'Observaciones'),
          const SizedBox(height: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _guardando ? null : _guardar,
            icon: _guardando ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save),
            label: Text(_edita ? 'Guardar cambios' : 'Guardar trabajador'),
          ),
          const SizedBox(height: 30),
        ]),
      ),
    );
  }
}

// ===========================================================================
// FICHA DEL TRABAJADOR
// ===========================================================================
class _FichaPage extends StatefulWidget {
  const _FichaPage({required this.api, required this.id});
  final _Api api;
  final int id;
  @override
  State<_FichaPage> createState() => _FichaPageState();
}

class _FichaPageState extends State<_FichaPage> {
  Map<String, dynamic> _d = {};
  bool _cargando = true;
  String? _error;
  String _mesAsis = _mesActual();
  Map<String, dynamic>? _asis;
  Map<String, dynamic> _saldo = {};
  List<Map<String, dynamic>> _heLista = [];

  Map<String, dynamic> get _t => _mapa(_d['trabajador']);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      _d = _mapa(await widget.api.get('/rrhh/trabajadores/${widget.id}'));
      _asis = _mapa(await widget.api.get('/rrhh/asistencia/trabajador/${widget.id}', {'periodo': _mesAsis}));
      _saldo = _mapa(await widget.api.get('/rrhh/saldo/${widget.id}'));
      _heLista = _lista(await widget.api.get('/rrhh/horas-extra', {'trabajadorId': widget.id, 'periodo': _mesActual()}));
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _cambiarFoto() async {
    final f = await _foto(context, selfie: true);
    if (f == null) return;
    try {
      await widget.api.post('/rrhh/trabajadores/${widget.id}/foto', {}, archivo: f);
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  /// Corrige a qué mes pertenece un pago (ej. un pago de octubre hecho en noviembre).
  Future<void> _cambiarMesPago(Map pc) async {
    final hoy = DateTime.now();
    final meses = [for (var i = 0; i < 4; i++) DateFormat('yyyy-MM').format(DateTime(hoy.year, hoy.month - i, 1))];
    final elegido = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿De qué mes es este pago?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${pc['tipo']} de ${_money(pc['monto'] as num?)}. Ahora figura en el mes ${pc['periodo'] ?? '-'}.', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 10),
          Wrap(spacing: 6, children: [for (final m in meses) ActionChip(label: Text(m), onPressed: () => Navigator.pop(c, m))]),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar'))],
      ),
    );
    if (elegido == null || elegido == pc['periodo']) return;
    try {
      await widget.api.post('/rrhh/pagos/${pc['id']}/periodo', {'periodo': elegido, 'usuarioId': widget.api.usuarioId});
      if (mounted) _aviso(context, 'Listo: el pago ahora es del mes $elegido');
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _pago(String tipo) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => tipo == 'JORNAL'
          ? _JornalSheet(api: widget.api, trabajador: _t)
          : _PagoSheet(api: widget.api, trabajador: _t, tipoInicial: tipo, valorHora: (_saldo['valorHora'] as num?)?.toDouble(), tarifaDia: (_saldo['tarifaDia'] as num?)?.toDouble()),
    );
    if (ok == true) _cargar();
  }

  Future<void> _horaExtra() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _HoraExtraSheet(api: widget.api, trabajador: _t),
    );
    if (ok == true) _cargar();
  }

  Future<void> _registrarVacaciones(Map vac) async {
    final desde = await _pickFecha(context, inicial: _hoy());
    if (desde == null || !mounted) return;
    final d = await _pedirTexto(context, '¿Cuántos días de vacaciones desde el $desde?', hint: 'Ej: 15', tipo: TextInputType.number);
    final dias = int.tryParse(d ?? '');
    if (dias == null || dias <= 0 || !mounted) return;
    final saldo = (vac['saldo'] as num?) ?? 0;
    if (dias > saldo && !await _confirmar(context, 'Más días que su saldo', 'Le quedan ${saldo} día(s) ganados y vas a registrar $dias. ¿Seguro? (por ejemplo, si le adelantas vacaciones)')) return;
    try {
      await widget.api.post('/rrhh/asistencia/manual', {'trabajadorId': widget.id, 'estado': 'VACACIONES', 'fecha': desde, 'dias': dias, 'nota': 'Vacaciones', 'usuarioId': widget.api.usuarioId});
      if (mounted) _aviso(context, 'Vacaciones registradas: $dias día(s) desde el $desde. Se le siguen pagando.');
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _nuevoContrato() async {
    final c = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ContratoSheet(api: widget.api, trabajador: _t),
    );
    if (c == null) return;
    await _cargar();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('Contrato listo ✓'),
        content: const Text('Ya está guardado. Ahora puedes verlo o imprimirlo, y luego hacer que el trabajador lo firme con el dedo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Después')),
          OutlinedButton(
            onPressed: () async {
              Navigator.pop(dc);
              mostrarPdf(await pdfContrato(_t, c), 'Contrato ${_nombreDe(_t)}');
            },
            child: const Text('Ver / imprimir'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dc);
              _firmarContrato(c);
            },
            child: const Text('Firmar ahora'),
          ),
        ],
      ),
    );
  }

  Future<void> _firmarContrato(Map<String, dynamic> c) async {
    final f = await _pedirFirma(context, titulo: 'Firma del contrato', detalle: '${_nombreDe(_t)} firma su contrato (${c['tipo']}) con inicio ${_fechaCorta(c['fechaInicio'])}.');
    if (f == null) return;
    try {
      await widget.api.post('/rrhh/contratos/${c['id']}/firma', {}, archivo: f);
      if (mounted) _aviso(context, 'Contrato firmado y guardado en su expediente');
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _agregarDoc() async {
    final tipos = {
      'DNI': 'DNI (copia)',
      'CONTRATO': 'Contrato firmado',
      'CV': 'Currículum',
      'ANTECEDENTES': 'Antecedentes',
      'RENUNCIA': 'Carta de renuncia',
      'MEMO': 'Memorándum / llamada de atención',
      'CERTIFICADO': 'Certificado / estudios',
      'MEDICO': 'Examen o descanso médico',
      'OTRO': 'Otro documento',
    };
    final tipo = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const Padding(padding: EdgeInsets.all(14), child: Text('¿Qué documento vas a guardar?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
          for (final e in tipos.entries) ListTile(title: Text(e.value), onTap: () => Navigator.pop(context, e.key)),
        ]),
      ),
    );
    if (tipo == null || !mounted) return;
    final path = await _archivo(context);
    if (path == null) return;
    try {
      await widget.api.post('/rrhh/trabajadores/${widget.id}/documentos', {'tipo': tipo, 'nombre': tipos[tipo], 'usuarioId': widget.api.usuarioId}, archivo: path);
      if (mounted) _aviso(context, 'Documento guardado');
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _reingresar() async {
    if (!await _confirmar(context, 'Volver a contratar', '¿${_nombreDe(_t)} vuelve a trabajar? Se crea un contrato nuevo con fecha de hoy y se conserva todo su historial.')) return;
    try {
      await widget.api.post('/rrhh/trabajadores/${widget.id}/reingresar', {'usuarioId': widget.api.usuarioId});
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _llamar(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_cargando ? 'Trabajador' : _nombreDe(_t)),
        actions: [
          if (!_cargando && _error == null)
            IconButton(
              tooltip: 'Editar datos',
              icon: const Icon(Icons.edit),
              onPressed: () async {
                final r = await Navigator.of(context).push<int>(MaterialPageRoute(builder: (_) => _TrabajadorForm(api: widget.api, t: _t)));
                if (r != null) _cargar();
              },
            ),
        ],
      ),
      body: _cargando
          ? _esperaW()
          : _error != null
              ? _errorBox(_error!, _cargar)
              : RefreshIndicator(onRefresh: _cargar, child: _cuerpo()),
    );
  }

  Widget _cuerpo() {
    final t = _t;
    final cesado = t['estado'] == 'CESADO';
    final porDia = t['vinculo'] == 'POR_DIAS' || t['modalidadPago'] == 'DIARIO';
    final vac = _mapa(_d['vacaciones']);
    final contratos = _lista(_d['contratos']);
    final docs = _lista(_d['documentos']);
    final pend = _lista(_d['adelantosPendientes']);
    final boletas = _lista(_d['boletas']);
    final pagos = _lista(_d['ultimosPagos']);
    final ceses = _lista(_d['ceses']);
    final resumen = _mapa(_asis?['resumen']);
    return ListView(padding: const EdgeInsets.only(bottom: 40), children: [
      Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          InkWell(onTap: _cambiarFoto, child: Stack(children: [
            _avatar(t, r: 36),
            Positioned(right: 0, bottom: 0, child: CircleAvatar(radius: 11, backgroundColor: Colors.blue, child: const Icon(Icons.camera_alt, size: 13, color: Colors.white))),
          ])),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_nombreDe(t), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
              Text('${t['cargo'] ?? 'Sin cargo'} · ${_vinculoTxt[t['vinculo']] ?? ''}'),
              Text('DNI ${t['dni']}   ·   Ingresó ${_fechaCorta(t['fechaIngreso'])}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
              if (cesado) Text('CESADO el ${_fechaCorta(t['fechaCese'])}', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              if (t['celular'] != null && t['celular'].toString().isNotEmpty)
                Row(children: [
                  InkWell(onTap: () => _llamar('tel:${t['celular']}'), child: Padding(padding: const EdgeInsets.only(top: 4, right: 14), child: Row(children: [const Icon(Icons.phone, size: 16, color: Colors.green), const SizedBox(width: 4), Text('${t['celular']}')]))),
                  InkWell(onTap: () => _llamar('https://wa.me/51${t['celular']}'), child: const Padding(padding: EdgeInsets.only(top: 4), child: Icon(Icons.chat, size: 18, color: Colors.green))),
                ]),
            ]),
          ),
        ]),
      ),
      _tarjetaExpediente(contratos, docs, cesado),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Wrap(spacing: 8, runSpacing: 6, children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.indigo),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _HojaMesPage(api: widget.api, t: t)));
              _cargar();
            },
            icon: const Icon(Icons.menu_book, size: 18),
            label: const Text('Hoja del mes'),
          ),
          if (!cesado) ...[
            FilledButton.icon(onPressed: () => _pago('ADELANTO'), icon: const Icon(Icons.price_change, size: 18), label: const Text('Dar adelanto')),
            FilledButton.tonalIcon(onPressed: _horaExtra, icon: const Icon(Icons.more_time, size: 18), label: const Text('Horas extra')),
            if (t['vinculo'] == 'PLANILLA')
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.teal.shade700),
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _LiquidarMesPage(api: widget.api, t: t)));
                  _cargar();
                },
                icon: const Icon(Icons.calendar_month, size: 18),
                label: const Text('Pagar el mes (paso a paso)'),
              ),
            OutlinedButton.icon(
              onPressed: () async {
                final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (_) => _PeriodoAnteriorSheet(api: widget.api, trabajador: t));
                if (ok == true) _cargar();
              },
              icon: const Icon(Icons.history, size: 18),
              label: const Text('Pagar días pendientes'),
            ),
            OutlinedButton.icon(onPressed: () => _pago('DESCUENTO'), icon: const Icon(Icons.remove_circle_outline, size: 18), label: const Text('Descuento / bono')),
            OutlinedButton.icon(onPressed: () => _pago(porDia ? 'JORNAL' : 'SUELDO'), icon: const Icon(Icons.payments, size: 18), label: Text(porDia ? 'Pagar días' : 'Otro pago')),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.red.shade700),
              onPressed: () async {
                final r = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _CesePage(api: widget.api, t: t)));
                if (r == true) _cargar();
              },
              icon: const Icon(Icons.exit_to_app, size: 18),
              label: const Text('Renuncia / salida'),
            ),
          ] else
            FilledButton.icon(onPressed: _reingresar, icon: const Icon(Icons.replay), label: const Text('Volver a contratar')),
        ]),
      ),
      if (!cesado) _tarjetaSaldo(porDia),
      _seccion('Resumen', icono: Icons.summarize, plegable: true, abierta: false, children: [
        _dato('Forma de pago', '${{'MENSUAL': 'Mensual', 'QUINCENAL': 'Quincenal', 'SEMANAL': 'Semanal', 'DIARIO': 'Diario'}[t['modalidadPago']] ?? ''}${((t['refrigerioDia'] as num?) ?? 0) > 0 ? ' · refrigerio ${_money(t['refrigerioDia'] as num?)}/día' : ''}'),
        _dato(porDia ? 'Pago por día' : 'Sueldo mensual', _money(porDia ? t['pagoDia'] : t['sueldoMensual'])),
        if (t['vinculo'] == 'PLANILLA') ...[
          _dato('Pensión', t['pension'] == 'AFP' ? 'AFP ${t['afp'] ?? ''}' : t['pension'] == 'ONP' ? 'ONP' : 'Sin registrar'),
          _dato('Asignación familiar', t['asignacionFamiliar'] == true ? 'Sí (${t['hijos']} hijo/s)' : 'No'),
          _dato('Régimen', {'GENERAL': 'General', 'MYPE_PEQUENA': 'Pequeña empresa', 'MYPE_MICRO': 'Microempresa'}[t['regimen']] ?? ''),
          if (vac['aplica'] == true) _dato('Vacaciones (saldo)', '${vac['saldo']} días de ${vac['ganados']} ganados (${vac['tomados']} tomados)'),
        ],
        _dato('Adelantos pendientes', _money(_d['totalAdelantosPendientes'] as num?), rojo: ((_d['totalAdelantosPendientes'] as num?) ?? 0) > 0),
        if (t['banco'] != null) _dato('Banco', '${t['banco']} ${t['cuentaBancaria'] ?? ''}'),
        if (t['emergenciaNombre'] != null) _dato('Emergencia', '${t['emergenciaNombre']} ${t['emergenciaTelefono'] ?? ''}'),
      ]),
      if (pend.isNotEmpty)
        _seccion('Adelantos que debe', icono: Icons.warning_amber, children: [
          for (final p in pend)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${_money(p['monto'])} · ${p['tipo']}'),
              subtitle: Text('${_fechaCorta(p['fecha'])}${p['concepto'] != null ? ' · ${p['concepto']}' : ''}'),
              trailing: p['fotoUrl'] != null ? const Icon(Icons.photo, color: Colors.blue) : null,
              onTap: () => _verArchivo(context, p['fotoUrl']?.toString(), titulo: 'Recibo del adelanto'),
            ),
          const Text('Se descuentan solos al generar la boleta o al pagar los días.', style: TextStyle(fontSize: 12, color: Colors.black54)),
        ]),
      _seccion('Contratos', icono: Icons.description, plegable: true, abierta: true, accion: TextButton.icon(onPressed: cesado ? null : _nuevoContrato, icon: const Icon(Icons.add), label: const Text('Nuevo / renovar')), children: [
        if (contratos.isEmpty) FilledButton.icon(onPressed: cesado ? null : _nuevoContrato, icon: const Icon(Icons.note_add), label: const Text('Este trabajador no tiene contrato: generarlo ahora')),
        for (final c in contratos)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(c['estado'] == 'VIGENTE' ? Icons.verified : Icons.history, color: c['estado'] == 'VIGENTE' ? Colors.green : Colors.grey),
            title: Text('${{'INDEFINIDO': 'Indefinido', 'PLAZO_FIJO': 'Plazo fijo', 'POR_DIAS': 'Por días', 'LOCACION': 'Honorarios'}[c['tipo']] ?? c['tipo']} · ${_money(c['remuneracion'])}'),
            subtitle: Text('Desde ${_fechaCorta(c['fechaInicio'])}${c['fechaFin'] != null ? ' hasta ${_fechaCorta(c['fechaFin'])}' : ''} · ${c['estado']}${c['firmaUrl'] != null ? ' · FIRMADO ✓' : ' · sin firma'}'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: c['firmaUrl'] == null ? 'Firmar contrato' : 'Firmar de nuevo',
                icon: Icon(Icons.draw, color: c['firmaUrl'] == null ? Colors.orange : Colors.green),
                onPressed: () => _firmarContrato(c),
              ),
              IconButton(
                tooltip: 'Imprimir contrato',
                icon: const Icon(Icons.print),
                onPressed: () async => mostrarPdf(await pdfContrato(t, c, firma: await widget.api.bytes(c['firmaUrl']?.toString())), 'Contrato ${_nombreDe(t)}'),
              ),
            ]),
          ),
      ]),
      _seccion('Archivo del trabajador', icono: Icons.folder_shared, plegable: true, abierta: true, accion: TextButton.icon(onPressed: _agregarDoc, icon: const Icon(Icons.add_a_photo), label: const Text('Guardar')), children: [
        if (docs.isEmpty) const Text('Aquí guardas el DNI, contrato firmado, CV, renuncia, memos… Toca "Guardar" y toma la foto.'),
        for (final d in docs)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(_esImagen(d['url'].toString()) ? Icons.image : Icons.picture_as_pdf, color: Colors.blueGrey),
            title: Text(d['nombre'].toString()),
            subtitle: Text('${d['tipo']} · ${_fechaCorta(d['createdAt'])}'),
            onTap: () => _verArchivo(context, d['url']?.toString(), titulo: d['nombre'].toString()),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (!await _confirmar(context, 'Quitar de la lista', 'El archivo queda guardado en el servidor, solo deja de mostrarse aquí.')) return;
                await widget.api.borrar('/rrhh/documentos/${d['id']}');
                _cargar();
              },
            ),
          ),
      ]),
      _seccion('Asistencia de ${_mesTexto(_mesAsis)}', icono: Icons.event_available, plegable: true, abierta: false, accion: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.chevron_left), onPressed: () { _mesAsis = _mesMas(_mesAsis, -1); _cargar(); }),
        IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.chevron_right), onPressed: _mesAsis == _mesActual() ? null : () { _mesAsis = _mesMas(_mesAsis, 1); _cargar(); }),
      ]), children: [
        Wrap(spacing: 8, children: [
          Chip(label: Text('Asistió: ${resumen['presentes'] ?? 0}')),
          Chip(label: Text('Tardanzas: ${resumen['tardanzas'] ?? 0} (${resumen['minutosTarde'] ?? 0} min)')),
          Chip(label: Text('Faltas: ${resumen['faltas'] ?? 0}')),
          Chip(label: Text('Permisos/vacac.: ${((resumen['permisos'] as num?) ?? 0) + ((resumen['vacaciones'] as num?) ?? 0)}')),
        ]),
        for (final a in _lista(_asis?['dias']).reversed.take(31))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${a['fecha']} · ${_estadoAsisTxt[a['estado']] ?? a['estado']}', style: TextStyle(color: _colorAsis(a['estado'].toString()))),
            subtitle: Text('${_hora(a['horaEntrada'])} → ${_hora(a['horaSalida'])}${a['horas'] != null ? ' · ${a['horas']} h' : ''}${a['pagadoJornal'] == true ? ' · pagado' : ''}'),
            trailing: a['fotoEntrada'] != null ? const Icon(Icons.photo_camera, color: Colors.blue, size: 18) : null,
            onTap: a['fotoEntrada'] != null ? () => _verArchivo(context, a['fotoEntrada'].toString(), titulo: 'Entrada ${a['fecha']}') : null,
          ),
      ]),
      if (_heLista.where((h) => h['estado'] != 'ANULADA').isNotEmpty)
        _seccion('Horas extra de este mes', icono: Icons.more_time, children: [
          for (final h in _heLista.where((h) => h['estado'] != 'ANULADA'))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${h['fecha']} · ${h['horas']} h · ${_money(h['monto'] as num?)}'),
              subtitle: Text('${h['detalle'] ?? ''}${h['nota'] != null ? '\n${h['nota']}' : ''}${h['pagada'] == true ? '\n(ya pagadas)' : ''}'),
              trailing: h['pagada'] == true
                  ? const Icon(Icons.check_circle, color: Colors.green)
                  : IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        if (!await _confirmar(context, 'Anular horas extra', '¿Anular estas horas extra?', si: 'Sí, anular', color: Colors.red)) return;
                        try {
                          await widget.api.post('/rrhh/horas-extra/${h['id']}/anular', {});
                          _cargar();
                        } catch (e) {
                          if (mounted) _aviso(context, e.toString(), error: true);
                        }
                      },
                    ),
            ),
        ]),
      if (vac['aplica'] == true)
        _seccion('Vacaciones', icono: Icons.beach_access, plegable: true, abierta: false, accion: TextButton.icon(onPressed: cesado ? null : () => _registrarVacaciones(vac), icon: const Icon(Icons.add), label: const Text('Registrar vacaciones')), children: [
          _dato('Le corresponden', '${vac['diasPorAnio']} días al año ${vac['personalizado'] == true ? '(configurado por ti)' : '(según la ley)'}'),
          _dato('Ganados hasta hoy', '${vac['ganados']} días'),
          _dato('Ya tomados', '${vac['tomados']} días'),
          _dato('Saldo', '${vac['saldo']} días', rojo: false),
          _dato('Próximo aniversario', '${vac['proximoAniversario']}'),
          const SizedBox(height: 4),
          if (_lista(vac['periodos']).isEmpty) const Text('Aún no tomó vacaciones. Puedes registrarlas partidas (ej: 15 días ahora y 15 después).', style: TextStyle(fontSize: 12, color: Colors.black54)),
          for (final p in _lista(vac['periodos'])) Text('• Del ${p['desde']} al ${p['hasta']} (${p['dias']} días)', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 4),
          const Text('Durante sus vacaciones se le sigue pagando su sueldo normal.', style: TextStyle(fontSize: 12, color: Colors.black54)),
        ]),
      _seccion('Boletas y beneficios', icono: Icons.receipt_long, plegable: true, abierta: false, children: [
        if (boletas.isEmpty) const Text('Todavía no hay boletas'),
        for (final b in boletas)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${{'SUELDO': 'Sueldo', 'GRATIFICACION': 'Gratificación', 'CTS': 'CTS', 'LIQUIDACION': 'Liquidación'}[b['tipo']] ?? b['tipo']} ${b['periodo']} · ${_money(b['neto'])}'),
            subtitle: Text(b['estado'] == 'ANULADA' ? 'ANULADA' : b['pagoId'] != null ? 'Pagada' : 'Pendiente de pago'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _BoletaPage(api: widget.api, id: b['id'] as int)));
              _cargar();
            },
          ),
      ]),
      _seccion('Últimos pagos', icono: Icons.payments, children: [
        if (pagos.isEmpty) const Text('Sin pagos registrados'),
        for (final p in pagos)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${p['tipo']} · ${_money(p['monto'])}', style: TextStyle(decoration: p['estado'] == 'ANULADO' ? TextDecoration.lineThrough : null)),
            subtitle: Text('${_fechaCorta(p['fecha'])} · ${p['usuarioNombre'] ?? ''}${p['concepto'] != null ? '\n${p['concepto']}' : ''}'),
            trailing: IconButton(tooltip: 'Recibo de entrega', icon: const Icon(Icons.receipt, color: Colors.blue), onPressed: () => _reciboPago(context, widget.api, p, t)),
            onTap: () => _verArchivo(context, p['fotoUrl']?.toString(), titulo: 'Foto de la entrega'),
          ),
      ]),
      if (ceses.isNotEmpty)
        _seccion('Salidas anteriores', icono: Icons.exit_to_app, plegable: true, abierta: false, children: [
          for (final c in ceses)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${_fechaCorta(c['fecha'])} · ${c['motivo']}'),
              subtitle: Text('Liquidación ${_money(c['liquidacionTotal'])} · ${c['estadoLiquidacion']}'),
              trailing: c['cartaUrl'] != null ? const Icon(Icons.attach_file) : null,
              onTap: () => _verArchivo(context, c['cartaUrl']?.toString(), titulo: 'Carta'),
            ),
        ]),
    ]);
  }

  static const _docsExp = [
    ['DNI', 'DNI (parte de adelante)', '1'],
    ['DNIREV', 'DNI (parte de atrás)', '1'],
    ['CV', 'Hoja de vida / CV', '1'],
    ['ANTECEDENTES', 'Antecedentes policiales / penales', '1'],
    ['FOTO', 'Foto del trabajador', '0'],
    ['RECIBO', 'Recibo de luz o agua (domicilio)', '0'],
    ['MEDICO', 'Certificado médico', '0'],
  ];

  Future<void> _subirDoc(String tipo, String nombre) async {
    final path = await _archivo(context);
    if (path == null) return;
    try {
      await widget.api.post('/rrhh/trabajadores/${widget.id}/documentos', {'tipo': tipo, 'nombre': nombre, 'usuarioId': widget.api.usuarioId}, archivo: path);
      if (mounted) _aviso(context, '$nombre guardado');
      await _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Widget _tarjetaExpediente(List<Map<String, dynamic>> contratos, List<Map<String, dynamic>> docs, bool cesado) {
    final tiene = docs.map((d) => d['tipo']).toSet();
    final oblig = _docsExp.where((d) => d[2] == '1').toList();
    final hechos = oblig.where((d) => tiene.contains(d[0])).length;
    final vig = contratos.where((c) => c['estado'] == 'VIGENTE').toList();
    final firmado = vig.isNotEmpty && vig.first['firmaUrl'] != null;
    final listo = hechos == oblig.length && firmado;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      color: listo ? Colors.green.shade50 : Colors.amber.shade50,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(listo ? Icons.verified_user : Icons.folder_shared, color: listo ? Colors.green : Colors.orange.shade800),
            const SizedBox(width: 8),
            Expanded(child: Text(listo ? 'Expediente completo' : 'Expediente por completar', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
          ]),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: oblig.isEmpty ? 1 : hechos / oblig.length, minHeight: 6, borderRadius: BorderRadius.circular(4)),
          const SizedBox(height: 6),
          Text('Documentos: $hechos de ${oblig.length} · Contrato: ${vig.isEmpty ? 'falta generarlo' : firmado ? 'firmado ✓' : 'falta la firma'}', style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 6),
          for (final d in _docsExp)
            Builder(builder: (_) {
              final ya = docs.where((x) => x['tipo'] == d[0]).toList();
              return ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                contentPadding: EdgeInsets.zero,
                leading: Icon(ya.isNotEmpty ? Icons.check_circle : Icons.radio_button_unchecked, color: ya.isNotEmpty ? Colors.green : Colors.grey),
                title: Text('${d[1]}${d[2] == '0' ? ' (opcional)' : ''}'),
                onTap: ya.isEmpty ? null : () => _verArchivo(context, ya.first['url']?.toString(), titulo: d[1]),
                trailing: cesado ? null : TextButton.icon(onPressed: () => _subirDoc(d[0], d[1]), icon: Icon(ya.isEmpty ? Icons.add_a_photo : Icons.autorenew, size: 18), label: Text(ya.isEmpty ? 'Subir' : 'Cambiar')),
              );
            }),
          const Text('Puedes tomar foto, elegir de la galería o subir un PDF.', style: TextStyle(fontSize: 11, color: Colors.black54)),
          if (!cesado)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(spacing: 8, children: [
                if (vig.isEmpty) FilledButton.icon(onPressed: _nuevoContrato, icon: const Icon(Icons.note_add, size: 18), label: const Text('Generar contrato')),
                if (vig.isNotEmpty) OutlinedButton.icon(onPressed: () async => mostrarPdf(await pdfContrato(_t, vig.first, firma: await widget.api.bytes(vig.first['firmaUrl']?.toString())), 'Contrato ${_nombreDe(_t)}'), icon: const Icon(Icons.print, size: 18), label: const Text('Ver contrato')),
                if (vig.isNotEmpty && !firmado) FilledButton.icon(onPressed: () => _firmarContrato(vig.first), icon: const Icon(Icons.draw, size: 18), label: const Text('Hacer firmar')),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _tarjetaSaldo(bool porDia) {
    final s = _saldo;
    if (s.isEmpty) return const SizedBox.shrink();
    final saldo = (s['saldo'] as num?) ?? 0;
    final modal = {'MENSUAL': 'del mes', 'QUINCENAL': 'de la quincena', 'SEMANAL': 'de la semana', 'DIARIO': 'por pagar'}[s['modalidad']] ?? '';
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      color: saldo > 0 ? Colors.green.shade50 : Colors.amber.shade50,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('SALDO HOY $modal'.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black54)),
          Text(_money(saldo), style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: saldo >= 0 ? Colors.green.shade800 : Colors.red)),
          if (s['modalidad'] != 'DIARIO') Text('Periodo: ${s['desde']} al ${s['hasta']}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
          const Divider(height: 18),
          _lineaMonto('${s['diasPagables']} día(s) asistidos/pagables × ${_money(s['tarifaDia'] as num?)}', s['ganado'] as num?),
          if (((s['extraFeriados'] as num?) ?? 0) > 0) _lineaMonto('Feriados trabajados (${s['feriadosTrabajados']}) · pago extra', s['extraFeriados'] as num?),
          if (((s['horasExtra'] as num?) ?? 0) > 0) _lineaMonto('Horas extra (${s['horasExtraN']} h)', s['horasExtra'] as num?),
          if (((s['bonos'] as num?) ?? 0) > 0) _lineaMonto('Bonos', s['bonos'] as num?),
          if (((s['descuentos'] as num?) ?? 0) > 0) _lineaMonto('Descuentos (faltas, horas, daños…)', -((s['descuentos'] as num?) ?? 0), rojo: true),
          if (((s['feriadosPagados'] as num?) ?? 0) > 0) Text('Incluye ${s['feriadosPagados']} feriado(s) pagado(s) por ser planilla', style: const TextStyle(fontSize: 12, color: Colors.black54)),
          if (((s['pagado'] as num?) ?? 0) > 0) _lineaMonto('Ya pagado en este periodo', -((s['pagado'] as num?) ?? 0)),
          for (final pc in _lista(s['pagosContados']))
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 2),
              child: Row(children: [
                Expanded(child: Text('• ${pc['tipo']} ${_money(pc['monto'] as num?)} · mes ${pc['periodo'] ?? '-'}${(pc['concepto'] ?? '').toString().isNotEmpty ? ' · ${pc['concepto']}' : ''}', style: const TextStyle(fontSize: 11, color: Colors.black54))),
                InkWell(onTap: () => _cambiarMesPago(pc), child: const Padding(padding: EdgeInsets.all(4), child: Text('¿Es de otro mes?', style: TextStyle(fontSize: 11, color: Colors.blue, decoration: TextDecoration.underline)))),
              ]),
            ),
          if (((s['adelantos'] as num?) ?? 0) > 0) _lineaMonto('Adelantos que debe', -((s['adelantos'] as num?) ?? 0), rojo: true),
          if (((s['faltas'] as num?) ?? 0) > 0) Text('Faltas: ${s['faltas']} (no suman)', style: const TextStyle(fontSize: 12, color: Colors.red)),
          if (((s['sinMarcar'] as num?) ?? 0) > 0) Text('Hay ${s['sinMarcar']} día(s) sin marcar asistencia: no se están sumando.', style: const TextStyle(fontSize: 12, color: Colors.deepOrange)),
          if (((s['refrigerioMes'] as num?) ?? 0) > 0) Text('Bono de refrigerio este mes: ${_money(s['refrigerioMes'] as num?)}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 8),
          if (saldo > 0)
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: () async {
                final ok = await showModalBottomSheet<bool>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => porDia
                      ? _JornalSheet(api: widget.api, trabajador: _t)
                      : _PagoSheet(api: widget.api, trabajador: _t, tipoInicial: 'SUELDO', montoInicial: saldo.toDouble(), conceptoInicial: 'Pago del periodo ${s['desde']} al ${s['hasta']}'),
                );
                if (ok == true) _cargar();
              },
              icon: const Icon(Icons.payments),
              label: Text('Pagar ${_money(saldo)}'),
            ),
        ]),
      ),
    );
  }

  Widget _dato(String k, String v, {bool rojo = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 130, child: Text(k, style: const TextStyle(color: Colors.black54, fontSize: 13))),
          Expanded(child: Text(v, style: TextStyle(fontWeight: FontWeight.w600, color: rojo ? Colors.red : null))),
        ]),
      );
}

// ===========================================================================
// HOJA: registrar un pago / adelanto (con foto del recibo)
// ===========================================================================
class _PagoSheet extends StatefulWidget {
  const _PagoSheet({required this.api, required this.trabajador, this.tipoInicial = 'ADELANTO', this.montoInicial, this.conceptoInicial, this.valorHora, this.tarifaDia, this.periodo});
  final String? periodo;
  final _Api api;
  final Map<String, dynamic> trabajador;
  final String tipoInicial;
  final double? montoInicial;
  final String? conceptoInicial;
  final double? valorHora;
  final double? tarifaDia;
  @override
  State<_PagoSheet> createState() => _PagoSheetState();
}

class _PagoSheetState extends State<_PagoSheet> {
  late final _monto = TextEditingController(text: widget.montoInicial == null ? '' : widget.montoInicial!.toStringAsFixed(2));
  late final _concepto = TextEditingController(text: widget.conceptoInicial ?? '');
  late String _tipo = widget.tipoInicial == 'JORNAL' ? 'ADELANTO' : widget.tipoInicial;
  bool _caja = true;
  String? _mesPago; // mes al que pertenece el pago (por defecto, el actual)
  String? _fotoPath;
  String? _firma;
  String? _motivo;
  final _horasNo = TextEditingController();
  bool _enviando = false;

  static const _ayuda = {
    'ADELANTO': 'Dinero que se le da antes de su pago. Se descuenta solo en su próxima boleta.',
    'PRESTAMO': 'Préstamo personal. También se descuenta de su boleta.',
    'QUINCENA': 'Pago de media quincena. Se descuenta de la boleta del mes.',
    'SUELDO': 'Pago libre de sueldo (para pagos fuera de la boleta).',
    'VACACIONES': 'Pago de sus vacaciones.',
    'BONO': 'Dinero extra que se suma a su boleta (no sale de caja ahora).',
    'DESCUENTO': 'Se resta de su saldo o boleta (falta, horas que no vino, daños…). No sale de caja.',
  };

  @override
  void dispose() {
    _monto.dispose();
    _concepto.dispose();
    _horasNo.dispose();
    super.dispose();
  }

  void _elegirMotivo(String m) {
    setState(() {
      _motivo = m;
      if (m == 'Falta (1 día)' && widget.tarifaDia != null) {
        _monto.text = widget.tarifaDia!.toStringAsFixed(2);
        _concepto.text = 'Falta';
      } else if (m == 'Horas que no vino') {
        _concepto.text = 'Horas no trabajadas';
      } else {
        _concepto.text = m;
      }
    });
  }

  void _calcHoras(String v) {
    final h = double.tryParse(v.replaceAll(',', '.')) ?? 0;
    if (widget.valorHora != null) {
      setState(() {
        _monto.text = (h * widget.valorHora!).toStringAsFixed(2);
        _concepto.text = 'Horas no trabajadas ($h h)';
      });
    }
  }

  bool _confirmoSucursal = false;

  Future<void> _enviar({bool confirmado = false}) async {
    final monto = double.tryParse(_monto.text.replaceAll(',', '.')) ?? 0;
    if (monto <= 0) {
      _aviso(context, 'Escribe el monto', error: true);
      return;
    }
    final concepto = _tipo == 'BONO' || _tipo == 'DESCUENTO';
    if ((_tipo == 'ADELANTO' || _tipo == 'PRESTAMO') && _concepto.text.trim().length < 3) {
      _aviso(context, 'Escribe para qué es el adelanto (así después te acuerdas)', error: true);
      return;
    }
    if (!concepto && _fotoPath == null) {
      _aviso(context, 'Toma una foto del recibo firmado o del trabajador recibiendo el dinero', error: true);
      return;
    }
    if (!concepto && _firma == null) {
      _aviso(context, 'El trabajador debe firmar el recibo', error: true);
      return;
    }
    setState(() => _enviando = true);
    try {
      await widget.api.post('/rrhh/pagos', {
        'trabajadorId': widget.trabajador['id'],
        'tipo': _tipo,
        'monto': monto,
        if (_mesPago != null || widget.periodo != null) 'periodo': _mesPago ?? widget.periodo,
        'concepto': _concepto.text.trim(),
        'desdeCaja': concepto ? false : _caja,
        'usuarioId': widget.api.usuarioId,
        'usuarioNombre': widget.api.usuarioNombre,
        'sucursalId': widget.api.sucursalId > 0 ? widget.api.sucursalId : null,
        if (confirmado) 'confirmarExceso': true,
        if (_confirmoSucursal) 'confirmarSucursal': true,
      }, archivo: _fotoPath, firma: _firma);
      if (mounted) {
        Navigator.pop(context, true);
        _aviso(context, '$_tipo de ${_money(monto)} registrado');
      }
    } catch (e) {
      final m = e.toString();
      if (m.contains('CONFIRMAR_SUCURSAL') && mounted) {
        setState(() => _enviando = false);
        if (await _confirmar(context, 'Otra sucursal', m.substring(m.indexOf('CONFIRMAR_SUCURSAL')).replaceFirst('CONFIRMAR_SUCURSAL: ', ''), si: 'Sí, registrar el pago')) {
          _confirmoSucursal = true;
          return _enviar(confirmado: confirmado);
        }
        return;
      }
      if (m.startsWith('CONFIRMAR') && mounted) {
        setState(() => _enviando = false);
        if (await _confirmar(context, 'Adelanto alto', m.replaceFirst('CONFIRMAR: ', ''), si: 'Sí, dar el adelanto')) {
          return _enviar(confirmado: true);
        }
        return;
      }
      if (mounted) _aviso(context, m, error: true);
    }
    if (mounted) setState(() => _enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.trabajador;
    final porDia = t['vinculo'] == 'POR_DIAS' || t['modalidadPago'] == 'DIARIO';
    final tipos = porDia ? ['ADELANTO', 'BONO', 'DESCUENTO'] : ['ADELANTO', 'PRESTAMO', 'QUINCENA', 'SUELDO', 'VACACIONES', 'BONO', 'DESCUENTO'];
    final concepto = _tipo == 'BONO' || _tipo == 'DESCUENTO';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Pago a ${_nombreDe(t)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          Wrap(spacing: 6, children: [
            for (final x in tipos) ChoiceChip(label: Text({'ADELANTO': 'Adelanto', 'PRESTAMO': 'Préstamo', 'QUINCENA': 'Quincena', 'SUELDO': 'Sueldo', 'VACACIONES': 'Vacaciones', 'BONO': 'Bono', 'DESCUENTO': 'Descuento'}[x]!), selected: _tipo == x, onSelected: (_) => setState(() => _tipo = x)),
          ]),
          const SizedBox(height: 6),
          Text(_ayuda[_tipo] ?? '', style: const TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 10),
          TextField(
            controller: _monto,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            decoration: const InputDecoration(prefixText: 'S/ ', labelText: 'Monto', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _concepto,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: (_tipo == 'ADELANTO' || _tipo == 'PRESTAMO') ? '¿Para qué es? (obligatorio)' : 'Observación (opcional)',
              hintText: 'Ej: para pagar el alquiler, para medicinas…',
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          if (_tipo == 'SUELDO' || _tipo == 'QUINCENA') ...[
            const SizedBox(height: 8),
            const Text('¿De qué mes es este pago?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            Wrap(spacing: 6, children: [
              for (var i = 0; i < 3; i++)
                Builder(builder: (_) {
                  final h = DateTime.now();
                  final m = DateFormat('yyyy-MM').format(DateTime(h.year, h.month - i, 1));
                  return ChoiceChip(
                    label: Text(i == 0 ? '$m (este mes)' : m),
                    selected: (_mesPago ?? _mesActual()) == m,
                    onSelected: (_) => setState(() => _mesPago = m),
                  );
                }),
            ]),
          ],
          if (_tipo == 'DESCUENTO') ...[
            const SizedBox(height: 4),
            const Text('¿Por qué se descuenta?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            Wrap(spacing: 6, children: [
              for (final m in const ['Falta (1 día)', 'Horas que no vino', 'Tardanza', 'Daño o rotura', 'Faltante / error', 'Otro'])
                ChoiceChip(label: Text(m), selected: _motivo == m, onSelected: (_) => _elegirMotivo(m)),
            ]),
            if (_motivo == 'Horas que no vino')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  controller: _horasNo,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: _calcHoras,
                  decoration: InputDecoration(labelText: '¿Cuántas horas no vino?', helperText: widget.valorHora == null ? null : 'Cada hora vale ${_money(widget.valorHora)}', border: const OutlineInputBorder(), isDense: true),
                ),
              ),
            const Text('El monto lo puedes cambiar a mano. Se resta de su saldo / boleta.', style: TextStyle(fontSize: 12, color: Colors.black54)),
          ],
          if (!concepto) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('El dinero sale de la caja de hoy'),
              subtitle: Text(_caja ? 'Se registra la salida en caja (necesita caja abierta).' : 'No se toca la caja (se pagó de otro dinero).'),
              value: _caja,
              onChanged: (v) => setState(() => _caja = v),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final f = await _foto(context);
                if (f != null) setState(() => _fotoPath = f);
              },
              icon: Icon(_fotoPath == null ? Icons.photo_camera : Icons.check_circle, color: _fotoPath == null ? null : Colors.green),
              label: Text(_fotoPath == null ? 'Tomar foto del recibo / entrega (obligatorio)' : 'Foto lista · tocar para cambiar'),
            ),
            _botonFirma(_firma, () async {
              final f = await _pedirFirma(context, titulo: 'Firma de recepción', detalle: 'Yo, ${_nombreDe(widget.trabajador)}, recibí ${_money(double.tryParse(_monto.text.replaceAll(',', '.')) ?? 0)} por concepto de $_tipo.');
              if (f != null) setState(() => _firma = f);
            }),
          ],
          const SizedBox(height: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _enviando ? null : _enviar,
            icon: _enviando ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
            label: const Text('Registrar'),
          ),
        ]),
      ),
    );
  }
}

// ===========================================================================
// HOJA: pagar días trabajados (personal por días)
// ===========================================================================
class _JornalSheet extends StatefulWidget {
  const _JornalSheet({required this.api, required this.trabajador});
  final _Api api;
  final Map<String, dynamic> trabajador;
  @override
  State<_JornalSheet> createState() => _JornalSheetState();
}

class _JornalSheetState extends State<_JornalSheet> {
  Map<String, dynamic> _j = {};
  bool _cargando = true;
  bool _enviando = false;
  bool _caja = true;
  String? _foto_;
  String? _firma;
  String? _error;
  final _ajH = TextEditingController();
  final _ajM = TextEditingController();
  String? _hasta; // último día que se paga (para pagar un mes a la vez)

  double _num_(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _ajH.dispose();
    _ajM.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      final v = await widget.api.get('/rrhh/jornal/${widget.trabajador['id']}', {'ajusteHoras': _num_(_ajH), 'ajusteMonto': _num_(_ajM), if (_hasta != null) 'hasta': _hasta});
      if (mounted) setState(() { _j = _mapa(v); _cargando = false; _error = null; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _cargando = false; });
    }
  }

  Future<void> _pagar() async {
    if (_foto_ == null) {
      _aviso(context, 'Toma la foto del trabajador recibiendo su pago', error: true);
      return;
    }
    if (_firma == null) {
      _aviso(context, 'El trabajador debe firmar el recibo', error: true);
      return;
    }
    setState(() => _enviando = true);
    try {
      await widget.api.post('/rrhh/jornal/pagar', {
        'trabajadorId': widget.trabajador['id'], 'desdeCaja': _caja, 'usuarioId': widget.api.usuarioId,
        'ajusteHoras': _num_(_ajH), 'ajusteMonto': _num_(_ajM), if (_hasta != null) 'hasta': _hasta,
        'usuarioNombre': widget.api.usuarioNombre, 'sucursalId': widget.api.sucursalId > 0 ? widget.api.sucursalId : null,
      }, archivo: _foto_, firma: _firma);
      if (mounted) {
        Navigator.pop(context, true);
        _aviso(context, 'Pago registrado: ${_money(_j['neto'] as num?)}');
      }
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.trabajador;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: _cargando
            ? _esperaW()
            : _error != null
                ? Text(_error!)
                : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Pagar a ${_nombreDe(t)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    if (_lista(_j['meses']).length > 1) ...[
                      const Text('¿Qué mes vas a pagar?', style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Wrap(spacing: 6, children: [
                        for (final m in _lista(_j['meses']))
                          ChoiceChip(
                            label: Text('${m['mes']} · ${m['dias']} día(s) · ${_money(m['monto'] as num?)}'),
                            selected: _hasta != null && _hasta!.startsWith(m['mes'].toString()),
                            onSelected: (_) {
                              // se pagan los días hasta el último día de ese mes, sin tocar los meses siguientes
                              final p = m['mes'].toString().split('-');
                              final ult = DateTime(int.parse(p[0]), int.parse(p[1]) + 1, 0);
                              _hasta = '${p[0]}-${p[1]}-${ult.day.toString().padLeft(2, '0')}';
                              setState(() => _cargando = true);
                              _cargar();
                            },
                          ),
                        ChoiceChip(
                          label: const Text('Todo junto'),
                          selected: _hasta == null,
                          onSelected: (_) {
                            _hasta = null;
                            setState(() => _cargando = true);
                            _cargar();
                          },
                        ),
                      ]),
                      const SizedBox(height: 8),
                    ],
                    Text('Días trabajados sin pagar: ${_j['cantidad']}  (${_money(_mapa(_j['trabajador'])['pagoDia'] as num?)} por día)'),
                    if ((_j['detalleDias'] as List?)?.isNotEmpty ?? false)
                      for (final d in _lista(_j['detalleDias']))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1),
                          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                            Text('${_fechaCorta(d['fecha']).substring(0, 5)} · ${d['estado'] == 'MEDIO_DIA' ? 'parte del día (${d['fraccion']}${d['horas'] != null ? ' · ${d['horas']} h' : ''})' : 'día completo'}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                            Text(_money(d['monto'] as num?), style: const TextStyle(fontSize: 12)),
                          ]),
                        ),
                    const Divider(height: 22),
                    Text('Ajustes al pagar (opcional). Cada hora vale ${_money(_j['valorHora'] as num?)} (jornada de ${_j['jornadaHoras']} h).', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(child: TextField(controller: _ajH, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), onSubmitted: (_) => _cargar(), decoration: const InputDecoration(labelText: 'Horas ± (ej. 2 o -1.5)', border: OutlineInputBorder(), isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: _ajM, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), onSubmitted: (_) => _cargar(), decoration: const InputDecoration(labelText: 'Monto ± (S/)', border: OutlineInputBorder(), isDense: true))),
                    ]),
                    Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: _cargar, icon: const Icon(Icons.refresh, size: 18), label: const Text('Recalcular'))),
                    if (((_j['ajusteDeHoras'] as num?) ?? 0) != 0) _fila('Ajuste por horas', _money(_j['ajusteDeHoras'] as num?)),
                    if (((_j['ajusteMonto'] as num?) ?? 0) != 0) _fila('Ajuste de monto', _money(_j['ajusteMonto'] as num?)),
                    _fila('Total ganado', _money(_j['bruto'] as num?)),
                    if (((_j['descuento'] as num?) ?? 0) > 0) _fila('Menos adelantos', '- ${_money(_j['descuento'] as num?)}', rojo: true),
                    _fila('A PAGAR', _money(_j['neto'] as num?), grande: true),
                    if (((_j['cantidad'] as num?) ?? 0) == 0)
                      const Padding(padding: EdgeInsets.only(top: 10), child: Text('No tiene días pendientes. Primero marca su asistencia en la pestaña "Hoy".', style: TextStyle(color: Colors.red)))
                    else ...[
                      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('El dinero sale de la caja de hoy'), value: _caja, onChanged: (v) => setState(() => _caja = v)),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final f = await _foto(context);
                          if (f != null) setState(() => _foto_ = f);
                        },
                        icon: Icon(_foto_ == null ? Icons.photo_camera : Icons.check_circle, color: _foto_ == null ? null : Colors.green),
                        label: Text(_foto_ == null ? 'Tomar foto de la entrega (obligatorio)' : 'Foto lista · tocar para cambiar'),
                      ),
                      _botonFirma(_firma, () async {
                        final f = await _pedirFirma(context, titulo: 'Firma de recepción', detalle: 'Yo, ${_nombreDe(t)}, recibí ${_money(_j['neto'] as num?)} por ${_j['cantidad']} día(s) trabajado(s).');
                        if (f != null) setState(() => _firma = f);
                      }),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                        onPressed: (_enviando || ((_j['neto'] as num?) ?? 0) <= 0) ? null : _pagar,
                        icon: const Icon(Icons.check),
                        label: Text(_enviando ? 'Guardando…' : 'Pagar ${_money(_j['neto'] as num?)}'),
                      ),
                    ],
                  ]),
      ),
    );
  }

  Widget _fila(String a, String b, {bool rojo = false, bool grande = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(a, style: TextStyle(fontSize: grande ? 17 : 14, fontWeight: grande ? FontWeight.bold : null)),
          Text(b, style: TextStyle(fontSize: grande ? 20 : 14, fontWeight: FontWeight.bold, color: rojo ? Colors.red : null)),
        ]),
      );
}

// ===========================================================================
// HOJA: nuevo contrato / renovación
// ===========================================================================
class _ContratoSheet extends StatefulWidget {
  const _ContratoSheet({required this.api, required this.trabajador});
  final _Api api;
  final Map<String, dynamic> trabajador;
  @override
  State<_ContratoSheet> createState() => _ContratoSheetState();
}

class _ContratoSheetState extends State<_ContratoSheet> {
  late String _tipo = widget.trabajador['vinculo'] == 'POR_DIAS' ? 'POR_DIAS' : widget.trabajador['vinculo'] == 'LOCACION' ? 'LOCACION' : 'INDEFINIDO';
  String _inicio = _hoy();
  String? _fin;
  late final TextEditingController _rem = TextEditingController(
      text: '${(widget.trabajador['vinculo'] == 'POR_DIAS' ? widget.trabajador['pagoDia'] : widget.trabajador['sueldoMensual']) ?? ''}');
  late final TextEditingController _cargo = TextEditingController(text: widget.trabajador['cargo']?.toString() ?? '');
  bool _actualizar = true;
  bool _enviando = false;
  final _funciones = TextEditingController();
  final _jornada = TextEditingController(text: 'de lunes a sábado, de 8:00 a.m. a 6:00 p.m., con una hora de refrigerio; descanso semanal obligatorio el domingo');
  final _lugar = TextEditingController(text: 'Atalaya, Ucayali (local de la empresa)');

  static const _sugerencias = {
    'Cajero(a)': 'Atención al público; registro de préstamos, renovaciones y pagos; cobro de intereses; manejo, arqueo y cuadre diario de la caja; custodia de prendas y documentos.',
    'Tasador(a)': 'Evaluación y tasación de bienes en garantía; atención al cliente; registro y custodia de las prendas; apoyo en la venta de bienes adjudicados.',
    'Vendedor(a)': 'Atención y venta de bienes en tienda; registro de ventas y cobros; orden y limpieza de la mercadería; reposición y control de stock.',
    'Seguridad': 'Vigilancia y control de ingreso y salida de personas y bienes; resguardo del local y de las prendas; reporte de incidencias.',
    'Limpieza': 'Limpieza y mantenimiento del local y sus ambientes; apoyo en el orden de almacén.',
    'Cobranza': 'Visita y contacto con clientes con pagos pendientes; recordatorios de pago; entrega de avisos; reporte diario de gestiones.',
  };

  Future<void> _guardar() async {
    if (_tipo == 'PLAZO_FIJO' && _fin == null) {
      _aviso(context, 'El contrato a plazo fijo necesita la fecha en que termina', error: true);
      return;
    }
    setState(() => _enviando = true);
    try {
      final r = await widget.api.post('/rrhh/trabajadores/${widget.trabajador['id']}/contratos', {
        'tipo': _tipo, 'fechaInicio': _inicio, 'fechaFin': _tipo == 'PLAZO_FIJO' || _tipo == 'LOCACION' ? _fin : null,
        'remuneracion': double.tryParse(_rem.text.replaceAll(',', '.')) ?? 0, 'cargo': _cargo.text.trim(),
        'funciones': _funciones.text.trim(), 'jornada': _tipo == 'LOCACION' ? null : _jornada.text.trim(), 'lugar': _lugar.text.trim(),
        'actualizarSueldo': _actualizar, 'usuarioId': widget.api.usuarioId,
      });
      if (mounted) Navigator.pop(context, _mapa(r));
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Generar contrato', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const Text('Llena solo lo de abajo: el contrato se arma solo con la ley peruana. El anterior se conserva como "renovado".', style: TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 10),
          Wrap(spacing: 6, children: [
            for (final v in const [['INDEFINIDO', 'Indefinido'], ['PLAZO_FIJO', 'Plazo fijo'], ['POR_DIAS', 'Por días'], ['LOCACION', 'Honorarios']])
              ChoiceChip(label: Text(v[1]), selected: _tipo == v[0], onSelected: (_) => setState(() => _tipo = v[0])),
          ]),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(Icons.event),
            label: Text('Empieza: $_inicio'),
            onPressed: () async {
              final f = await _pickFecha(context, inicial: _inicio);
              if (f != null) setState(() => _inicio = f);
            },
          ),
          if (_tipo == 'PLAZO_FIJO' || _tipo == 'LOCACION')
            OutlinedButton.icon(
              icon: const Icon(Icons.event_busy),
              label: Text('Termina: ${_fin ?? 'elegir fecha'}'),
              onPressed: () async {
                final f = await _pickFecha(context, inicial: _fin ?? _inicio);
                if (f != null) setState(() => _fin = f);
              },
            ),
          const SizedBox(height: 10),
          TextField(controller: _rem, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(prefixText: 'S/ ', labelText: _tipo == 'POR_DIAS' ? 'Pago por día' : 'Remuneración mensual', border: const OutlineInputBorder(), isDense: true)),
          const SizedBox(height: 10),
          TextField(controller: _cargo, decoration: const InputDecoration(labelText: 'Cargo', border: OutlineInputBorder(), isDense: true)),
          const SizedBox(height: 10),
          const Text('Servicios o funciones que realizará', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          Wrap(spacing: 6, children: [
            for (final e in _sugerencias.entries)
              ActionChip(label: Text(e.key), onPressed: () => setState(() {
                    _funciones.text = e.value;
                    if (_cargo.text.trim().isEmpty) _cargo.text = e.key.replaceAll('(a)', '');
                  })),
          ]),
          const SizedBox(height: 6),
          TextField(controller: _funciones, minLines: 3, maxLines: 6, decoration: const InputDecoration(hintText: 'Toca un cargo de arriba y se llena solo; luego lo puedes cambiar', border: OutlineInputBorder(), isDense: true)),
          if (_tipo != 'LOCACION') ...[
            const SizedBox(height: 10),
            TextField(controller: _jornada, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Horario de trabajo', border: OutlineInputBorder(), isDense: true)),
          ],
          const SizedBox(height: 10),
          TextField(controller: _lugar, decoration: const InputDecoration(labelText: 'Lugar de trabajo', border: OutlineInputBorder(), isDense: true)),
          CheckboxListTile(contentPadding: EdgeInsets.zero, value: _actualizar, onChanged: (v) => setState(() => _actualizar = v ?? true), title: const Text('Actualizar también el sueldo/cargo en su ficha')),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: _enviando ? null : _guardar, child: const Text('Generar contrato')),
          const Padding(padding: EdgeInsets.only(top: 6), child: Text('Es un formato base. Revísalo con tu abogado o contador antes de usarlo con todo el personal.', style: TextStyle(fontSize: 11, color: Colors.black45))),
        ]),
      ),
    );
  }
}

// ===========================================================================
// RENUNCIA / SALIDA / LIQUIDACIÓN
// ===========================================================================
class _CesePage extends StatefulWidget {
  const _CesePage({required this.api, required this.t});
  final _Api api;
  final Map<String, dynamic> t;
  @override
  State<_CesePage> createState() => _CesePageState();
}

class _CesePageState extends State<_CesePage> {
  String _motivo = 'RENUNCIA';
  String _fecha = _hoy();
  final _nota = TextEditingController();
  String? _carta;
  String? _firma;
  Map<String, dynamic>? _liq;
  bool _calc = false;
  bool _ok = false;
  bool _enviando = false;

  static const _motivos = {
    'RENUNCIA': 'Renunció',
    'TERMINO_CONTRATO': 'Terminó su contrato',
    'MUTUO_DISENSO': 'Acuerdo mutuo',
    'DESPIDO': 'Despido',
    'ABANDONO': 'Abandonó el trabajo',
    'OTRO': 'Otro motivo',
  };

  @override
  void dispose() {
    _nota.dispose();
    super.dispose();
  }

  Future<void> _calcular() async {
    setState(() => _calc = true);
    try {
      _liq = _mapa(await widget.api.get('/rrhh/ceses/liquidacion', {'trabajadorId': widget.t['id'], 'fecha': _fecha, 'motivo': _motivo}));
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _calc = false);
  }

  Future<void> _registrar() async {
    setState(() => _enviando = true);
    try {
      final r = _mapa(await widget.api.post('/rrhh/ceses', {
        'trabajadorId': widget.t['id'], 'motivo': _motivo, 'fecha': _fecha, 'nota': _nota.text.trim(), 'usuarioId': widget.api.usuarioId,
      }, archivo: _carta, firma: _firma));
      if (!mounted) return;
      final boletaId = r['boletaId'] as int?;
      Navigator.pop(context, true);
      if (boletaId != null) {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _BoletaPage(api: widget.api, id: boletaId)));
      }
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final liq = _liq;
    return Scaffold(
      appBar: AppBar(title: const Text('Renuncia / salida')),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Text(_nombreDe(t), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text('Paso 1: ¿por qué se va?', style: TextStyle(fontWeight: FontWeight.bold)),
        Wrap(spacing: 6, children: [for (final e in _motivos.entries) ChoiceChip(label: Text(e.value), selected: _motivo == e.key, onSelected: (_) => setState(() { _motivo = e.key; _liq = null; _ok = false; }))]),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.event),
          label: Text('Último día de trabajo: $_fecha'),
          onPressed: () async {
            final f = await _pickFecha(context, inicial: _fecha);
            if (f != null) setState(() { _fecha = f; _liq = null; _ok = false; });
          },
        ),
        const SizedBox(height: 14),
        const Text('Paso 2: la carta', style: TextStyle(fontWeight: FontWeight.bold)),
        if (_motivo == 'RENUNCIA')
          OutlinedButton.icon(
            icon: const Icon(Icons.print),
            label: const Text('Imprimir carta de renuncia para que la firme'),
            onPressed: () async => mostrarPdf(await pdfCartaRenuncia(t, _hoy(), ultimoDia: _fecha), 'Carta de renuncia ${_nombreDe(t)}'),
          ),
        OutlinedButton.icon(
          icon: Icon(_carta == null ? Icons.add_a_photo : Icons.check_circle, color: _carta == null ? null : Colors.green),
          label: Text(_carta == null ? 'Guardar foto de la carta firmada (recomendado)' : 'Carta lista · tocar para cambiar'),
          onPressed: () async {
            final f = await _archivo(context);
            if (f != null) setState(() => _carta = f);
          },
        ),
        _botonFirma(_firma, () async {
          final f = await _pedirFirma(context, titulo: 'Firma de conformidad', detalle: '${_nombreDe(t)} firma la conformidad de su salida.');
          if (f != null) setState(() => _firma = f);
        }, obligatoria: false),
        const SizedBox(height: 10),
        TextField(controller: _nota, maxLines: 2, decoration: const InputDecoration(labelText: 'Nota (opcional)', border: OutlineInputBorder())),
        const SizedBox(height: 14),
        const Text('Paso 3: lo que se le debe pagar', style: TextStyle(fontWeight: FontWeight.bold)),
        FilledButton.tonalIcon(onPressed: _calc ? null : _calcular, icon: const Icon(Icons.calculate), label: Text(_calc ? 'Calculando…' : 'Calcular liquidación estimada')),
        if (liq != null) ...[
          const SizedBox(height: 8),
          Card(
            color: Colors.blue.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final i in _lista(liq['items'])) _lineaMonto(i['concepto'].toString(), i['monto'] as num?),
                if (_lista(liq['items']).isEmpty) const Text('No hay montos pendientes por pagar.'),
                const Divider(),
                _lineaMonto('Total a favor del trabajador', liq['bruto'] as num?, fuerte: true),
                if (((liq['descuento'] as num?) ?? 0) > 0) _lineaMonto('Menos adelantos que debe', -((liq['descuento'] as num?) ?? 0), rojo: true),
                _lineaMonto('NETO A PAGAR', liq['neto'] as num?, fuerte: true),
                for (final a in (liq['advertencias'] as List? ?? const [])) Padding(padding: const EdgeInsets.only(top: 6), child: Text('• $a', style: const TextStyle(fontSize: 12, color: Colors.deepOrange))),
                if (_mapa(liq['referencial'])['indemnizacionDespidoArbitrario'] != null)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text('Referencia (solo si el despido es arbitrario): indemnización aprox. ${_money(_mapa(liq['referencial'])['indemnizacionDespidoArbitrario'] as num?)}', style: const TextStyle(fontSize: 12))),
              ]),
            ),
          ),
          const Text('Es un cálculo estimado. Lo confirmas con tu contador si hay dudas.', style: TextStyle(fontSize: 11, color: Colors.black54)),
          CheckboxListTile(contentPadding: EdgeInsets.zero, value: _ok, onChanged: (v) => setState(() => _ok = v ?? false), title: const Text('Revisé todo y confirmo la salida')),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700, minimumSize: const Size.fromHeight(50)),
            onPressed: (_ok && !_enviando) ? _registrar : null,
            icon: const Icon(Icons.exit_to_app),
            label: Text(_enviando ? 'Guardando…' : 'Registrar salida del trabajador'),
          ),
        ],
        const SizedBox(height: 40),
      ]),
    );
  }
}

Widget _lineaMonto(String a, num? m, {bool fuerte = false, bool rojo = false, String? texto}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(a, style: TextStyle(fontWeight: fuerte ? FontWeight.bold : null, fontSize: 13))),
        Text(texto ?? _money(m), style: TextStyle(fontWeight: fuerte ? FontWeight.bold : null, color: rojo ? Colors.red : null)),
      ]),
    );

const _nomDias = ['Domingo', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado'];

// ===========================================================================
// BOLETA (ver, pagar, anular, imprimir)
// ===========================================================================
class _DetalleBoleta extends StatelessWidget {
  const _DetalleBoleta({required this.b});
  final Map<String, dynamic> b;
  @override
  Widget build(BuildContext context) {
    final det = _mapa(b['detalle']);
    final ingresos = _lista(det['ingresos'] ?? det['items']);
    final desc = det['descuentosLista'] != null
        ? _lista(det['descuentosLista'])
        : (((det['descuento'] as num?) ?? 0) > 0 ? [<String, dynamic>{'concepto': 'Adelantos descontados', 'monto': det['descuento']}] : <Map<String, dynamic>>[]);
    final aportes = _lista(det['aportes']);
    final adv = (det['advertencias'] as List? ?? const []);
    final rep = _mapa(det['reparto']);
    num rn(String k) => (rep[k] as num?) ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (rep.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.indigo.shade50, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.indigo.shade200)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text('TOTAL DE LA PLANILLA', style: TextStyle(fontWeight: FontWeight.bold)),
              Text(_money(det['costoTotal'] as num?), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            ]),
            const Text('Del total salen estos pagos, cada uno aparte:', style: TextStyle(fontSize: 11, color: Colors.black54)),
            const SizedBox(height: 4),
            if (rn('afp') > 0) _lineaMonto('AFP ${_mapa(det['trabajador'])['afp'] ?? ''}', rep['afp'] as num?),
            if (rn('onp') > 0) _lineaMonto('ONP', rep['onp'] as num?),
            if (rn('essalud') > 0) _lineaMonto('EsSalud', rep['essalud'] as num?),
            if (rn('otrosDescuentos') > 0) _lineaMonto('Adelantos / otros descuentos', rep['otrosDescuentos'] as num?),
            _lineaMonto('Para la trabajadora', rep['trabajadora'] as num?, fuerte: true),
          ]),
        ),
      const Text('INGRESOS', style: TextStyle(fontWeight: FontWeight.bold)),
      for (final i in ingresos) _lineaMonto(i['concepto'].toString(), i['monto'] as num?),
      _lineaMonto('Total ingresos', b['bruto'] as num?, fuerte: true),
      const SizedBox(height: 10),
      const Text('DESCUENTOS', style: TextStyle(fontWeight: FontWeight.bold)),
      if (desc.isEmpty) const Text('Sin descuentos', style: TextStyle(fontSize: 13)),
      for (final d in desc) _lineaMonto(d['concepto'].toString(), d['monto'] as num?, rojo: true),
      _lineaMonto('Total descuentos', b['descuentos'] as num?, fuerte: true),
      const Divider(height: 22),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Text('NETO A PAGAR', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        Text(_money(b['neto'] as num?), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.green)),
      ]),
      if (aportes.isNotEmpty) ...[
        const SizedBox(height: 10),
        const Text('Aportes que paga la empresa (no se le descuentan)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
        for (final a in aportes) _lineaMonto(a['concepto'].toString(), a['monto'] as num?),
      ],
      for (final a in adv) Padding(padding: const EdgeInsets.only(top: 6), child: Text('• $a', style: const TextStyle(fontSize: 12, color: Colors.deepOrange))),
    ]);
  }
}

class _BoletaPage extends StatefulWidget {
  const _BoletaPage({required this.api, required this.id});
  final _Api api;
  final int id;
  @override
  State<_BoletaPage> createState() => _BoletaPageState();
}

class _BoletaPageState extends State<_BoletaPage> {
  Map<String, dynamic> _b = {};
  Map<String, dynamic> _obl = {};
  bool _cargando = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    try {
      _b = _mapa(await widget.api.get('/rrhh/boletas/${widget.id}'));
      try {
        _obl = _mapa(await widget.api.get('/rrhh/obligaciones', {'periodo': _b['periodo']}));
      } catch (_) {
        _obl = {};
      }
      _error = null;
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  Widget _pagosEntidades() {
    final e = _mapa(_b['entregar']);
    final items = _lista(_obl['items']);
    Map<String, dynamic>? item(bool Function(String) f) {
      for (final i in items) {
        if (f(i['entidad'].toString())) return i;
      }
      return null;
    }
    final afp = item((n) => n.startsWith('AFP')), onp = item((n) => n == 'ONP'), ess = item((n) => n == 'ESSALUD');
    final partes = <Map<String, dynamic>>[
      if (afp != null) {'it': afp, 'titulo': 'Pagar ${afp['entidad']}', 'mio': (e['afp'] as num?) ?? 0},
      if (onp != null) {'it': onp, 'titulo': 'Pagar ONP', 'mio': (e['onp'] as num?) ?? 0},
      if (ess != null) {'it': ess, 'titulo': 'Pagar EsSalud', 'mio': (e['essalud'] as num?) ?? 0},
    ];
    if (partes.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.indigo.shade50, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.indigo.shade200)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('🏦 PAGOS A LAS ENTIDADES', style: TextStyle(fontWeight: FontWeight.bold)),
        const Text('Son pagos aparte, cada uno con su código que te da el contador. Al tocar "Pagar" sale el dinero de la caja en ese momento. Sube el voucher: tienes 10 días.', style: TextStyle(fontSize: 11, color: Colors.black54)),
        for (final p in partes) ...[
          const Divider(),
          Builder(builder: (_) {
            final it = _mapa(p['it']);
            final pend = (it['pendiente'] as num?) ?? 0;
            final pagado = pend <= 0;
            final sinVoucher = _lista(it['pagos']).where((x) => x['sinComprobante'] == true).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${it['entidad']}', style: const TextStyle(fontWeight: FontWeight.bold))),
                Text(_money(it['monto'] as num?), style: const TextStyle(fontWeight: FontWeight.bold)),
              ]),
              Text('Total del mes de todo el personal. De esta trabajadora: ${_money(p['mio'] as num?)}', style: const TextStyle(fontSize: 11, color: Colors.black54)),
              if (pagado)
                const Text('Pagado ✓', style: TextStyle(color: Colors.green, fontWeight: FontWeight.w600))
              else
                Text('Pendiente ${_money(pend)} · plazo hasta el ${_fechaCorta(it['plazo'])}', style: TextStyle(fontSize: 12, color: Colors.orange.shade800)),
              for (final pg in _lista(it['pagos']))
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                        'Pago registrado el ${_cuandoRegistro(pg['createdAt'])} · ${_money(pg['monto'] as num?)} · ${pg['desdeCaja'] == true ? 'salió de caja' : 'por banco'} · ${pg['sinComprobante'] == true ? 'sin voucher' : 'con voucher'}\n¿No lo hiciste tú o fue un error? Anúlalo y vuelve a pagar.',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        if (await _anularPagoEntidad(context, widget.api, pg, '${it['entidad']}')) _cargar();
                      },
                      child: const Text('Anular', style: TextStyle(color: Colors.red, fontSize: 12)),
                    ),
                  ]),
                ),
              for (final sv in sinVoucher)
                Text('⚠ Falta el voucher de un pago de ${_money(sv['monto'] as num?)}. Súbelo en la pestaña Planilla.', style: const TextStyle(fontSize: 11, color: Colors.red)),
              if (!pagado)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: FilledButton.tonalIcon(
                    onPressed: () async {
                      final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (_) => _PagarObligacionSheet(api: widget.api, periodo: _b['periodo'].toString(), item: it));
                      if (ok == true) _cargar();
                    },
                    icon: const Icon(Icons.account_balance, size: 18),
                    label: Text('${p['titulo']} · ${_money(pend)}'),
                  ),
                ),
            ]);
          }),
        ],
      ]),
    );
  }

  Future<void> _pagar() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PagarBoletaSheet(api: widget.api, boleta: _b),
    );
    if (ok == true) _cargar();
  }

  Future<void> _anular() async {
    if (!await _confirmar(context, 'Anular boleta', 'Los adelantos vuelven a quedar pendientes. ¿Anular esta boleta?', si: 'Sí, anular', color: Colors.red)) return;
    try {
      await widget.api.post('/rrhh/boletas/${widget.id}/anular', {});
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pagada = _b['pagoId'] != null;
    final anulada = _b['estado'] == 'ANULADA';
    final titulo = {'SUELDO': 'Boleta de pago', 'GRATIFICACION': 'Gratificación', 'CTS': 'CTS', 'LIQUIDACION': 'Liquidación'}[_b['tipo']] ?? 'Boleta';
    return Scaffold(
      appBar: AppBar(title: Text('$titulo ${_b['periodo'] ?? ''}')),
      body: _cargando
          ? _esperaW()
          : _error != null
              ? _errorBox(_error!, _cargar)
              : ListView(padding: const EdgeInsets.all(14), children: [
                  Text(_b['trabajadorNombre']?.toString() ?? '', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  Container(
                    margin: const EdgeInsets.symmetric(vertical: 8),
                    padding: const EdgeInsets.all(8),
                    color: anulada ? Colors.red.shade50 : pagada ? Colors.green.shade50 : Colors.amber.shade50,
                    child: Text(anulada ? 'ANULADA' : pagada ? 'PAGADA' : 'Pendiente de pago', style: TextStyle(fontWeight: FontWeight.bold, color: anulada ? Colors.red : pagada ? Colors.green.shade800 : Colors.orange.shade900)),
                  ),
                  if (!anulada) _pagosEntidades(),
                  _DetalleBoleta(b: _b),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () async => mostrarPdf(await pdfBoleta(_b, nombre: _b['trabajadorNombre']?.toString()), 'Boleta ${_b['trabajadorNombre']} ${_b['periodo']}'),
                    icon: const Icon(Icons.print),
                    label: const Text('Imprimir / compartir PDF'),
                  ),
                  if (!anulada && !pagada) ...[
                    const SizedBox(height: 8),
                    if (_b['puedePagar'] == false)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.orange.shade300)),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Icon(Icons.lock_clock, color: Colors.orange),
                          const SizedBox(width: 8),
                          Expanded(child: Text('${_b['motivoNoPago']}', style: const TextStyle(fontSize: 13))),
                        ]),
                      )
                    else
                      FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: _pagar, icon: const Icon(Icons.payments), label: Text('Pagar ${_money(_b['neto'] as num?)}')),
                    TextButton(onPressed: _anular, child: const Text('Anular esta boleta', style: TextStyle(color: Colors.red))),
                  ],
                ]),
    );
  }
}

class _PagarBoletaSheet extends StatefulWidget {
  const _PagarBoletaSheet({required this.api, required this.boleta});
  final _Api api;
  final Map<String, dynamic> boleta;
  @override
  State<_PagarBoletaSheet> createState() => _PagarBoletaSheetState();
}

class _PagarBoletaSheetState extends State<_PagarBoletaSheet> {
  late bool _caja = widget.boleta['tipo'] != 'CTS';
  String? _foto_;
  String? _firma;
  bool _enviando = false;

  Future<void> _enviar() async {
    final neto = (widget.boleta['neto'] as num?) ?? 0;
    if (neto > 0 && _foto_ == null) {
      _aviso(context, 'Toma la foto del recibo o del voucher de depósito', error: true);
      return;
    }
    if (neto > 0 && _firma == null) {
      _aviso(context, 'El trabajador debe firmar el recibo', error: true);
      return;
    }
    setState(() => _enviando = true);
    try {
      await widget.api.post('/rrhh/boletas/${widget.boleta['id']}/pagar', {
        'desdeCaja': _caja, 'usuarioId': widget.api.usuarioId, 'usuarioNombre': widget.api.usuarioNombre,
        'sucursalId': widget.api.sucursalId > 0 ? widget.api.sucursalId : null,
      }, archivo: _foto_, firma: _firma);
      if (mounted) {
        Navigator.pop(context, true);
        _aviso(context, 'Pago registrado');
      }
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Pagar ${_money(widget.boleta['neto'] as num?)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('El dinero sale de la caja de hoy'),
            subtitle: Text(_caja ? 'Se registra la salida en caja.' : 'No toca la caja (depósito o transferencia).'),
            value: _caja,
            onChanged: (v) => setState(() => _caja = v),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              final f = await _foto(context);
              if (f != null) setState(() => _foto_ = f);
            },
            icon: Icon(_foto_ == null ? Icons.photo_camera : Icons.check_circle, color: _foto_ == null ? null : Colors.green),
            label: Text(_foto_ == null ? 'Foto del recibo firmado / voucher (obligatorio)' : 'Foto lista · tocar para cambiar'),
          ),
          _botonFirma(_firma, () async {
            final f = await _pedirFirma(context, titulo: 'Firma de recepción', detalle: 'Recibí ${_money(widget.boleta['neto'] as num?)} por ${widget.boleta['tipo']} ${widget.boleta['periodo']}.');
            if (f != null) setState(() => _firma = f);
          }),
          const SizedBox(height: 12),
          FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: _enviando ? null : _enviar, icon: const Icon(Icons.check), label: Text(_enviando ? 'Guardando…' : 'Confirmar pago')),
        ]),
      ),
    );
  }
}

// ===========================================================================
// Elegir trabajador (buscador en hoja)
// ===========================================================================
Future<Map<String, dynamic>?> _elegirTrabajador(BuildContext c, _Api api, {String? vinculo}) async {
  List<Map<String, dynamic>> todos;
  try {
    todos = _lista(await api.get('/rrhh/trabajadores', {if (vinculo != null) 'vinculo': vinculo}));
  } catch (e) {
    _aviso(c, e.toString(), error: true);
    return null;
  }
  if (todos.isEmpty) {
    _aviso(c, 'Primero agrega al personal en la pestaña "Personal"', error: true);
    return null;
  }
  // ignore: use_build_context_synchronously
  return showModalBottomSheet<Map<String, dynamic>>(
    context: c,
    isScrollControlled: true,
    builder: (_) => _ElegirSheet(todos: todos),
  );
}

class _ElegirSheet extends StatefulWidget {
  const _ElegirSheet({required this.todos});
  final List<Map<String, dynamic>> todos;
  @override
  State<_ElegirSheet> createState() => _ElegirSheetState();
}

class _ElegirSheetState extends State<_ElegirSheet> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final lista = widget.todos.where((t) => '${_nombreDe(t)} ${t['dni']}'.toLowerCase().contains(_q.toLowerCase())).toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.75,
      child: Column(children: [
        const Padding(padding: EdgeInsets.all(14), child: Text('¿A quién?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(onChanged: (v) => setState(() => _q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar', isDense: true, border: OutlineInputBorder())),
        ),
        Expanded(
          child: ListView(children: [
            for (final t in lista)
              ListTile(
                leading: _avatar(t, r: 20),
                title: Text(_nombreDe(t)),
                subtitle: Text('${t['cargo'] ?? ''} · ${_vinculoTxt[t['vinculo']] ?? ''}'),
                onTap: () => Navigator.pop(context, t),
              ),
          ]),
        ),
      ]),
    );
  }
}

// ===========================================================================
// PESTAÑA "PAGOS"
// ===========================================================================
class _PagosTab extends StatefulWidget {
  const _PagosTab({required this.api});
  final _Api api;
  @override
  State<_PagosTab> createState() => _PagosTabState();
}

class _PagosTabState extends State<_PagosTab> with AutomaticKeepAliveClientMixin {
  String _mes = _mesActual();
  List<Map<String, dynamic>> _pagos = [];
  Map<String, dynamic> _hist = {};
  int? _filtroT;
  bool _cargando = true;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      _hist = _mapa(await widget.api.get('/rrhh/historial', {'periodo': _mes}));
      _pagos = _lista(_hist['pagos']);
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _nuevo(String tipo) async {
    final t = await _elegirTrabajador(context, widget.api, vinculo: tipo == 'JORNAL' ? 'POR_DIAS' : null);
    if (t == null || !mounted) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => tipo == 'JORNAL' ? _JornalSheet(api: widget.api, trabajador: t) : _PagoSheet(api: widget.api, trabajador: t, tipoInicial: tipo),
    );
    if (ok == true) _cargar();
  }

  Future<void> _anular(Map<String, dynamic> p) async {
    final motivo = await _pedirTexto(context, 'Motivo para anular este pago', hint: 'Ej: me equivoqué de monto');
    if (motivo == null || motivo.isEmpty) return;
    try {
      final r = _mapa(await widget.api.post('/rrhh/pagos/${p['id']}/anular', {'motivo': motivo}));
      if (mounted) _aviso(context, r['aviso']?.toString() ?? 'Pago anulado');
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final total = (_hist['total'] as num?) ?? 0;
    final porTipo = _mapa(_hist['porTipo']);
    final porT = _lista(_hist['porTrabajador']);
    final lista = _filtroT == null ? _pagos : _pagos.where((p) => p['trabajadorId'] == _filtroT).toList();
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(onPressed: () => _nuevo('ADELANTO'), icon: const Icon(Icons.price_change), label: const Text('Dar adelanto')),
            FilledButton.tonalIcon(onPressed: () => _nuevo('JORNAL'), icon: const Icon(Icons.today), label: const Text('Pagar días (por días)')),
            OutlinedButton.icon(onPressed: () => _nuevo('SUELDO'), icon: const Icon(Icons.payments), label: const Text('Otro pago / bono')),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Row(children: [
            IconButton(icon: const Icon(Icons.chevron_left), onPressed: () { _mes = _mesMas(_mes, -1); _cargar(); }),
            Expanded(child: Text(_mesTexto(_mes), textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            IconButton(icon: const Icon(Icons.chevron_right), onPressed: _mes == _mesActual() ? null : () { _mes = _mesMas(_mes, 1); _cargar(); }),
          ]),
        ),
        if (!_cargando && _error == null)
          _seccion('Lo que salió en ${_mesTexto(_mes)}', icono: Icons.insights, children: [
            Text(_money(total), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
            Text('De caja: ${_money(_hist['deCaja'] as num?)}   ·   Fuera de caja: ${_money(total - ((_hist['deCaja'] as num?) ?? 0))}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 0, children: [
              for (final e in porTipo.entries) Chip(visualDensity: VisualDensity.compact, label: Text('${{'ADELANTO': 'Adelantos', 'PRESTAMO': 'Préstamos', 'QUINCENA': 'Quincenas', 'SUELDO': 'Sueldos', 'JORNAL': 'Jornales', 'REFRIGERIO': 'Bono de refrigerio', 'GRATIFICACION': 'Gratificación', 'CTS': 'CTS', 'VACACIONES': 'Vacaciones', 'LIQUIDACION': 'Liquidaciones'}[e.key] ?? e.key}: ${_money(e.value as num?)}', style: const TextStyle(fontSize: 12))),
            ]),
            if (porT.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Por trabajador (toca para filtrar)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              for (final f in porT)
                InkWell(
                  onTap: () => setState(() => _filtroT = _filtroT == f['id'] ? null : f['id'] as int),
                  child: Container(
                    color: _filtroT == f['id'] ? Colors.blue.shade50 : null,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Expanded(child: Text('${f['nombre']}', style: const TextStyle(fontSize: 13))),
                      Text('${_money(f['total'] as num?)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    ]),
                  ),
                ),
            ],
          ]),
        if (_cargando) _esperaW() else if (_error != null) _errorBox(_error!, _cargar) else if (lista.isEmpty)
          const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('No hay pagos en este mes')))
        else
          for (final p in lista)
            Card(
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: ListTile(
                title: Text('${p['trabajador']}', style: TextStyle(fontWeight: FontWeight.bold, decoration: p['estado'] == 'ANULADO' ? TextDecoration.lineThrough : null)),
                subtitle: Text('${p['tipo']} · ${_fechaCorta(p['fecha'])} · ${p['usuarioNombre'] ?? ''}${p['concepto'] != null ? '\n${p['concepto']}' : ''}${p['descontado'] == true ? '\n(ya descontado en boleta)' : ''}${p['estado'] == 'ANULADO' ? '\nANULADO: ${p['motivoAnulacion']}' : ''}'),
                isThreeLine: true,
                leading: p['fotoUrl'] != null ? InkWell(onTap: () => _verArchivo(context, p['fotoUrl'].toString(), titulo: 'Recibo'), child: const Icon(Icons.photo, color: Colors.blue)) : const Icon(Icons.receipt, color: Colors.grey),
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(_money(p['monto'] as num?), style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (p['estado'] != 'ANULADO' && p['tipo'] != 'BONO' && p['tipo'] != 'DESCUENTO') InkWell(onTap: () => _reciboPago(context, widget.api, p), child: const Text('Recibo', style: TextStyle(fontSize: 12, color: Colors.blue))),
                  if (p['estado'] != 'ANULADO' && p['descontado'] != true) InkWell(onTap: () => _anular(p), child: const Text('Anular', style: TextStyle(fontSize: 12, color: Colors.red))),
                ]),
              ),
            ),
      ]),
    );
  }
}

// ===========================================================================
// PESTAÑA "PLANILLA": boletas del mes, gratificación y CTS
// ===========================================================================
class _PlanillaTab extends StatefulWidget {
  const _PlanillaTab({required this.api});
  final _Api api;
  @override
  State<_PlanillaTab> createState() => _PlanillaTabState();
}

class _PlanillaTabState extends State<_PlanillaTab> with AutomaticKeepAliveClientMixin {
  String _mes = _mesActual();
  List<Map<String, dynamic>> _trab = [];
  Map<int, Map<String, dynamic>> _bol = {};
  Map<String, dynamic> _obl = {};
  bool _cargando = true;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await Future.wait([
        widget.api.get('/rrhh/trabajadores'),
        widget.api.get('/rrhh/boletas', {'periodo': _mes}),
        widget.api.get('/rrhh/obligaciones', {'periodo': _mes}),
      ]);
      _obl = _mapa(r[2]);
      _trab = _lista(r[0]).where((t) => t['vinculo'] != 'POR_DIAS').toList();
      _bol = {};
      for (final b in _lista(r[1])) {
        if (b['tipo'] == 'SUELDO' && b['estado'] == 'GENERADA') _bol[b['trabajadorId'] as int] = b;
      }
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _calcular(Map<String, dynamic> t) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _CalculoBoletaPage(api: widget.api, t: t, periodo: _mes)));
    _cargar();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final totalNeto = _bol.values.fold<num>(0, (a, b) => a + ((b['neto'] as num?) ?? 0));
    final ahora = DateTime.now();
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        _seccion('Gratificación y CTS', icono: Icons.card_giftcard, children: [
          const Text('Se calculan para todo el personal de golpe. Gratificación: julio y diciembre. CTS: mayo y noviembre.', style: TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _BeneficiosPage(api: widget.api, tipo: 'GRATIFICACION', periodoInicial: ahora.month <= 7 ? '${ahora.year}-07' : '${ahora.year}-12'))),
              icon: const Icon(Icons.card_giftcard),
              label: const Text('Gratificación'),
            ),
            FilledButton.tonalIcon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _BeneficiosPage(api: widget.api, tipo: 'CTS', periodoInicial: ahora.month <= 5 ? '${ahora.year}-05' : ahora.month <= 11 ? '${ahora.year}-11' : '${ahora.year + 1}-05'))),
              icon: const Icon(Icons.savings),
              label: const Text('CTS'),
            ),
          ]),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Row(children: [
            IconButton(icon: const Icon(Icons.chevron_left), onPressed: () { _mes = _mesMas(_mes, -1); _cargar(); }),
            Expanded(child: Text('Boletas de ${_mesTexto(_mes)}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            IconButton(icon: const Icon(Icons.chevron_right), onPressed: _mes == _mesActual() ? null : () { _mes = _mesMas(_mes, 1); _cargar(); }),
          ]),
        ),
        Center(child: Text('Total a pagar en boletas: ${_money(totalNeto)}', style: const TextStyle(color: Colors.black54))),
        if (!_cargando && _error == null && _lista(_obl['items']).isNotEmpty)
          _seccion('A pagar a AFP / ONP / EsSalud — ${_mesTexto(_mes)}', icono: Icons.account_balance, children: [
            for (final o in _lista(_obl['items']))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${o['entidad']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(((o['pendiente'] as num?) ?? 0) <= 0 ? 'Pagado ✓ ${_money(o['pagado'] as num?)}' : 'Total ${_money(o['monto'] as num?)}${((o['pagado'] as num?) ?? 0) > 0 ? ' · pagado ${_money(o['pagado'] as num?)}' : ''} · plazo hasta el ${_fechaCorta(o['plazo'])}'),
                trailing: ((o['pendiente'] as num?) ?? 0) <= 0
                    ? const Icon(Icons.check_circle, color: Colors.green)
                    : FilledButton.tonal(
                        onPressed: () async {
                          final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (_) => _PagarObligacionSheet(api: widget.api, periodo: _mes, item: o));
                          if (ok == true) _cargar();
                        },
                        child: Text('Pagar ${_money(o['pendiente'] as num?)}'),
                      ),
              ),
            for (final o in _lista(_obl['items']))
              for (final pg in _lista(o['pagos']))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(pg['sinComprobante'] == true ? Icons.warning_amber : Icons.check_circle, size: 18, color: pg['sinComprobante'] == true ? Colors.orange : Colors.green),
                  title: Text('${o['entidad']} · ${_money(pg['monto'] as num?)} · registrado ${_cuandoRegistro(pg['createdAt'])}${pg['codigoPago'] != null && '${pg['codigoPago']}'.isNotEmpty ? ' · cód. ${pg['codigoPago']}' : ''}', style: const TextStyle(fontSize: 12)),
                  subtitle: Builder(builder: (_) {
                    final cj = pg['caja'] is Map ? Map<String, dynamic>.from(pg['caja'] as Map) : null;
                    final voucher = pg['sinComprobante'] == true ? 'Sin voucher' : 'Con voucher';
                    String linea;
                    Color col = Colors.black54;
                    if (pg['desdeCaja'] != true) {
                      linea = 'Pago por banco: no salió de caja';
                    } else if (cj == null || cj['ok'] == true) {
                      linea = cj == null ? 'Salió de caja' : 'Salió de caja ${cj['sucursal'] ?? ''} · ${cj['fecha'] ?? ''}';
                    } else {
                      linea = 'NO aparece la salida en caja (${cj['motivo'] ?? ''})';
                      col = Colors.red;
                    }
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(voucher, style: const TextStyle(fontSize: 11)),
                      Text(linea, style: TextStyle(fontSize: 11, color: col, fontWeight: col == Colors.red ? FontWeight.bold : FontWeight.normal)),
                      if (pg['desdeCaja'] == true && cj != null && cj['ok'] == false)
                        TextButton(
                          style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 28), alignment: Alignment.centerLeft),
                          onPressed: () async {
                            final seguro = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Reponer en caja'),
                                content: Text('Se sacará ${_money(pg['monto'] as num?)} en efectivo de la caja abierta de hoy de esta sucursal, por el pago de ${o['entidad']}. Hazlo solo si pagaste en efectivo.'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                                  TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sacar de caja')),
                                ],
                              ),
                            );
                            if (seguro != true) return;
                            try {
                              final r = _mapa(await widget.api.post('/rrhh/obligaciones/${pg['id']}/reponer-caja', {
                                'usuarioId': widget.api.usuarioId,
                                'sucursalId': widget.api.sucursalId > 0 ? widget.api.sucursalId : null,
                              }));
                              if (mounted) _aviso(context, r['aviso']?.toString() ?? 'Egreso repuesto');
                              _cargar();
                            } catch (e) {
                              if (mounted) _aviso(context, e.toString(), error: true);
                            }
                          },
                          child: const Text('Reponer en caja', style: TextStyle(fontSize: 12)),
                        ),
                    ]);
                  }),
                  trailing: TextButton(
                    onPressed: () async {
                      final motivo = await _pedirTexto(context, 'Motivo para anular este pago', hint: 'Ej: me equivoqué de monto');
                      if (motivo == null || motivo.trim().length < 3) return;
                      try {
                        final r = _mapa(await widget.api.post('/rrhh/obligaciones/${pg['id']}/anular', {'motivo': motivo}));
                        if (mounted) _aviso(context, r['aviso']?.toString() ?? 'Pago anulado');
                        _cargar();
                      } catch (e) {
                        if (mounted) _aviso(context, e.toString(), error: true);
                      }
                    },
                    child: const Text('Anular', style: TextStyle(color: Colors.red, fontSize: 12)),
                  ),
                ),
            for (final o in _lista(_obl['items']))
              for (final pg in _lista(o['pagos']).where((x) => x['sinComprobante'] == true && x['desdeCaja'] == true))
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: Colors.amber.shade50, borderRadius: BorderRadius.circular(8)),
                  child: Row(children: [
                    const Icon(Icons.receipt_long, color: Colors.orange),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Falta el voucher de ${o['entidad']} (${_money(pg['monto'] as num?)})${pg['fechaLimite'] != null ? '\nPlazo hasta el ${_fechaCorta(pg['fechaLimite'])}' : ''}', style: const TextStyle(fontSize: 12))),
                    FilledButton.tonal(
                      onPressed: () async {
                        final f = await _foto(context);
                        if (f == null) return;
                        try {
                          await widget.api.post('/rrhh/obligaciones/${pg['id']}/comprobante', {}, archivo: f);
                          if (mounted) _aviso(context, 'Voucher guardado');
                          _cargar();
                        } catch (e) {
                          if (mounted) _aviso(context, e.toString(), error: true);
                        }
                      },
                      child: const Text('Subir voucher'),
                    ),
                  ]),
                ),
            Text('${_obl['nota'] ?? ''}', style: const TextStyle(fontSize: 11, color: Colors.black54)),
          ]),
        if (_cargando) _esperaW() else if (_error != null) _errorBox(_error!, _cargar) else if (_trab.isEmpty)
          const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('No hay personal en planilla.\nEl personal por días se paga desde la pestaña "Pagos".', textAlign: TextAlign.center)))
        else
          for (final t in _trab) _fila(t),
      ]),
    );
  }

  Widget _fila(Map<String, dynamic> t) {
    final b = _bol[t['id'] as int];
    final pagada = b != null && b['pagoId'] != null;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: ListTile(
        leading: _avatar(t, r: 20),
        title: Text(_nombreDe(t), style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(b == null ? 'Sueldo ${_money(t['sueldoMensual'] as num?)} · sin boleta' : pagada ? 'Pagada ✓ ${_money(b['neto'] as num?)}' : 'Boleta lista · neto ${_money(b['neto'] as num?)}'),
        trailing: b == null
            ? FilledButton(onPressed: () => _calcular(t), child: const Text('Calcular'))
            : pagada
                ? const Icon(Icons.check_circle, color: Colors.green)
                : FilledButton.tonal(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _BoletaPage(api: widget.api, id: b['id'] as int))).then((_) => _cargar()), child: const Text('Pagar')),
        onTap: b == null ? () => _calcular(t) : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _BoletaPage(api: widget.api, id: b['id'] as int))).then((_) => _cargar()),
      ),
    );
  }
}

class _AjusteMontoDialog extends StatefulWidget {
  const _AjusteMontoDialog({required this.titulo, required this.ayuda, required this.actual});
  final String titulo, ayuda;
  final double actual;
  @override
  State<_AjusteMontoDialog> createState() => _AjusteMontoDialogState();
}

class _AjusteMontoDialogState extends State<_AjusteMontoDialog> {
  late final TextEditingController _c = TextEditingController(text: widget.actual.toStringAsFixed(2));
  double get _v => double.tryParse(_c.text.replaceAll(',', '.')) ?? 0;
  void _sumar(double d) => setState(() => _c.text = (_v + d).clamp(0, 999999).toStringAsFixed(2));
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titulo),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.ayuda, style: const TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 4),
        Text('Calculado por el sistema: ${_money(widget.actual)}', style: const TextStyle(fontSize: 12)),
        const SizedBox(height: 8),
        TextField(
          controller: _c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(prefixText: 'S/ ', border: OutlineInputBorder()),
        ),
        Wrap(spacing: 6, children: [
          for (final d in const [-15.0, -10.0, -5.0, 5.0, 10.0, 15.0])
            ActionChip(label: Text('${d > 0 ? '+' : '−'}${d.abs().toStringAsFixed(0)}'), onPressed: () => _sumar(d)),
        ]),
        if ((_v - widget.actual).abs() >= 0.01)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_v > widget.actual ? '${_money(_v - widget.actual)} más de lo calculado' : '${_money(widget.actual - _v)} menos de lo calculado', style: TextStyle(color: Colors.orange.shade800, fontWeight: FontWeight.w600)),
          ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, _v), child: const Text('Aplicar')),
      ],
    );
  }
}

class _CalculoBoletaPage extends StatefulWidget {
  const _CalculoBoletaPage({required this.api, required this.t, required this.periodo});
  final _Api api;
  final Map<String, dynamic> t;
  final String periodo;
  @override
  State<_CalculoBoletaPage> createState() => _CalculoBoletaPageState();
}

class _CalculoBoletaPageState extends State<_CalculoBoletaPage> {
  Map<String, dynamic> _c = {};
  bool _cargando = true;
  bool _enviando = false;
  String? _error;
  double? _afpOv;
  double? _essOv;

  @override
  void initState() {
    super.initState();
    _calcular();
  }

  Future<void> _calcular() async {
    try {
      final v = await widget.api.get('/rrhh/boletas/calcular', {
        'trabajadorId': widget.t['id'], 'periodo': widget.periodo,
        if (_afpOv != null) 'afpTotal': _afpOv,
        if (_essOv != null) 'essalud': _essOv,
      });
      if (mounted) setState(() { _c = _mapa(v); _cargando = false; _error = null; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _cargando = false; });
    }
  }

  Future<void> _ajustar(String que) async {
    final rep = _mapa(_c['reparto']);
    final actual = ((que == 'afp' ? rep['afp'] : rep['essalud']) as num?)?.toDouble() ?? 0;
    final nuevo = await showDialog<double>(
      context: context,
      builder: (_) => _AjusteMontoDialog(
        titulo: que == 'afp' ? 'Ajustar AFP' : 'Ajustar EsSalud',
        ayuda: que == 'afp' ? 'Escribe el total que te cobra la AFP este mes (aporte + seguro), o usa +/−.' : 'Escribe el total que te cobra EsSalud este mes, o usa +/−.',
        actual: actual,
      ),
    );
    if (nuevo == null) return;
    setState(() {
      if (que == 'afp') {
        _afpOv = nuevo;
      } else {
        _essOv = nuevo;
      }
    });
    _calcular();
  }

  Future<Map<String, dynamic>> _enviarGenerar() async => _mapa(await widget.api.post('/rrhh/boletas/generar', {
        'trabajadorId': widget.t['id'], 'periodo': widget.periodo, 'usuarioId': widget.api.usuarioId,
        if (_afpOv != null) 'afpTotal': _afpOv,
        if (_essOv != null) 'essalud': _essOv,
      }));

  Future<void> _generar() async {
    setState(() => _enviando = true);
    try {
      Map<String, dynamic> b;
      try {
        b = await _enviarGenerar();
      } catch (e) {
        if (!e.toString().contains('Ya existe una boleta')) rethrow;
        // Ya había una boleta de ese mes (por ejemplo, hecha antes de registrar las horas extra): se ofrece rehacerla.
        final lista = _lista(await widget.api.get('/rrhh/boletas', {'trabajadorId': '${widget.t['id']}', 'periodo': widget.periodo}));
        final previa = lista.where((x) => x['tipo'] == 'SUELDO' && x['estado'] == 'GENERADA').toList();
        if (previa.isEmpty) rethrow;
        if (previa.first['pagoId'] != null) {
          if (mounted) _aviso(context, 'La boleta anterior ya fue pagada. Para rehacerla, primero anula su pago (en Pagos) y luego vuelve a generar.', error: true);
          if (mounted) setState(() => _enviando = false);
          return;
        }
        if (!mounted) return;
        final si = await _confirmar(context, 'Ya existe una boleta de este mes',
            'La boleta anterior (${_money(previa.first['neto'] as num?)}, sin pagar) se anulará: sus adelantos y horas extra quedan libres y se usan en la nueva boleta de ${_money(_c['neto'] as num?)}.\n\n¿Anular la anterior y generar esta?',
            si: 'Sí, rehacer', color: Colors.red);
        if (!si) {
          if (mounted) setState(() => _enviando = false);
          return;
        }
        await widget.api.post('/rrhh/boletas/${previa.first['id']}/anular', {});
        b = await _enviarGenerar();
      }
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => _BoletaPage(api: widget.api, id: b['id'] as int)));
    } catch (e) {
      if (mounted) {
        _aviso(context, e.toString(), error: true);
        setState(() => _enviando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fake = {'bruto': _c['bruto'], 'descuentos': _c['descuentos'], 'neto': _c['neto'], 'detalle': _c};
    final a = _mapa(_c['asistencia']);
    return Scaffold(
      appBar: AppBar(title: Text('Boleta ${_mesTexto(widget.periodo)}')),
      body: _cargando
          ? _esperaW()
          : _error != null
              ? Padding(padding: const EdgeInsets.all(20), child: Text(_error!, style: const TextStyle(color: Colors.red)))
              : ListView(padding: const EdgeInsets.all(14), children: [
                  Text(_nombreDe(widget.t), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  Text('Asistencia del mes: ${a['faltas'] ?? 0} falta(s), ${a['minutosTarde'] ?? 0} min de tardanza', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  const SizedBox(height: 10),
                  _DetalleBoleta(b: fake),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, children: [
                    if (((_mapa(_c['reparto'])['afp'] as num?) ?? 0) > 0)
                      OutlinedButton.icon(onPressed: () => _ajustar('afp'), icon: const Icon(Icons.tune, size: 18), label: const Text('Modificar AFP')),
                    if (((_mapa(_c['reparto'])['essalud'] as num?) ?? 0) > 0)
                      OutlinedButton.icon(onPressed: () => _ajustar('ess'), icon: const Icon(Icons.tune, size: 18), label: const Text('Modificar EsSalud')),
                  ]),
                  const SizedBox(height: 8),
                  const Text('Esto es una vista previa. Al generar, los adelantos quedan descontados.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                  const SizedBox(height: 10),
                  FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: _enviando ? null : _generar, icon: const Icon(Icons.receipt_long), label: Text(_enviando ? 'Generando…' : 'Generar boleta')),
                ]),
    );
  }
}

class _BeneficiosPage extends StatefulWidget {
  const _BeneficiosPage({required this.api, required this.tipo, required this.periodoInicial});
  final _Api api;
  final String tipo;
  final String periodoInicial;
  @override
  State<_BeneficiosPage> createState() => _BeneficiosPageState();
}

class _BeneficiosPageState extends State<_BeneficiosPage> {
  late String _periodo = widget.periodoInicial;
  Map<String, dynamic> _d = {};
  bool _cargando = true;
  String? _error;

  bool get _grat => widget.tipo == 'GRATIFICACION';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      _d = _mapa(await widget.api.get('/rrhh/beneficios/todos', {'tipo': widget.tipo, 'periodo': _periodo}));
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  /// Permite reconocer 0 a 6 meses a mano (ej.: ya trabajaba antes de entrar a planilla) y genera la boleta con ese ajuste.
  Future<void> _ajustarMeses(Map<String, dynamic> it) async {
    var meses = (it['meses'] as num?)?.toInt() ?? 0;
    final motivo = TextEditingController(text: 'Trabajaba antes de ser puesta en planilla');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Meses a pagar · ${it['trabajador']}'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('El sistema cuenta ${(it['meses'] as num?)?.toInt() ?? 0} de 6 meses desde su fecha de ingreso. Si ya trabajaba antes, elige cuántos meses se le reconocen.', style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 10),
            Wrap(spacing: 6, children: [
              for (var m = 1; m <= 6; m++) ChoiceChip(label: Text('$m'), selected: meses == m, onSelected: (_) => setD(() => meses = m)),
            ]),
            const SizedBox(height: 8),
            TextField(controller: motivo, maxLength: 100, decoration: const InputDecoration(labelText: 'Motivo (queda anotado en la boleta)')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            ElevatedButton(onPressed: meses < 1 ? null : () => Navigator.pop(ctx, true), child: Text('Generar con $meses meses')),
          ],
        ),
      ),
    );
    final txt = motivo.text.trim();
    motivo.dispose();
    if (ok != true) return;
    await _generar(it, meses: meses, motivo: txt);
  }

  Future<void> _generar(Map<String, dynamic> it, {int? meses, String? motivo}) async {
    try {
      final b = _mapa(await widget.api.post('/rrhh/beneficios/generar', {'trabajadorId': it['trabajadorId'], 'tipo': widget.tipo, 'periodo': _periodo, 'usuarioId': widget.api.usuarioId, if (meses != null) 'meses': meses, if (motivo != null) 'motivo': motivo}));
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _BoletaPage(api: widget.api, id: b['id'] as int)));
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final opciones = _grat ? ['07', '12'] : ['05', '11'];
    final anio = int.parse(_periodo.substring(0, 4));
    final items = _lista(_d['items']);
    return Scaffold(
      appBar: AppBar(title: Text(_grat ? 'Gratificación' : 'CTS')),
      body: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            _grat
                ? 'Se paga en julio (de enero a junio) y diciembre (de julio a diciembre), hasta el 15 de cada mes. Incluye la bonificación extraordinaria.'
                : 'Se deposita en mayo (de noviembre a abril) y noviembre (de mayo a octubre), hasta el 15 de cada mes, en la cuenta CTS del trabajador.',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(icon: const Icon(Icons.chevron_left), onPressed: () { _periodo = '${anio - 1}-${_periodo.substring(5)}'; _cargar(); }),
          Text('$anio', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          IconButton(icon: const Icon(Icons.chevron_right), onPressed: () { _periodo = '${anio + 1}-${_periodo.substring(5)}'; _cargar(); }),
        ]),
        Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
          for (final m in opciones)
            ChoiceChip(
              label: Text(_grat ? (m == '07' ? 'Julio' : 'Diciembre') : (m == '05' ? 'Mayo' : 'Noviembre')),
              selected: _periodo.substring(5) == m,
              onSelected: (_) { _periodo = '$anio-$m'; _cargar(); },
            ),
        ]),
        if (_cargando) _esperaW() else if (_error != null) _errorBox(_error!, _cargar) else ...[
          Padding(padding: const EdgeInsets.all(12), child: Center(child: Text('Total estimado: ${_money(_d['total'] as num?)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)))),
          if (items.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(20), child: Text('No hay personal en planilla'))),
          for (final it in items)
            Card(
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: ListTile(
                title: Text('${it['trabajador']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(it['aplica'] == true ? _lista(it['items']).map((e) => '${e['concepto']}: ${_money(e['monto'] as num?)}').join('\n') : (it['advertencias'] as List).first.toString()),
                isThreeLine: it['aplica'] == true,
                trailing: it['aplica'] != true
                    ? const Text('No aplica', style: TextStyle(color: Colors.grey))
                    : it['generada'] == true
                        ? TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _BoletaPage(api: widget.api, id: it['boletaId'] as int))).then((_) => _cargar()), child: const Text('Ver'))
                        : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Text(_money(it['neto'] as num?), style: const TextStyle(fontWeight: FontWeight.bold)),
                            InkWell(onTap: () => _generar(it), child: const Text('Generar', style: TextStyle(color: Colors.blue, fontWeight: FontWeight.bold))),
                            InkWell(onTap: () => _ajustarMeses(it), child: const Text('Cambiar meses', style: TextStyle(color: Colors.deepOrange, fontSize: 12))),
                          ]),
              ),
            ),
        ],
      ]),
    );
  }
}

// ===========================================================================
// PESTAÑA "AJUSTES": valores de ley y reglas de la empresa
// ===========================================================================
class _AjustesTab extends StatefulWidget {
  const _AjustesTab({required this.api});
  final _Api api;
  @override
  State<_AjustesTab> createState() => _AjustesTabState();
}

class _AjustesTabState extends State<_AjustesTab> with AutomaticKeepAliveClientMixin {
  Map<String, dynamic> _cfg = {};
  final Map<String, TextEditingController> _c = {};
  bool _cargando = true;
  bool _guardando = false;
  String? _error;

  static const _campos = [
    ['rmv', 'Sueldo mínimo (RMV)', 'S/'],
    ['asignacionFamiliarPct', 'Asignación familiar (% de la RMV)', '%'],
    ['onpPct', 'ONP', '%'],
    ['afpAportePct', 'AFP aporte obligatorio', '%'],
    ['afpPrimaPct', 'AFP seguro (prima)', '%'],
    ['afpTope', 'AFP tope de remuneración', 'S/'],
    ['essaludPct', 'EsSalud (lo paga la empresa)', '%'],
    ['bonifExtraordinariaPct', 'Bonificación extraordinaria gratificación', '%'],
    ['uit', 'UIT', 'S/'],
    ['toleranciaMinutos', 'Minutos de tolerancia al llegar', 'min'],
    ['jornadaHoras', 'Horas de la jornada diaria', 'h'],
    ['heRecargo1', 'Recargo de las primeras horas extra', '%'],
    ['heHorasRecargo1', 'Cuántas son esas primeras horas extra', 'h'],
    ['heRecargo2', 'Recargo de las demás horas extra', '%'],
    ['feriadoTrabajadoExtra', 'Si trabaja un feriado: días extra que cobra', 'días'],
  ];

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      _cfg = _mapa(await widget.api.get('/rrhh/config'));
      for (final f in _campos) {
        (_c[f[0]] ??= TextEditingController()).text = '${_cfg[f[0]] ?? ''}';
      }
      for (final a in _mapa(_cfg['afpComisiones']).keys) {
        (_c['afp_$a'] ??= TextEditingController()).text = '${_mapa(_cfg['afpComisiones'])[a]}';
      }
      for (final k in ['horaEntrada', 'horaSalida', 'refrigerioHora']) {
        (_c[k] ??= TextEditingController()).text = '${_cfg[k] ?? ''}';
      }
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _guardar() async {
    setState(() => _guardando = true);
    try {
      double v(String k) => double.tryParse(_c[k]!.text.replaceAll(',', '.')) ?? 0;
      final datos = <String, dynamic>{
        for (final f in _campos) f[0]: v(f[0]),
        'horaEntrada': _c['horaEntrada']!.text.trim(),
        'horaSalida': _c['horaSalida']!.text.trim(),
        'refrigerioHora': _c['refrigerioHora']!.text.trim(),
        'jornalProporcional': _cfg['jornalProporcional'] != false,
        'descontarTardanza': _cfg['descontarTardanza'],
        'essaludDelTotal': _cfg['essaludDelTotal'] != false,
        'exigirFotoAsistencia': _cfg['exigirFotoAsistencia'],
        'exigirFotoPagos': _cfg['exigirFotoPagos'],
        'regimenEmpresa': _cfg['regimenEmpresa'],
        'afpComisiones': {for (final a in _mapa(_cfg['afpComisiones']).keys) a: v('afp_$a')},
      };
      _cfg = _mapa(await widget.api.put('/rrhh/config', datos));
      if (mounted) _aviso(context, 'Ajustes guardados');
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _guardando = false);
  }

  Widget _num(String k, String label, String suf) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(controller: _c[k], keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: label, suffixText: suf, border: const OutlineInputBorder(), isDense: true)),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_cargando) return _esperaW();
    if (_error != null) return _errorBox(_error!, _cargar);
    return ListView(padding: const EdgeInsets.only(bottom: 40), children: [
      _seccion('¿Cómo se usa? (guía rápida)', icono: Icons.help_outline, children: const [
        Text('1. PERSONAL: agrega a cada trabajador (DNI, sueldo, ONP/AFP). Guarda su contrato y documentos.\n'
            '2. HOY: cada día toma la foto de entrada y de salida. Si no vino, márcalo "Faltó". Para personal por días, igual: entrada y salida con foto.\n'
            '3. PAGOS: para dar un adelanto escribe para qué es, toma la foto de la entrega y haz que el trabajador FIRME con el dedo en la pantalla; queda un recibo de entrega que se puede imprimir. Para el personal por días usa "Pagar días": suma los días y descuenta sus adelantos.\n'
            '4. PLANILLA: a fin de mes toca "Calcular" → "Generar boleta" → "Pagar". Los adelantos y las faltas se descuentan solos.\n'
            '5. SALDO: en la ficha de cada trabajador ves cuánto lleva ganado según su asistencia. Toca "Pagar" y el dinero sale de caja como gasto. El refrigerio diario se entrega desde la pestaña Hoy.\n'
            '6. Julio y diciembre: gratificación. Mayo y noviembre: CTS.\n'
            'Horas extra, descuentos y bonos: botones en la ficha del trabajador; se suman o restan solos del saldo.\n'
            'Feriados del Perú: ya están cargados; en planilla se pagan completos.\n'
            'Postulantes: pestaña "Postulantes" para guardar documentos de quien viene a presentarse.\n'
            '7. Si alguien se va: en su ficha "Renuncia / salida". Se calcula lo que se le debe.\n\n'
            'Nada se borra: todo queda guardado con fecha y quién lo hizo.', style: TextStyle(fontSize: 13)),
      ]),
      _seccion('Horario general', icono: Icons.schedule, children: [
        Row(children: [
          Expanded(child: TextField(controller: _c['horaEntrada'], decoration: const InputDecoration(labelText: 'Entrada (HH:MM)', border: OutlineInputBorder(), isDense: true))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: _c['horaSalida'], decoration: const InputDecoration(labelText: 'Salida (HH:MM)', border: OutlineInputBorder(), isDense: true))),
        ]),
        _num('toleranciaMinutos', 'Minutos de tolerancia', 'min'),
        TextField(controller: _c['refrigerioHora'], decoration: const InputDecoration(labelText: 'Hora del refrigerio (HH:MM): quien llega después no recibe', border: OutlineInputBorder(), isDense: true)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Personal por días: pagar solo las horas si no completa la jornada'), subtitle: const Text('Al marcar la salida, si trabajó menos que su jornada, se le paga la parte proporcional (ej. S/ 45 entre las horas de la jornada). Con menos de la mitad no recibe refrigerio.'), value: _cfg['jornalProporcional'] != false, onChanged: (v) => setState(() => _cfg['jornalProporcional'] = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Exigir foto al marcar asistencia'), value: _cfg['exigirFotoAsistencia'] != false, onChanged: (v) => setState(() => _cfg['exigirFotoAsistencia'] = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Exigir foto en adelantos y pagos'), value: _cfg['exigirFotoPagos'] != false, onChanged: (v) => setState(() => _cfg['exigirFotoPagos'] = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('AFP y EsSalud salen del total de la planilla'), subtitle: const Text('Encendido: a la trabajadora se le paga el total menos AFP y EsSalud (cada uno se paga aparte). Apagado: EsSalud lo paga la empresa encima del total. Confírmalo con tu contador.', style: TextStyle(fontSize: 12)), value: _cfg['essaludDelTotal'] != false, onChanged: (v) => setState(() => _cfg['essaludDelTotal'] = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Descontar las tardanzas del sueldo'), subtitle: const Text('Apagado: solo se registran'), value: _cfg['descontarTardanza'] == true, onChanged: (v) => setState(() => _cfg['descontarTardanza'] = v)),
      ]),
      _seccion('Valores de ley (Perú)', icono: Icons.gavel, children: [
        const Text('Los valores vienen cargados, pero cámbialos aquí cuando la ley cambie. Confírmalos con tu contador.', style: TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _cfg['regimenEmpresa']?.toString(),
          decoration: const InputDecoration(labelText: 'Régimen de la empresa (por defecto al agregar personal)', border: OutlineInputBorder(), isDense: true),
          items: const [
            DropdownMenuItem(value: 'MYPE_PEQUENA', child: Text('Pequeña empresa (MYPE)')),
            DropdownMenuItem(value: 'MYPE_MICRO', child: Text('Microempresa (MYPE)')),
            DropdownMenuItem(value: 'GENERAL', child: Text('Régimen general')),
          ],
          onChanged: (v) => setState(() => _cfg['regimenEmpresa'] = v),
        ),
        const SizedBox(height: 8),
        for (final f in _campos.where((f) => !['toleranciaMinutos', 'jornadaHoras', 'heRecargo1', 'heHorasRecargo1', 'heRecargo2', 'feriadoTrabajadoExtra'].contains(f[0]))) _num(f[0], f[1], f[2]),
      ]),
      _seccion('Horas extra y feriados', icono: Icons.more_time, children: [
        const Text('Hora extra = valor de su hora normal + recargo. En el Perú: 25% las 2 primeras horas y 35% las siguientes. Si a un trabajador le fijas un pago por hora, se usa ese.', style: TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 8),
        for (final k in ['jornadaHoras', 'heRecargo1', 'heHorasRecargo1', 'heRecargo2', 'feriadoTrabajadoExtra']) _num(k, _campos.firstWhere((f) => f[0] == k)[1], _campos.firstWhere((f) => f[0] == k)[2]),
        OutlinedButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _FeriadosPage(api: widget.api))), icon: const Icon(Icons.celebration), label: const Text('Ver / editar los feriados del año')),
      ]),
      _seccion('Comisión por flujo de cada AFP', icono: Icons.account_balance, children: [
        for (final a in _mapa(_cfg['afpComisiones']).keys) _num('afp_$a', a, '%'),
      ]),
      Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: _guardando ? null : _guardar, icon: const Icon(Icons.save), label: Text(_guardando ? 'Guardando…' : 'Guardar ajustes')),
      ),
    ]);
  }
}


// ===========================================================================
// HORAS EXTRA
// ===========================================================================
class _HoraExtraSheet extends StatefulWidget {
  const _HoraExtraSheet({required this.api, required this.trabajador, this.fechaInicial});
  final String? fechaInicial;
  final _Api api;
  final Map<String, dynamic> trabajador;
  @override
  State<_HoraExtraSheet> createState() => _HoraExtraSheetState();
}

class _HoraExtraSheetState extends State<_HoraExtraSheet> {
  final _horas = TextEditingController();
  final _monto = TextEditingController();
  final _nota = TextEditingController();
  final _valor = TextEditingController();
  late String _fecha = widget.fechaInicial ?? _hoy();
  String _detalle = '';
  bool _calc = false;
  bool _enviando = false;
  String _error = '';
  bool _mesCompleto = false;

  @override
  void dispose() {
    _horas.dispose();
    _monto.dispose();
    _nota.dispose();
    _valor.dispose();
    super.dispose();
  }

  Future<bool> _calcular() async {
    final h = double.tryParse(_horas.text.replaceAll(',', '.')) ?? 0;
    if (h <= 0) {
      setState(() => _error = 'Escribe cuántas horas extra hizo, o escribe el monto directo abajo.');
      return false;
    }
    setState(() { _calc = true; _error = ''; });
    try {
      final r = _mapa(await widget.api.get('/rrhh/horas-extra/calcular', {
        'trabajadorId': widget.trabajador['id'], 'horas': h,
        if (_valor.text.trim().isNotEmpty) 'valorHora': _valor.text.replaceAll(',', '.'),
        if (_mesCompleto) 'mes': '1',
      }));
      _monto.text = ((r['monto'] as num?) ?? 0).toStringAsFixed(2);
      _detalle = r['detalle']?.toString() ?? '';
      if (mounted) setState(() => _calc = false);
      return true;
    } catch (e) {
      if (mounted) setState(() { _calc = false; _error = e.toString(); });
      return false;
    }
  }

  Future<void> _guardar() async {
    final hh = double.tryParse(_horas.text.replaceAll(',', '.')) ?? 0;
    final mm = double.tryParse(_monto.text.replaceAll(',', '.')) ?? 0;
    if (mm <= 0 && !await _calcular()) return;
    if (hh <= 0 && mm <= 0) return;
    setState(() { _enviando = true; _error = ''; });
    try {
      await widget.api.post('/rrhh/horas-extra', {
        'trabajadorId': widget.trabajador['id'], 'fecha': _fecha, 'horas': hh > 0 ? _horas.text.replaceAll(',', '.') : '0',
        if (_valor.text.trim().isNotEmpty) 'valorHora': _valor.text.replaceAll(',', '.'),
        if (_mesCompleto) 'mes': true,
        'montoFinal': _monto.text.replaceAll(',', '.'), 'nota': _nota.text.trim(), 'usuarioId': widget.api.usuarioId,
      });
      if (mounted) {
        Navigator.pop(context, true);
        _aviso(context, 'Horas extra registradas: se suman a su saldo');
      }
    } catch (e) {
      if (mounted) _error = e.toString();
    }
    if (mounted) setState(() => _enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Horas extra de ${_nombreDe(widget.trabajador)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const Text('Las horas extra se suman a su saldo y a su boleta. Pon las horas y toca "Calcular", o escribe directo el monto total (ej. 200).', style: TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(Icons.event),
            label: Text('Día: $_fecha'),
            onPressed: () async {
              final f = await _pickFecha(context, inicial: _fecha, max: DateTime.now());
              if (f != null) setState(() => _fecha = f);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Son las horas de TODO el mes', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(_mesCompleto ? 'Ej. 40 horas del mes. Arriba elige un día de ese mes (ej. el último).' : 'Apagado: son las horas de un solo día.', style: const TextStyle(fontSize: 12)),
            value: _mesCompleto,
            onChanged: (v) => setState(() { _mesCompleto = v; _monto.clear(); }),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _horas,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '¿Cuántas horas extra hizo?', border: OutlineInputBorder()),
            onChanged: (_) => setState(() => _monto.clear()),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _valor,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Pago por hora (S/) — opcional', helperText: 'Vacío: se calcula con su sueldo y los recargos de ley (25% / 35%)', border: OutlineInputBorder(), isDense: true),
            onChanged: (_) => setState(() => _monto.clear()),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(onPressed: _calc ? null : _calcular, icon: const Icon(Icons.calculate), label: Text(_calc ? 'Calculando…' : 'Calcular')),
          const SizedBox(height: 8),
          if (_monto.text.isNotEmpty && _detalle.isNotEmpty) Text(_detalle, style: const TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 6),
          TextField(
            controller: _monto,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(prefixText: 'S/ ', labelText: 'Monto total a pagar (puedes escribirlo directo)', border: OutlineInputBorder()),
          ),
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: const TextStyle(color: Colors.red, fontSize: 13, fontWeight: FontWeight.w600))),
          const SizedBox(height: 8),
          TextField(controller: _nota, decoration: const InputDecoration(labelText: 'Observación (opcional)', border: OutlineInputBorder(), isDense: true)),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: (_enviando || (_monto.text.isEmpty && _horas.text.isEmpty)) ? null : _guardar,
            icon: const Icon(Icons.check),
            label: Text(_enviando ? 'Guardando…' : 'Registrar horas extra'),
          ),
        ]),
      ),
    );
  }
}

// ===========================================================================
// POSTULANTES (casting): documentos antes de contratar
// ===========================================================================
const _estadoPostTxt = {'NUEVO': 'Nuevo', 'EN_REVISION': 'En revisión', 'APROBADO': 'Aprobado', 'DESCARTADO': 'Descartado', 'CONTRATADO': 'Contratado'};
Color _colorPost(String e) {
  switch (e) {
    case 'APROBADO':
      return Colors.green.shade700;
    case 'CONTRATADO':
      return Colors.blue.shade700;
    case 'DESCARTADO':
      return Colors.red.shade400;
    case 'EN_REVISION':
      return Colors.orange.shade800;
    default:
      return Colors.blueGrey;
  }
}

class _PostulantesTab extends StatefulWidget {
  const _PostulantesTab({required this.api});
  final _Api api;
  @override
  State<_PostulantesTab> createState() => _PostulantesTabState();
}

class _PostulantesTabState extends State<_PostulantesTab> with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _lista_ = [];
  String _filtro = 'ACTIVOS';
  bool _cargando = true;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      _lista_ = _lista(await widget.api.get('/rrhh/postulantes', {if (_filtro != 'ACTIVOS') 'estado': _filtro}));
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _nuevo() async {
    final id = await showModalBottomSheet<int>(context: context, isScrollControlled: true, builder: (_) => _PostulanteSheet(api: widget.api));
    if (id != null && mounted) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PostulantePage(api: widget.api, id: id)));
      _cargar();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(children: [
      Container(
        margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(10)),
        child: const Text('Aquí van las personas que vienen a presentarse para trabajar. Guarda sus documentos (DNI, CV, antecedentes…). Si los contratas, todo pasa a su expediente.', style: TextStyle(fontSize: 12)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final f in const [['ACTIVOS', 'Pendientes'], ['APROBADO', 'Aprobados'], ['CONTRATADO', 'Contratados'], ['DESCARTADO', 'Descartados']])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(label: Text(f[1]), selected: _filtro == f[0], onSelected: (_) { _filtro = f[0]; _cargar(); }),
                  ),
              ]),
            ),
          ),
          FilledButton.icon(onPressed: _nuevo, icon: const Icon(Icons.person_add_alt), label: const Text('Nuevo')),
        ]),
      ),
      Expanded(
        child: _cargando
            ? _esperaW()
            : _error != null
                ? _errorBox(_error!, _cargar)
                : RefreshIndicator(
                    onRefresh: _cargar,
                    child: _lista_.isEmpty
                        ? ListView(children: const [Padding(padding: EdgeInsets.all(40), child: Center(child: Text('No hay postulantes en esta lista.', textAlign: TextAlign.center)))])
                        : ListView.builder(
                            padding: const EdgeInsets.only(bottom: 30),
                            itemCount: _lista_.length,
                            itemBuilder: (_, i) {
                              final p = _lista_[i];
                              final pr = _mapa(p['progreso']);
                              return Card(
                                margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                                child: ListTile(
                                  leading: CircleAvatar(backgroundColor: _colorPost(p['estado'].toString()).withOpacity(0.15), child: Icon(Icons.person_search, color: _colorPost(p['estado'].toString()))),
                                  title: Text('${p['nombres']} ${p['apellidos'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                  subtitle: Text('${p['puesto'] ?? 'Sin puesto'} · ${_estadoPostTxt[p['estado']] ?? p['estado']}\nDocumentos: ${pr['entregados']} de ${pr['total']}'),
                                  isThreeLine: true,
                                  trailing: SizedBox(
                                    width: 38,
                                    height: 38,
                                    child: CircularProgressIndicator(value: ((pr['total'] as num?) ?? 1) == 0 ? 0 : ((pr['entregados'] as num?) ?? 0) / ((pr['total'] as num?) ?? 1), backgroundColor: Colors.grey.shade200),
                                  ),
                                  onTap: () async {
                                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PostulantePage(api: widget.api, id: p['id'] as int)));
                                    _cargar();
                                  },
                                ),
                              );
                            },
                          ),
                  ),
      ),
    ]);
  }
}

class _PostulanteSheet extends StatefulWidget {
  const _PostulanteSheet({required this.api});
  final _Api api;
  @override
  State<_PostulanteSheet> createState() => _PostulanteSheetState();
}

class _PostulanteSheetState extends State<_PostulanteSheet> {
  final Map<String, TextEditingController> _c = {for (final k in ['nombres', 'apellidos', 'dni', 'celular', 'puesto', 'nota']) k: TextEditingController()};
  bool _enviando = false;

  Future<void> _guardar() async {
    setState(() => _enviando = true);
    try {
      final r = _mapa(await widget.api.post('/rrhh/postulantes', {for (final e in _c.entries) e.key: e.value.text.trim(), 'usuarioId': widget.api.usuarioId}));
      if (mounted) Navigator.pop(context, r['id'] as int?);
    } catch (e) {
      if (mounted) {
        _aviso(context, e.toString(), error: true);
        setState(() => _enviando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget f(String k, String l, {TextInputType? t}) => Padding(padding: const EdgeInsets.only(bottom: 8), child: TextField(controller: _c[k], keyboardType: t, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: l, border: const OutlineInputBorder(), isDense: true)));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Nuevo postulante', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          f('nombres', 'Nombres'),
          f('apellidos', 'Apellidos'),
          f('dni', 'DNI', t: TextInputType.number),
          f('celular', 'Celular', t: TextInputType.phone),
          f('puesto', 'Puesto al que postula'),
          f('nota', 'Observación'),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)), onPressed: _enviando ? null : _guardar, child: const Text('Guardar y subir documentos')),
        ]),
      ),
    );
  }
}

class _PostulantePage extends StatefulWidget {
  const _PostulantePage({required this.api, required this.id});
  final _Api api;
  final int id;
  @override
  State<_PostulantePage> createState() => _PostulantePageState();
}

class _PostulantePageState extends State<_PostulantePage> {
  Map<String, dynamic> _d = {};
  bool _cargando = true;
  String? _error;

  Map<String, dynamic> get _p => _mapa(_d['postulante']);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    try {
      _d = _mapa(await widget.api.get('/rrhh/postulantes/${widget.id}'));
      _error = null;
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _subir(String tipo, String nombre) async {
    final path = await _archivo(context);
    if (path == null) return;
    try {
      await widget.api.post('/rrhh/postulantes/${widget.id}/documentos', {'tipo': tipo, 'nombre': nombre}, archivo: path);
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _estado(String e) async {
    try {
      await widget.api.post('/rrhh/postulantes/${widget.id}/estado', {'estado': e});
      _cargar();
    } catch (x) {
      if (mounted) _aviso(context, x.toString(), error: true);
    }
  }

  Future<void> _contratar() async {
    final p = _p;
    final id = await Navigator.of(context).push<int>(MaterialPageRoute(
      builder: (_) => _TrabajadorForm(api: widget.api, prefill: {'nombres': p['nombres'], 'apellidos': p['apellidos'], 'dni': p['dni'], 'celular': p['celular'], 'cargo': p['puesto']}),
    ));
    if (id == null) return;
    try {
      final r = _mapa(await widget.api.post('/rrhh/postulantes/${widget.id}/contratado', {'trabajadorId': id}));
      if (mounted) _aviso(context, 'Contratado. ${r['copiados']} documento(s) pasaron a su expediente.');
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final pr = _mapa(_d['progreso']);
    final docs = _lista(_d['documentos']);
    final estado = p['estado']?.toString() ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(_cargando ? 'Postulante' : '${p['nombres']} ${p['apellidos'] ?? ''}')),
      body: _cargando
          ? _esperaW()
          : _error != null
              ? _errorBox(_error!, _cargar)
              : ListView(padding: const EdgeInsets.only(bottom: 40), children: [
                  _seccion('Datos', icono: Icons.person, children: [
                    Text('${p['puesto'] ?? 'Sin puesto'} · ${_estadoPostTxt[estado] ?? estado}', style: TextStyle(fontWeight: FontWeight.bold, color: _colorPost(estado))),
                    if (p['dni'] != null) Text('DNI ${p['dni']}'),
                    if (p['celular'] != null) Text('Cel. ${p['celular']}'),
                    if (p['nota'] != null) Text('${p['nota']}'),
                  ]),
                  _seccion('Documentos (${pr['entregados']} de ${pr['total']} obligatorios)', icono: Icons.folder_open, children: [
                    for (final c in _lista(pr['checklist']))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(c['entregado'] == true ? Icons.check_circle : Icons.radio_button_unchecked, color: c['entregado'] == true ? Colors.green : Colors.grey),
                        title: Text('${c['nombre']}${c['obligatorio'] == true ? '' : ' (opcional)'}'),
                        trailing: estado == 'CONTRATADO' ? null : IconButton(icon: const Icon(Icons.add_a_photo, color: Colors.blue), onPressed: () => _subir(c['tipo'].toString(), c['nombre'].toString())),
                        onTap: () {
                          final d = docs.where((x) => x['tipo'] == c['tipo']);
                          if (d.isNotEmpty) _verArchivo(context, d.first['url']?.toString(), titulo: c['nombre'].toString());
                        },
                      ),
                    for (final d in docs.where((d) => !DOCS_POST.contains(d['tipo'])))
                      ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.attach_file), title: Text('${d['nombre']}'), onTap: () => _verArchivo(context, d['url']?.toString())),
                    if (estado != 'CONTRATADO') TextButton.icon(onPressed: () => _subir('OTRO', 'Otro documento'), icon: const Icon(Icons.add), label: const Text('Agregar otro documento')),
                  ]),
                  if (estado != 'CONTRATADO')
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Wrap(spacing: 8, runSpacing: 6, children: [
                        if (estado == 'NUEVO') OutlinedButton(onPressed: () => _estado('EN_REVISION'), child: const Text('Pasar a revisión')),
                        if (estado != 'APROBADO') OutlinedButton(onPressed: () => _estado('APROBADO'), child: const Text('Aprobar')),
                        if (estado != 'DESCARTADO') OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Colors.red), onPressed: () => _estado('DESCARTADO'), child: const Text('Descartar')),
                        FilledButton.icon(onPressed: _contratar, icon: const Icon(Icons.how_to_reg), label: const Text('Contratar')),
                      ]),
                    ),
                  if (estado == 'CONTRATADO')
                    const Padding(padding: EdgeInsets.all(14), child: Text('Ya fue contratado. Sus documentos están en su expediente de trabajador.', style: TextStyle(color: Colors.black54))),
                ]),
    );
  }
}

const DOCS_POST = ['DNI', 'CV', 'ANTECEDENTES', 'FOTO', 'RECIBO', 'MEDICO', 'REFERENCIAS'];

// ===========================================================================
// FERIADOS (lista del año, con opción de agregar o quitar)
// ===========================================================================
class _FeriadosPage extends StatefulWidget {
  const _FeriadosPage({required this.api});
  final _Api api;
  @override
  State<_FeriadosPage> createState() => _FeriadosPageState();
}

class _FeriadosPageState extends State<_FeriadosPage> {
  int _anio = DateTime.now().year;
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _cfg = {};
  bool _cargando = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    try {
      _cfg = _mapa(await widget.api.get('/rrhh/config'));
      _items = _lista(_mapa(await widget.api.get('/rrhh/feriados', {'anio': _anio}))['items']);
      _error = null;
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _guardar(List extra, List quitados) async {
    try {
      await widget.api.put('/rrhh/config', {'feriadosExtra': extra, 'feriadosQuitados': quitados});
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _agregar() async {
    final f = await _pickFecha(context, inicial: '$_anio-01-01');
    if (f == null || !mounted) return;
    final nombre = await _pedirTexto(context, 'Nombre del día no laborable', hint: 'Ej: Aniversario de Atalaya');
    if (nombre == null || nombre.isEmpty) return;
    final extra = List.from(_cfg['feriadosExtra'] as List? ?? const [])..add({'fecha': f, 'nombre': nombre});
    await _guardar(extra, List.from(_cfg['feriadosQuitados'] as List? ?? const []));
  }

  Future<void> _quitar(Map<String, dynamic> it) async {
    if (!await _confirmar(context, 'Quitar feriado', '¿Quitar "${it['nombre']}" (${it['fecha']}) de la lista? Dejará de contarse como feriado.', si: 'Sí, quitar')) return;
    final extra = List.from(_cfg['feriadosExtra'] as List? ?? const []);
    final quitados = List.from(_cfg['feriadosQuitados'] as List? ?? const []);
    if (it['oficial'] == true) {
      quitados.add(it['fecha']);
    } else {
      extra.removeWhere((x) => x['fecha'] == it['fecha']);
    }
    await _guardar(extra, quitados);
  }

  Future<void> _restaurar(String fecha) async {
    final quitados = List.from(_cfg['feriadosQuitados'] as List? ?? const [])..remove(fecha);
    await _guardar(List.from(_cfg['feriadosExtra'] as List? ?? const []), quitados);
  }

  @override
  Widget build(BuildContext context) {
    final quitados = (_cfg['feriadosQuitados'] as List? ?? const []).where((f) => f.toString().startsWith('$_anio')).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Feriados')),
      floatingActionButton: FloatingActionButton.extended(onPressed: _agregar, icon: const Icon(Icons.add), label: const Text('Agregar día')),
      body: _cargando
          ? _esperaW()
          : _error != null
              ? _errorBox(_error!, _cargar)
              : ListView(padding: const EdgeInsets.only(bottom: 90), children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('Son los feriados no laborables del Perú. Semana Santa se calcula sola cada año. En planilla estos días se pagan completos, y si alguien trabaja un feriado cobra extra.', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                  ),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    IconButton(icon: const Icon(Icons.chevron_left), onPressed: () { _anio--; _cargar(); }),
                    Text('$_anio', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    IconButton(icon: const Icon(Icons.chevron_right), onPressed: () { _anio++; _cargar(); }),
                  ]),
                  for (final it in _items)
                    ListTile(
                      leading: Icon(it['oficial'] == true ? Icons.flag : Icons.star, color: it['oficial'] == true ? Colors.indigo : Colors.orange),
                      title: Text('${it['nombre']}'),
                      subtitle: Text(DateFormat("EEEE d 'de' MMMM", 'es').format(DateTime.parse(it['fecha'].toString())) + (it['oficial'] == true ? '' : ' · agregado por ti')),
                      trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => _quitar(it)),
                    ),
                  if (quitados.isNotEmpty) ...[
                    const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('Feriados que quitaste', style: TextStyle(fontWeight: FontWeight.bold))),
                    for (final q in quitados) ListTile(dense: true, title: Text('$q'), trailing: TextButton(onPressed: () => _restaurar(q.toString()), child: const Text('Volver a poner'))),
                  ],
                ]),
    );
  }
}

// Fecha y hora (Lima) en que se registró un pago a una entidad
String _cuandoRegistro(dynamic v) {
  final d = DateTime.tryParse('${v ?? ''}');
  if (d == null) return '';
  return DateFormat('dd/MM/yyyy HH:mm').format(d.toUtc().subtract(const Duration(hours: 5)));
}

/// Anula un pago a AFP/ONP/EsSalud registrado por error. Si la caja de ese día sigue abierta, el dinero vuelve a la caja.
/// Después de anular, vuelve a aparecer el botón "Pagar".
Future<bool> _anularPagoEntidad(BuildContext context, _Api api, Map<String, dynamic> pg, String entidad) async {
  final motivo = await _pedirTexto(context, 'Motivo para anular este pago de $entidad', hint: 'Ej: lo registré antes de pagar');
  if (motivo == null || motivo.trim().length < 3) return false;
  try {
    final r = _mapa(await api.post('/rrhh/obligaciones/${pg['id']}/anular', {'motivo': motivo}));
    if (context.mounted) _aviso(context, r['aviso']?.toString() ?? 'Pago anulado. Ya puedes registrar el pago de nuevo.');
    return true;
  } catch (e) {
    if (context.mounted) _aviso(context, e.toString(), error: true);
    return false;
  }
}

// ===========================================================================
// Pago de AFP / ONP / EsSalud
// ===========================================================================
class _PagarObligacionSheet extends StatefulWidget {
  const _PagarObligacionSheet({required this.api, required this.periodo, required this.item});
  final _Api api;
  final String periodo;
  final Map<String, dynamic> item;
  @override
  State<_PagarObligacionSheet> createState() => _PagarObligacionSheetState();
}

class _PagarObligacionSheetState extends State<_PagarObligacionSheet> {
  final _codigo = TextEditingController();
  late final TextEditingController _monto = TextEditingController(text: ((widget.item['pendiente'] as num?) ?? 0).toStringAsFixed(2));
  bool _parcial = false;
  bool _caja = true;
  double get _calculado => ((widget.item['pendiente'] as num?) ?? 0).toDouble();
  double get _aPagar => double.tryParse(_monto.text.replaceAll(',', '.')) ?? 0;
  void _sumar(double d) => setState(() => _monto.text = (_aPagar + d).clamp(0, 999999).toStringAsFixed(2));
  String? _foto_;
  bool _enviando = false;

  Future<void> _pagar() async {
    setState(() => _enviando = true);
    try {
      await widget.api.post('/rrhh/obligaciones/pagar', {
        'periodo': widget.periodo, 'entidad': widget.item['entidad'], 'monto': _aPagar, 'parcial': _parcial, 'desdeCaja': _caja, 'codigo': _codigo.text.trim(),
        'usuarioId': widget.api.usuarioId, 'sucursalId': widget.api.sucursalId > 0 ? widget.api.sucursalId : null,
      }, archivo: _foto_);
      if (mounted) {
        Navigator.pop(context, true);
        _aviso(context, 'Pago registrado');
      }
    } catch (e) {
      if (mounted) {
        _aviso(context, e.toString(), error: true);
        setState(() => _enviando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Pagar ${widget.item['entidad']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          Text('Calculado por el sistema: ${_money(_calculado)}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 6),
          TextField(
            controller: _monto,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(prefixText: 'S/ ', labelText: 'Monto que se paga (puedes cambiarlo)', border: OutlineInputBorder()),
          ),
          Wrap(spacing: 6, children: [
            for (final d in const [-15.0, -10.0, -5.0, 5.0, 10.0, 15.0])
              ActionChip(label: Text('${d > 0 ? '+' : '−'}${d.abs().toStringAsFixed(0)}'), onPressed: () => _sumar(d)),
          ]),
          if ((_aPagar - _calculado).abs() >= 0.01)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _aPagar > _calculado ? 'Pagas ${_money(_aPagar - _calculado)} MÁS de lo calculado (la entidad cambió el monto).' : 'Pagas ${_money(_calculado - _aPagar)} MENOS de lo calculado.',
                style: TextStyle(fontSize: 12, color: Colors.orange.shade800, fontWeight: FontWeight.w600),
              ),
            ),
          if (_aPagar < _calculado - 0.01)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Es un pago parcial'),
              subtitle: Text(_parcial ? 'Queda el saldo pendiente por pagar.' : 'Se da por pagado completo con este monto.', style: const TextStyle(fontSize: 12)),
              value: _parcial,
              onChanged: (v) => setState(() => _parcial = v),
            ),
          const SizedBox(height: 6),
          TextField(controller: _codigo, decoration: const InputDecoration(labelText: 'Código de pago (el que te pasa el contador)', helperText: 'Ej: N° de ticket AFPnet o N° de pago SUNAT', border: OutlineInputBorder(), isDense: true)),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('El dinero sale de la caja de hoy'),
            subtitle: Text(_caja ? 'Se descuenta de la caja ahora. El voucher lo puedes subir después (máximo 10 días).' : 'Pago por banco, Yape o la plataforma: no toca la caja.'),
            value: _caja,
            onChanged: (v) => setState(() => _caja = v),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              final f = await _foto(context);
              if (f != null) setState(() => _foto_ = f);
            },
            icon: Icon(_foto_ == null ? Icons.photo_camera : Icons.check_circle, color: _foto_ == null ? null : Colors.green),
            label: Text(_foto_ == null ? 'Foto del voucher (o súbelo después)' : 'Foto lista · tocar para cambiar'),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: _enviando ? null : _pagar, icon: const Icon(Icons.check), label: Text(_enviando ? 'Guardando…' : 'Registrar pago')),
        ]),
      ),
    );
  }
}


// ===========================================================================
// HOJA DEL MES: como la hoja del cuaderno (calendario + adelantos + cuenta)
// ===========================================================================
const _tipoPagoTxt = {
  'ADELANTO': 'Adelanto', 'PRESTAMO': 'Préstamo', 'QUINCENA': 'Quincena', 'SUELDO': 'Sueldo', 'JORNAL': 'Pago de días',
  'REFRIGERIO': 'Bono de refrigerio', 'BONO': 'Bono', 'DESCUENTO': 'Descuento', 'GRATIFICACION': 'Gratificación', 'CTS': 'CTS',
  'LIQUIDACION': 'Liquidación', 'VACACIONES': 'Vacaciones',
};

class _HojaMesPage extends StatefulWidget {
  const _HojaMesPage({required this.api, required this.t});
  final _Api api;
  final Map<String, dynamic> t;
  @override
  State<_HojaMesPage> createState() => _HojaMesPageState();
}

class _HojaMesPageState extends State<_HojaMesPage> {
  String _mes = _mesActual();
  Map<String, Map<String, dynamic>> _dias = {};
  Map<String, String> _feriados = {};
  List<Map<String, dynamic>> _pagos = [];
  Map<String, dynamic> _saldo = {};
  List<Map<String, dynamic>> _cambios = [];
  bool _cargando = true;
  String? _error;

  int get _id => (widget.t['id'] as num).toInt();

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  void _mover(int d) {
    final f = DateTime.parse('$_mes-01');
    _mes = DateFormat('yyyy-MM').format(DateTime(f.year, f.month + d, 1));
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final anio = int.parse(_mes.substring(0, 4));
      final r = await Future.wait([
        widget.api.get('/rrhh/asistencia/trabajador/$_id', {'periodo': _mes}),
        widget.api.get('/rrhh/feriados', {'anio': anio}),
        widget.api.get('/rrhh/historial', {'trabajadorId': _id, 'periodo': _mes}),
        widget.api.get('/rrhh/saldo/$_id'),
        widget.api.get('/rrhh/asistencia/historial', {'trabajadorId': _id, 'periodo': _mes}),
      ]);
      _cambios = _lista(_mapa(r[4])['items']);
      _dias = {for (final d in _lista(_mapa(r[0])['dias'])) d['fecha'].toString().substring(0, 10): d};
      _feriados = {for (final f in _lista(_mapa(r[1])['items'])) f['fecha'].toString().substring(0, 10): f['nombre'].toString()};
      _pagos = _lista(_mapa(r[2])['pagos']);
      _saldo = _mapa(r[3]);
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  /// Estado que se muestra para un día (lo marcado, o lo que corresponde por defecto)
  String _estadoDe(DateTime d) {
    final f = DateFormat('yyyy-MM-dd').format(d);
    final ing = widget.t['fechaIngreso']?.toString().substring(0, 10) ?? '0000-00-00';
    final cese = widget.t['fechaCese']?.toString().substring(0, 10);
    if (f.compareTo(ing) < 0) return 'ANTES';
    if (cese != null && f.compareTo(cese) > 0) return 'ANTES';
    final m = _dias[f];
    if (m != null) return m['estado'].toString();
    if (_feriados.containsKey(f)) return 'FERIADO_AUTO';
    final desc = widget.t['diaDescanso'] as num?;
    if (desc != null && d.weekday % 7 == desc.toInt()) return 'DESCANSO_AUTO';
    if (f.compareTo(_hoy()) > 0) return 'FUTURO';
    return 'SIN_MARCAR';
  }

  Color _color(String e) {
    switch (e) {
      case 'PRESENTE':
        return Colors.green.shade600;
      case 'TARDANZA':
        return Colors.orange.shade700;
      case 'MEDIO_DIA':
        return Colors.amber.shade600;
      case 'FALTA':
        return Colors.red.shade600;
      case 'FALTA_JUSTIFICADA':
      case 'PERMISO':
        return Colors.red.shade200;
      case 'VACACIONES':
        return Colors.teal.shade400;
      case 'DESCANSO_MEDICO':
        return Colors.pink.shade300;
      case 'FERIADO':
      case 'FERIADO_AUTO':
        return Colors.purple.shade400;
      case 'DESCANSO':
      case 'DESCANSO_AUTO':
        return Colors.blueGrey.shade300;
      default:
        return Colors.transparent;
    }
  }

  String _marca(String e) {
    switch (e) {
      case 'FALTA':
        return '✕';
      case 'MEDIO_DIA':
        return '½';
      case 'TARDANZA':
        return 'T';
      default:
        return '';
    }
  }

  Future<void> _varios() async {
    final primero = DateTime.parse('$_mes-01');
    var desde = DateFormat('yyyy-MM-dd').format(primero);
    var hasta = DateFormat('yyyy-MM-dd').format(DateTime(primero.year, primero.month + 1, 0));
    if (hasta.compareTo(_hoy()) > 0) hasta = _hoy();
    var estado = 'PRESENTE';
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Marcar varios días de una vez', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const Text('Ejemplo: todo octubre como asistido. Los domingos y feriados quedan como descanso o feriado. Los días que ya tenías marcados no se tocan.', style: TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final f = await _pickFecha(ctx, inicial: desde);
                      if (f != null) setS(() => desde = f);
                    },
                    child: Text('Desde\n${_fechaCorta(desde)}', textAlign: TextAlign.center),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final f = await _pickFecha(ctx, inicial: hasta);
                      if (f != null) setS(() => hasta = f);
                    },
                    child: Text('Hasta\n${_fechaCorta(hasta)}', textAlign: TextAlign.center),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              Wrap(spacing: 8, children: [
                for (final e in const [['PRESENTE', 'Asistió ✔'], ['FALTA', 'Faltó ✕'], ['VACACIONES', 'Vacaciones'], ['PERMISO', 'Permiso'], ['DESCANSO_MEDICO', 'Descanso médico']])
                  ChoiceChip(label: Text(e[1]), selected: estado == e[0], onSelected: (_) => setS(() => estado = e[0])),
              ]),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.done_all),
                label: const Text('Marcar esos días'),
              ),
            ]),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final ing = widget.t['fechaIngreso']?.toString().substring(0, 10) ?? '0000-00-00';
    var ajustar = false;
    if (desde.compareTo(ing) < 0) {
      if (!await _confirmar(context, 'Fecha de ingreso', 'Empezó a trabajar el ${_fechaCorta(ing)}, pero marcas desde el ${_fechaCorta(desde)}. ¿Cambiar su fecha de ingreso al ${_fechaCorta(desde)}?', si: 'Sí, cambiar')) return;
      ajustar = true;
    }
    try {
      final r = _mapa(await widget.api.post('/rrhh/asistencia/rellenar', {'trabajadorId': _id, 'desde': desde, 'hasta': hasta, 'estado': estado, 'ajustarIngreso': ajustar, 'usuarioId': widget.api.usuarioId}));
      if (mounted) _aviso(context, '${r['marcados']} día(s) marcados');
      if (ajustar) widget.t['fechaIngreso'] = desde;
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _rellenar() async {
    final primero = DateTime.parse('$_mes-01');
    final ultimo = DateTime(primero.year, primero.month + 1, 0);
    final ayer = DateTime.now().subtract(const Duration(days: 1));
    final hasta = ultimo.isBefore(ayer) ? ultimo : ayer;
    if (!await _confirmar(context, 'Dar por asistidos', 'Se marcarán como asistidos todos los días sin marcar de este mes (hasta ${DateFormat('dd/MM').format(hasta)}). Descansos y feriados quedan como tales. Después puedes tocar un día para corregir una falta.', si: 'Sí, marcar')) return;
    try {
      final r = _mapa(await widget.api.post('/rrhh/asistencia/rellenar', {'trabajadorId': _id, 'desde': DateFormat('yyyy-MM-dd').format(primero), 'hasta': DateFormat('yyyy-MM-dd').format(hasta), 'usuarioId': widget.api.usuarioId}));
      if (mounted) _aviso(context, '${r['marcados']} día(s) marcados');
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _tocar(DateTime d) async {
    final est = _estadoDe(d);
    if (est == 'ANTES') {
      _aviso(context, 'Ese día es antes de que empiece a trabajar', error: true);
      return;
    }
    if (est == 'DESCANSO_AUTO') {
      _aviso(context, 'Es su día de descanso: se paga solo, no hay que marcarlo');
      return;
    }
    final f = DateFormat('yyyy-MM-dd').format(d);
    if (_dias[f]?['pagadoJornal'] == true) {
      _aviso(context, 'Ese día ya fue pagado: para cambiarlo primero anula ese pago', error: true);
      return;
    }
    final marcado = _dias[f] != null;
    final futuro = f.compareTo(_hoy()) > 0;
    final opciones = <List<String>>[
      if (!futuro) ['PRESENTE', 'Asistió ✔'],
      if (!futuro) ['TARDANZA', 'Llegó tarde'],
      if (!futuro) ['MEDIO_DIA', 'Medio día (½)'],
      if (!futuro) ['FALTA', 'Faltó ✕'],
      ['FALTA_JUSTIFICADA', 'Falta justificada'],
      ['PERMISO', 'Permiso'],
      ['DESCANSO', 'Descanso'],
      ['FERIADO', 'Feriado'],
      if (marcado) ['SIN_MARCA', '✖ Quitar marca (no trabajó)'],
    ];
    final elegido = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${_nomDias[d.weekday % 7]} ${d.day} de ${_nombreMes(d.month)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            if (_feriados[f] != null) Text('Feriado: ${_feriados[f]}', style: TextStyle(color: Colors.purple.shade700)),
            if (marcado) Text('Ahora dice: ${_estadoAsisTxt[est] ?? est}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            const Text('¿Qué pasó este día?', style: TextStyle(color: Colors.black54)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in opciones)
                ActionChip(
                  avatar: CircleAvatar(backgroundColor: _color(o[0]), radius: 7),
                  label: Text(o[1]),
                  onPressed: () => Navigator.pop(context, o[0]),
                ),
            ]),
          ]),
        ),
      ),
    );
    if (elegido == null || !mounted) return;
    String? nota;
    Map<String, double>? fraccion;
    if (elegido == 'SIN_MARCA') {
      if (!await _confirmar(context, 'Quitar la marca', '${_nomDias[d.weekday % 7]} ${d.day} de ${_nombreMes(d.month)}: se borra la marca y queda como que NO trabajó. Queda guardado en el historial de cambios.', si: 'Sí, quitar', color: Colors.red)) return;
    }
    if (elegido == 'MEDIO_DIA') {
      fraccion = await _pedirFraccion(context);
      if (fraccion == null || !mounted) return;
    }
    if (['FALTA', 'FALTA_JUSTIFICADA', 'PERMISO', 'MEDIO_DIA'].contains(elegido)) {
      nota = await _pedirTexto(context, 'Motivo (opcional)', hint: 'Ej: enfermedad, salió a las 2 pm…');
      if (nota == null) return;
    }
    try {
      await widget.api.post('/rrhh/asistencia/manual', {'trabajadorId': _id, 'estado': elegido, 'fecha': f, 'dias': 1, 'nota': nota, 'usuarioId': widget.api.usuarioId, if (fraccion != null) ...fraccion});
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  static const _meses = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'setiembre', 'octubre', 'noviembre', 'diciembre'];
  String _nombreMes(int m) => _meses[m - 1];

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final primero = DateTime.parse('$_mes-01');
    final diasMes = DateTime(primero.year, primero.month + 1, 0).day;
    final huecos = primero.weekday - 1; // semana empieza en lunes
    final celdas = <Widget>[
      for (var i = 0; i < huecos; i++) const SizedBox(),
      for (var n = 1; n <= diasMes; n++) _celda(DateTime(primero.year, primero.month, n)),
    ];
    // conteos
    var asistio = 0, tardes = 0, medios = 0, faltas = 0, ferTrab = 0, sinMarcar = 0;
    for (var n = 1; n <= diasMes; n++) {
      final d = DateTime(primero.year, primero.month, n);
      final e = _estadoDe(d);
      final f = DateFormat('yyyy-MM-dd').format(d);
      if (e == 'PRESENTE') asistio++;
      if (e == 'TARDANZA') {
        asistio++;
        tardes++;
      }
      if (e == 'MEDIO_DIA') medios++;
      if (e == 'FALTA') faltas++;
      if ((e == 'PRESENTE' || e == 'TARDANZA') && _feriados.containsKey(f)) ferTrab++;
      if (e == 'SIN_MARCAR') sinMarcar++;
    }
    final adel = _pagos.where((p) => ['ADELANTO', 'PRESTAMO', 'QUINCENA'].contains(p['tipo'])).toList();
    final totalAdel = adel.fold<double>(0, (a, p) => a + ((p['monto'] as num?) ?? 0).toDouble());
    final otros = _pagos.where((p) => !['ADELANTO', 'PRESTAMO', 'QUINCENA'].contains(p['tipo'])).toList();
    final saldo = (_saldo['saldo'] as num?) ?? 0;
    final porDia = t['vinculo'] == 'POR_DIAS' || t['modalidadPago'] == 'DIARIO';

    return Scaffold(
      appBar: AppBar(title: Text('Hoja de ${t['nombres']}')),
      body: _cargando
          ? _esperaW()
          : _error != null
              ? _errorBox(_error!, _cargar)
              : RefreshIndicator(
                  onRefresh: _cargar,
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 40), children: [
                    Card(
                      color: Colors.indigo.shade50,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(_nombreDe(t), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                          Text('Entró el ${_fechaCorta(t['fechaIngreso'])} · ${porDia ? 'Paga ${_money(t['pagoDia'] as num?)} por día' : 'Sueldo ${_money(t['sueldoMensual'] as num?)} al mes'}'),
                          if (t['diaDescanso'] != null) Text('Descansa los ${_nomDias[(t['diaDescanso'] as num).toInt()]}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                        ]),
                      ),
                    ),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => _mover(-1)),
                      Text('${_nombreMes(primero.month).toUpperCase()} ${primero.year}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => _mover(1)),
                    ]),
                    Row(children: [
                      for (final d in const ['L', 'M', 'M', 'J', 'V', 'S', 'D'])
                        Expanded(child: Center(child: Text(d, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black54)))),
                    ]),
                    const SizedBox(height: 4),
                    GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 7, mainAxisSpacing: 4, crossAxisSpacing: 4, children: celdas),
                    const SizedBox(height: 8),
                    Wrap(spacing: 10, runSpacing: 4, children: [
                      for (final l in const [['PRESENTE', 'Asistió'], ['TARDANZA', 'Tarde'], ['MEDIO_DIA', 'Medio día'], ['FALTA', 'Faltó'], ['FERIADO', 'Feriado'], ['DESCANSO', 'Descanso']])
                        Row(mainAxisSize: MainAxisSize.min, children: [CircleAvatar(radius: 6, backgroundColor: _color(l[0])), const SizedBox(width: 4), Text(l[1], style: const TextStyle(fontSize: 12))]),
                    ]),
                    const Text('Toca un día para marcarlo, corregirlo o quitarle la marca. Se puede cambiar hasta que se genere la boleta del mes (después solo el administrador).', style: TextStyle(fontSize: 12, color: Colors.black54)),
                    const SizedBox(height: 6),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: Colors.green.shade700, minimumSize: const Size.fromHeight(46)),
                      onPressed: _varios,
                      icon: const Icon(Icons.date_range),
                      label: const Text('Marcar varios días (ej. todo octubre)'),
                    ),
                    _seccion('Resumen de $_mes', icono: Icons.fact_check, children: [
                      _lineaMonto('Días asistidos', null, texto: '$asistio'),
                      if (tardes > 0) _lineaMonto('Llegó tarde', null, texto: '$tardes vez/veces'),
                      if (medios > 0) _lineaMonto('Medios días', null, texto: '$medios'),
                      _lineaMonto('Faltas', null, texto: '$faltas', rojo: faltas > 0),
                      if (ferTrab > 0) _lineaMonto('Feriados trabajados', null, texto: '$ferTrab'),
                      if (sinMarcar > 0) ...[
                        Text('Hay $sinMarcar día(s) sin marcar: no se le están sumando.', style: const TextStyle(fontSize: 12, color: Colors.deepOrange)),
                        FilledButton.tonalIcon(
                          onPressed: _rellenar,
                          icon: const Icon(Icons.done_all, size: 18),
                          label: const Text('Dar por asistidos los días sin marcar'),
                        ),
                      ],
                    ]),
                    if (_cambios.isNotEmpty)
                      _seccion('Cambios hechos en $_mes', icono: Icons.history, plegable: true, abierta: false, children: [
                        for (final c in _cambios)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${_fechaCorta(c['fecha'])}: ${c['accion'] == 'QUITAR' ? 'se quitó "${_estadoAsisTxt[c['estadoAntes']] ?? c['estadoAntes']}"' : c['accion'] == 'CREAR' ? 'se marcó "${_estadoAsisTxt[c['estadoDespues']] ?? c['estadoDespues']}"' : 'de "${_estadoAsisTxt[c['estadoAntes']] ?? c['estadoAntes']}" a "${_estadoAsisTxt[c['estadoDespues']] ?? c['estadoDespues']}"'}', style: const TextStyle(fontSize: 13)),
                            subtitle: Text('${c['usuarioNombre'] ?? 'Usuario'} · ${_fechaCorta(c['createdAt'])}${(c['detalle'] ?? '').toString().isEmpty ? '' : ' · ${c['detalle']}'}', style: const TextStyle(fontSize: 11)),
                          ),
                      ]),
                    _seccion('Adelantos de $_mes', icono: Icons.price_change, children: [
                      if (adel.isEmpty) const Text('No tiene adelantos este mes.'),
                      for (final p in adel)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Text(DateFormat('dd/MM').format(DateTime.tryParse(p['fecha'].toString())?.toLocal() ?? DateTime.now()), style: const TextStyle(fontWeight: FontWeight.bold)),
                          title: Text('${_money(p['monto'] as num?)} · ${_tipoPagoTxt[p['tipo']] ?? p['tipo']}${p['desdeCaja'] == true ? '' : ' (no salió de caja)'}'),
                          subtitle: (p['concepto'] ?? '').toString().isEmpty ? null : Text('${p['concepto']}'),
                          trailing: p['descontado'] == true ? const Icon(Icons.check_circle, color: Colors.green, size: 18) : null,
                        ),
                      if (adel.isNotEmpty) ...[const Divider(), _lineaMonto('Total adelantos', totalAdel, fuerte: true)],
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (_) => _PagoSheet(api: widget.api, trabajador: widget.t, tipoInicial: 'ADELANTO', valorHora: (_saldo['valorHora'] as num?)?.toDouble(), tarifaDia: (_saldo['tarifaDia'] as num?)?.toDouble()));
                          if (ok == true) _cargar();
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('Anotar un adelanto'),
                      ),
                    ]),
                    if (otros.isNotEmpty)
                      _seccion('Otros pagos y descuentos', icono: Icons.receipt_long, plegable: true, abierta: false, children: [
                        for (final p in otros)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${_money(p['monto'] as num?)} · ${_tipoPagoTxt[p['tipo']] ?? p['tipo']}'),
                            subtitle: Text('${_fechaCorta(p['fecha'])}${(p['concepto'] ?? '').toString().isEmpty ? '' : ' · ${p['concepto']}'}'),
                          ),
                      ]),
                    if (_saldo.isNotEmpty)
                      Card(
                        color: saldo > 0 ? Colors.green.shade50 : Colors.amber.shade50,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('CUENTA (${_saldo['desde'] ?? ''} al ${_saldo['hasta'] ?? ''})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black54)),
                            const SizedBox(height: 6),
                            _lineaMonto('${_saldo['diasPagables']} día(s) × ${_money(_saldo['tarifaDia'] as num?)}', (_saldo['ganado'] as num?)),
                            if (((_saldo['extraFeriados'] as num?) ?? 0) > 0) _lineaMonto('+ Feriados trabajados (${_saldo['feriadosTrabajados']})', _saldo['extraFeriados'] as num?),
                            if (((_saldo['horasExtra'] as num?) ?? 0) > 0) _lineaMonto('+ Horas extra', _saldo['horasExtra'] as num?),
                            if (((_saldo['bonos'] as num?) ?? 0) > 0) _lineaMonto('+ Bonos', _saldo['bonos'] as num?),
                            if (((_saldo['descuentos'] as num?) ?? 0) > 0) _lineaMonto('− Descuentos', -((_saldo['descuentos'] as num?) ?? 0), rojo: true),
                            if (((_saldo['pagado'] as num?) ?? 0) > 0) _lineaMonto('− Ya pagado', -((_saldo['pagado'] as num?) ?? 0)),
                            if (((_saldo['adelantos'] as num?) ?? 0) > 0) _lineaMonto('− Adelantos', -((_saldo['adelantos'] as num?) ?? 0), rojo: true),
                            const Divider(),
                            Row(children: [
                              const Expanded(child: Text('SALDO A PAGAR', style: TextStyle(fontWeight: FontWeight.bold))),
                              Text(_money(saldo), style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: saldo >= 0 ? Colors.green.shade800 : Colors.red)),
                            ]),
                            Text(_saldo['enCurso'] == true ? 'Está en planilla: se paga el mes completo (${_money(_saldo['sueldoMes'] as num?)}) con la boleta cuando termine el mes. No se cuenta por días.' : 'Es lo que se le debe pagar hoy, ya restados los adelantos.', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                          ]),
                        ),
                      ),
                  ]),
                ),
    );
  }

  Widget _celda(DateTime d) {
    final e = _estadoDe(d);
    final color = _color(e);
    final antes = e == 'ANTES';
    final sin = e == 'SIN_MARCAR';
    final f = DateFormat('yyyy-MM-dd').format(d);
    final esHoy = f == _hoy();
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _tocar(d),
      child: Container(
        decoration: BoxDecoration(
          color: antes ? Colors.grey.shade200 : (e == 'FUTURO' ? Colors.grey.shade50 : color.withOpacity(color == Colors.transparent ? 0 : 0.9)),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: sin ? Colors.red.shade200 : (esHoy ? Colors.indigo : Colors.grey.shade300), width: esHoy ? 2 : 1),
        ),
        child: Stack(alignment: Alignment.center, children: [
          Text('${d.day}', style: TextStyle(fontWeight: FontWeight.bold, color: (antes || sin || e == 'FUTURO') ? Colors.black45 : Colors.white)),
          if (_marca(e).isNotEmpty) Positioned(right: 3, top: 0, child: Text(e == 'MEDIO_DIA' && _dias[f]?['fraccion'] != null && (_dias[f]!['fraccion'] as num) != 0.5 ? '${_dias[f]!['fraccion']}' : _marca(e), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold))),
        ]),
      ),
    );
  }
}


// ===========================================================================
// PAGAR UN PERIODO ANTERIOR / NO REGISTRADO (ej. todo octubre)
// ===========================================================================
class _PeriodoAnteriorSheet extends StatefulWidget {
  const _PeriodoAnteriorSheet({required this.api, required this.trabajador});
  final _Api api;
  final Map<String, dynamic> trabajador;
  @override
  State<_PeriodoAnteriorSheet> createState() => _PeriodoAnteriorSheetState();
}

class _PeriodoAnteriorSheetState extends State<_PeriodoAnteriorSheet> {
  late String _desde;
  late String _hasta;
  final _dias = TextEditingController();
  final _tarifa = TextEditingController();
  final _extra = TextEditingController();
  final _desc = TextEditingController();
  final _nota = TextEditingController();
  bool _descontarAdel = true;
  bool _marcar = true;
  bool _caja = true;
  String? _foto_;
  String? _firma;
  bool _cargando = true;
  bool _enviando = false;
  double _adelantos = 0;

  bool get _diario => widget.trabajador['vinculo'] == 'POR_DIAS' || widget.trabajador['modalidadPago'] == 'DIARIO';

  @override
  void initState() {
    super.initState();
    final hoy = DateTime.now();
    final ini = DateTime(hoy.year, hoy.month - 1, 1);
    final fin = DateTime(hoy.year, hoy.month, 0);
    _desde = DateFormat('yyyy-MM-dd').format(ini);
    _hasta = DateFormat('yyyy-MM-dd').format(fin);
    widget.api.get('/rrhh/saldo/${widget.trabajador['id']}').then((v) {
      final s = _mapa(v);
      _tarifa.text = ((s['tarifaDia'] as num?) ?? 0).toStringAsFixed(2);
      _adelantos = ((s['adelantos'] as num?) ?? 0).toDouble();
      _sugerirDias();
      if (mounted) setState(() => _cargando = false);
    }).catchError((_) {
      if (mounted) setState(() => _cargando = false);
    });
  }

  void _sugerirDias() {
    final a = DateTime.parse(_desde), b = DateTime.parse(_hasta);
    var n = b.difference(a).inDays + 1;
    if (n < 0) n = 0;
    if (!_diario) n = n > 30 ? 30 : n;
    _dias.text = '$n';
  }

  double _num(TextEditingController c) => double.tryParse(c.text.replaceAll(',', '.')) ?? 0;

  double get _bruto => _num(_dias) * _num(_tarifa) + _num(_extra) - _num(_desc);
  double get _adelDesc => (_descontarAdel && _adelantos <= _bruto) ? _adelantos : 0;
  double get _neto => _bruto - _adelDesc;

  Future<void> _pagar() async {
    if (_foto_ == null) {
      _aviso(context, 'Toma la foto del trabajador recibiendo su pago', error: true);
      return;
    }
    if (_firma == null) {
      _aviso(context, 'El trabajador debe firmar el recibo', error: true);
      return;
    }
    setState(() => _enviando = true);
    try {
      final r = _mapa(await widget.api.post('/rrhh/pagos/periodo-anterior', {
        'trabajadorId': widget.trabajador['id'], 'desde': _desde, 'hasta': _hasta, 'dias': _dias.text.replaceAll(',', '.'),
        'tarifaDia': _tarifa.text.replaceAll(',', '.'), 'extra': _num(_extra), 'descuento': _num(_desc), 'nota': _nota.text.trim(),
        'descontarAdelantos': _descontarAdel, 'marcarAsistencia': _marcar, 'desdeCaja': _caja,
        'usuarioId': widget.api.usuarioId, 'usuarioNombre': widget.api.usuarioNombre, 'sucursalId': widget.api.sucursalId > 0 ? widget.api.sucursalId : null,
      }, archivo: _foto_, firma: _firma));
      if (mounted) {
        _aviso(context, 'Pago registrado: ${_money(r['neto'] as num?)}');
        await _reciboPago(context, widget.api, r, widget.trabajador);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _enviando = false);
  }

  Widget _campoNum(String l, TextEditingController c, {String? ayuda, String? prefijo}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: l, helperText: ayuda, prefixText: prefijo, border: const OutlineInputBorder(), isDense: true),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = widget.trabajador;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: _cargando
              ? _esperaW()
              : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Pagar días pendientes a ${t['nombres']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const Text('Sirve para pagar un mes entero, una semana o unos pocos días que ya trabajó y no estaban registrados (por ejemplo, todo octubre o los últimos 5 días). Vale para planilla, personal por días y recibo por honorarios.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.event, size: 18),
                        label: Text('Desde\n${_fechaCorta(_desde)}', textAlign: TextAlign.center),
                        onPressed: () async {
                          final f = await _pickFecha(context, inicial: _desde, max: DateTime.now());
                          if (f != null) setState(() { _desde = f; _sugerirDias(); });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.event_available, size: 18),
                        label: Text('Hasta\n${_fechaCorta(_hasta)}', textAlign: TextAlign.center),
                        onPressed: () async {
                          final f = await _pickFecha(context, inicial: _hasta, max: DateTime.now());
                          if (f != null) setState(() { _hasta = f; _sugerirDias(); });
                        },
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  _campoNum('¿Cuántos días trabajó?', _dias, ayuda: _diario ? 'Cuenta solo los días que vino' : 'Mes completo = 30 días. Si trabajó una semana o 5 días, pon solo esos. Si faltó, réstalos.'),
                  _campoNum(_diario ? 'Pago por día' : 'Valor de cada día (sueldo ÷ 30)', _tarifa, prefijo: 'S/ '),
                  Row(children: [
                    Expanded(child: _campoNum('Más: horas extra / feriado', _extra, prefijo: 'S/ ')),
                    const SizedBox(width: 8),
                    Expanded(child: _campoNum('Menos: faltas / daños', _desc, prefijo: 'S/ ')),
                  ]),
                  if (_adelantos > 0)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Descontar sus adelantos (${_money(_adelantos)})'),
                      value: _descontarAdel,
                      onChanged: (v) => setState(() => _descontarAdel = v),
                    ),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Colors.green.shade50, borderRadius: BorderRadius.circular(10)),
                    child: Column(children: [
                      _lineaMonto('${_dias.text} día(s) × ${_money(_num(_tarifa))}', _num(_dias) * _num(_tarifa)),
                      if (_num(_extra) > 0) _lineaMonto('+ Extra', _num(_extra)),
                      if (_num(_desc) > 0) _lineaMonto('− Descuentos', -_num(_desc), rojo: true),
                      if (_adelDesc > 0) _lineaMonto('− Adelantos', -_adelDesc, rojo: true),
                      const Divider(),
                      _lineaMonto('TOTAL A PAGAR', _neto, fuerte: true),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: _nota, decoration: const InputDecoration(labelText: 'Observación (opcional)', border: OutlineInputBorder(), isDense: true)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Marcar esos días como asistidos'),
                    subtitle: const Text('Quedan en su hoja del mes como ya pagados.'),
                    value: _marcar,
                    onChanged: (v) => setState(() => _marcar = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('El dinero sale de la caja de hoy'),
                    subtitle: Text(_caja ? 'Se registra como gasto en la caja abierta.' : 'No toca la caja (ya se pagó por otro medio).'),
                    value: _caja,
                    onChanged: (v) => setState(() => _caja = v),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final f = await _foto(context);
                      if (f != null) setState(() => _foto_ = f);
                    },
                    icon: Icon(_foto_ == null ? Icons.photo_camera : Icons.check_circle, color: _foto_ == null ? null : Colors.green),
                    label: Text(_foto_ == null ? 'Foto del trabajador recibiendo el pago' : 'Foto lista · tocar para cambiar'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final f = await _pedirFirma(context, titulo: 'Firma de recibo', detalle: '${_nombreDe(t)} recibe ${_money(_neto)} por el pago del ${_fechaCorta(_desde)} al ${_fechaCorta(_hasta)}.');
                      if (f != null) setState(() => _firma = f);
                    },
                    icon: Icon(_firma == null ? Icons.draw : Icons.check_circle, color: _firma == null ? null : Colors.green),
                    label: Text(_firma == null ? 'Firma del trabajador' : 'Firmado · tocar para cambiar'),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    onPressed: (_enviando || _neto <= 0) ? null : _pagar,
                    icon: const Icon(Icons.payments),
                    label: Text(_enviando ? 'Guardando…' : 'Pagar ${_money(_neto)}'),
                  ),
                ]),
        ),
      ),
    );
  }
}


// ===========================================================================
// PAGAR EL MES PASO A PASO (planilla): ingreso, feriados, horas extra,
// bonos/descuentos y boleta con AFP/ONP y EsSalud
// ===========================================================================
class _LiquidarMesPage extends StatefulWidget {
  const _LiquidarMesPage({required this.api, required this.t});
  final _Api api;
  final Map<String, dynamic> t;
  @override
  State<_LiquidarMesPage> createState() => _LiquidarMesPageState();
}

class _LiquidarMesPageState extends State<_LiquidarMesPage> {
  late String _mes;
  late Map<String, dynamic> _t = Map<String, dynamic>.from(widget.t);
  Map<String, Map<String, dynamic>> _dias = {};
  List<Map<String, dynamic>> _feriados = [];
  List<Map<String, dynamic>> _he = [];
  List<Map<String, dynamic>> _conceptos = [];
  Map<String, dynamic> _resumen = {};
  Map<String, dynamic>? _boleta;
  bool _cargando = true;
  String? _error;

  int get _id => (_t['id'] as num).toInt();

  @override
  void initState() {
    super.initState();
    final h = DateTime.now();
    _mes = DateFormat('yyyy-MM').format(DateTime(h.year, h.month - 1, 1));
    _cargar();
  }

  void _mover(int d) {
    final f = DateTime.parse('$_mes-01');
    _mes = DateFormat('yyyy-MM').format(DateTime(f.year, f.month + d, 1));
    _cargar();
  }

  String get _ultimoDia {
    final f = DateTime.parse('$_mes-01');
    return DateFormat('yyyy-MM-dd').format(DateTime(f.year, f.month + 1, 0));
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final anio = int.parse(_mes.substring(0, 4));
      final r = await Future.wait([
        widget.api.get('/rrhh/asistencia/trabajador/$_id', {'periodo': _mes}),
        widget.api.get('/rrhh/feriados', {'anio': anio}),
        widget.api.get('/rrhh/horas-extra', {'trabajadorId': _id, 'periodo': _mes}),
        widget.api.get('/rrhh/historial', {'trabajadorId': _id, 'periodo': _mes}),
        widget.api.get('/rrhh/trabajadores/$_id'),
        widget.api.get('/rrhh/boletas', {'periodo': _mes}),
      ]);
      final a = _mapa(r[0]);
      _dias = {for (final d in _lista(a['dias'])) d['fecha'].toString().substring(0, 10): d};
      _resumen = _mapa(a['resumen']);
      _feriados = _lista(_mapa(r[1])['items']).where((f) => f['fecha'].toString().startsWith(_mes)).toList();
      _he = _lista(r[2]).where((h) => h['estado'] != 'ANULADA').toList();
      _conceptos = _lista(_mapa(r[3])['pagos']).where((p) => (p['tipo'] == 'BONO' || p['tipo'] == 'DESCUENTO') && p['estado'] != 'ANULADO').toList();
      _t = _mapa(_mapa(r[4])['trabajador']);
      _boleta = _lista(r[5]).where((b) => b['trabajadorId'] == _id && b['estado'] != 'ANULADA' && b['tipo'] == 'SUELDO').cast<Map<String, dynamic>?>().firstWhere((_) => true, orElse: () => null);
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _corregirIngreso() async {
    final f = await _pickFecha(context, inicial: '$_mes-01');
    if (f == null) return;
    try {
      await widget.api.put('/rrhh/trabajadores/$_id', {'fechaIngreso': f});
      _aviso(context, 'Fecha de ingreso corregida');
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _trabajoFeriado(String fecha, bool trabajo) async {
    try {
      await widget.api.post('/rrhh/asistencia/manual', {'trabajadorId': _id, 'estado': trabajo ? 'PRESENTE' : 'FERIADO', 'fecha': fecha, 'dias': 1, 'usuarioId': widget.api.usuarioId});
      _cargar();
    } catch (e) {
      if (mounted) _aviso(context, e.toString(), error: true);
    }
  }

  Future<void> _agregarHE() async {
    final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (_) => _HoraExtraSheet(api: widget.api, trabajador: _t, fechaInicial: _ultimoDia));
    if (ok == true) _cargar();
  }

  Future<void> _concepto(String tipo) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PagoSheet(api: widget.api, trabajador: _t, tipoInicial: tipo, periodo: _mes),
    );
    if (ok == true) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final mesNombre = _mesTexto(_mes);
    final ing = _t['fechaIngreso']?.toString().substring(0, 10) ?? '';
    final ingresoTarde = ing.compareTo('$_mes-01') > 0;
    final faltas = (_resumen['faltas'] as num?) ?? 0;
    final totalHE = _he.fold<double>(0, (a, h) => a + ((h['monto'] as num?) ?? 0).toDouble());
    final mesNoTermino = _t['estado'] != 'CESADO' && _mes.compareTo(DateFormat('yyyy-MM').format(DateTime.now())) >= 0;
    return Scaffold(
      appBar: AppBar(title: Text('Pagar ${_t['nombres']}')),
      body: _cargando
          ? _esperaW()
          : _error != null
              ? _errorBox(_error!, _cargar)
              : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 40), children: [
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => _mover(-1)),
                    Text(mesNombre.toUpperCase(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => _mover(1)),
                  ]),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.teal.shade50, borderRadius: BorderRadius.circular(10)),
                    child: Text('Sueldo ${_money(_t['sueldoMensual'] as num?)} al mes. Sigue los pasos de arriba hacia abajo y al final toca "Calcular y pagar". El sistema suma el sueldo, el feriado trabajado y las horas extra, y resta AFP/ONP y los adelantos. EsSalud lo paga la empresa.', style: const TextStyle(fontSize: 12)),
                  ),
                  _seccion('1. ¿Desde cuándo trabaja?', icono: Icons.event, children: [
                    Text('Fecha de ingreso en el sistema: ${_fechaCorta(ing)}'),
                    if (ingresoTarde)
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: Colors.amber.shade50, borderRadius: BorderRadius.circular(8)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Figura que empezó después de que empieza $mesNombre, por eso se le contarían pocos días. Si ya trabajaba desde antes, corrígelo.', style: const TextStyle(fontSize: 12)),
                          TextButton.icon(onPressed: _corregirIngreso, icon: const Icon(Icons.edit_calendar), label: const Text('Corregir la fecha de ingreso')),
                        ]),
                      )
                    else
                      const Text('Correcto: se le paga el mes completo.', style: TextStyle(fontSize: 12, color: Colors.green)),
                  ]),
                  _seccion('2. Faltas del mes', icono: Icons.event_busy, children: [
                    Text(faltas == 0 ? 'Sin faltas: cobra los 30 días completos.' : '$faltas falta(s): se descuentan de su sueldo.', style: TextStyle(color: faltas == 0 ? Colors.green : Colors.red)),
                    const Text('Si faltó algún día, márcalo en su "Hoja del mes".', style: TextStyle(fontSize: 12, color: Colors.black54)),
                  ]),
                  _seccion('3. Feriados trabajados', icono: Icons.celebration, children: [
                    if (_feriados.isEmpty) const Text('Este mes no tiene feriados.'),
                    for (final f in _feriados)
                      Builder(builder: (_) {
                        final fe = f['fecha'].toString().substring(0, 10);
                        final est = _dias[fe]?['estado'];
                        final trabajo = est == 'PRESENTE' || est == 'TARDANZA';
                        return SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('${f['nombre']} (${_fechaCorta(fe)})'),
                          subtitle: Text(trabajo ? 'Trabajó ese día: se le paga un extra' : 'No trabajó: el feriado igual se paga'),
                          value: trabajo,
                          onChanged: (v) => _trabajoFeriado(fe, v),
                        );
                      }),
                    const Text('Prende el interruptor solo si trabajó ese feriado.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                  ]),
                  _seccion('4. Horas extra', icono: Icons.more_time, children: [
                    if (_he.isEmpty) const Text('No hay horas extra anotadas en este mes.'),
                    for (final h in _he)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${_fechaCorta(h['fecha'])} · ${h['horas']} h · ${_money(h['monto'] as num?)}'),
                        trailing: h['pagada'] == true ? const Icon(Icons.check_circle, color: Colors.green, size: 18) : IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (!await _confirmar(context, 'Quitar horas extra', '¿Quitar estas horas extra?')) return;
                            await widget.api.post('/rrhh/horas-extra/${h['id']}/anular', {});
                            _cargar();
                          },
                        ),
                      ),
                    if (_he.isNotEmpty) Text('Total horas extra: ${_money(totalHE)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    FilledButton.tonalIcon(onPressed: _agregarHE, icon: const Icon(Icons.add), label: const Text('Agregar horas extra')),
                    const Text('Pon cuántas horas y el sistema calcula el pago; puedes cambiar el monto. Si ya sabes el total (ej. S/ 200), escribe las horas y cambia el monto final.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                  ]),
                  _seccion('5. Bonos o descuentos (opcional)', icono: Icons.tune, children: [
                    for (final c in _conceptos)
                      ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('${c['tipo'] == 'BONO' ? '+' : '−'} ${_money(c['monto'] as num?)}'), subtitle: Text('${c['concepto'] ?? ''}')),
                    Wrap(spacing: 8, children: [
                      OutlinedButton.icon(onPressed: () => _concepto('BONO'), icon: const Icon(Icons.add_circle_outline, size: 18), label: const Text('Agregar bono')),
                      OutlinedButton.icon(onPressed: () => _concepto('DESCUENTO'), icon: const Icon(Icons.remove_circle_outline, size: 18), label: const Text('Agregar descuento')),
                    ]),
                  ]),
                  const SizedBox(height: 12),
                  if (_boleta != null)
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(10)),
                      child: Text('Ya existe una boleta de $mesNombre por ${_money(_boleta!['neto'] as num?)} (${_boleta!['pagoId'] != null ? 'pagada' : 'sin pagar'}). Si quieres cambiarla, anúlala primero en Planilla.', style: const TextStyle(fontSize: 12)),
                    ),
                  if (mesNoTermino)
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.orange.shade300)),
                      child: Text('⏳ $mesNombre todavía no termina. En planilla el sueldo se paga cuando el mes ya cumplió. Usa las flechas de arriba para ir al mes anterior (por ejemplo octubre). Para dar plata antes, usa "Dar adelanto".', style: const TextStyle(fontSize: 13)),
                    ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), backgroundColor: Colors.teal.shade700),
                    onPressed: mesNoTermino ? null : () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _CalculoBoletaPage(api: widget.api, t: _t, periodo: _mes)));
                      _cargar();
                    },
                    icon: const Icon(Icons.calculate),
                    label: Text('Calcular y pagar $mesNombre'),
                  ),
                ]),
    );
  }
}
