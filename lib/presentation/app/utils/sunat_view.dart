import 'package:casa_empenio_pe/presentation/app/utils/monto_en_letras.dart';
import 'package:casa_empenio_pe/presentation/app/utils/monto_utils.dart';
import 'package:casa_empenio_pe/presentation/app/utils/monto_vista_previa.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'dart:convert';

import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/anular_comprobante.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

// ---------------------------------------------------------------------------
// Módulo "SUNAT": resumen del mes, comprobantes emitidos, recibidos (facturas,
// boletas y recibos por honorarios), lo que SUNAT tiene registrado (SIRE),
// emisión manual de boleta/factura y configuración (solo administrador).
// ---------------------------------------------------------------------------

Dio _dioSunat(BuildContext c) {
  final dio = crearDio(BaseOptions(
    baseUrl: endPointPrincipal,
    connectTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(seconds: 120),
  ));
  final u = c.read<Preferences>().token;
  if (u != null) {
    dio.options.headers['x-usuario-id'] = u.id.toString();
    dio.options.headers['x-usuario-nombre'] =
        Uri.encodeComponent('${u.nombre ?? ''} ${u.apellido ?? ''}'.trim());
  }
  return dio;
}

String _err(Object e) {
  if (e is DioException) {
    final data = e.response?.data;
    if (data is Map && data['message'] != null) {
      final m = data['message'];
      return m is List ? m.join(', ') : m.toString();
    }
    return e.message ?? 'Error de conexión';
  }
  return e.toString();
}

void _msg(BuildContext c, String t) {
  if (!c.mounted) return;
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));
}

dynamic _body(Response<dynamic> r) {
  final d = r.data;
  return d is Map ? d['body'] : d;
}

double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
String _soles(dynamic v) => 'S/ ${_num(v).toStringAsFixed(2)}';

String _periodoActual() {
  final n = DateTime.now().toUtc().subtract(const Duration(hours: 5));
  return '${n.year}-${n.month.toString().padLeft(2, '0')}';
}

String _periodoMover(String p, int d) {
  final a = int.parse(p.substring(0, 4));
  final m = int.parse(p.substring(5, 7));
  final t = a * 12 + (m - 1) + d;
  return '${t ~/ 12}-${(t % 12 + 1).toString().padLeft(2, '0')}';
}

const _meses = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto',
  'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'
];
String _nombrePeriodo(String p) =>
    '${_meses[int.parse(p.substring(5, 7)) - 1]} ${p.substring(0, 4)}';

String _fecha(dynamic f) {
  final s = '$f';
  if (s.length >= 10) {
    final d = DateTime.tryParse(s);
    if (d != null) {
      final l = d.toUtc().subtract(const Duration(hours: 5));
      return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}/${l.year}';
    }
    return s.substring(0, 10);
  }
  return s;
}

class SunatView extends StatelessWidget {
  const SunatView({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final admin = context.read<Preferences>().token?.isAdmin == true;
    final tabs = <Tab>[
      const Tab(icon: Icon(Icons.dashboard), text: 'Resumen'),
      const Tab(icon: Icon(Icons.north_east), text: 'Emitidos'),
      const Tab(icon: Icon(Icons.south_west), text: 'Recibidos'),
      const Tab(icon: Icon(Icons.cloud_download), text: 'Registro SUNAT'),
      const Tab(icon: Icon(Icons.receipt_long), text: 'Emitir'),
      if (admin) const Tab(icon: Icon(Icons.settings), text: 'Configuración'),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Column(children: [
        Container(
          color: Colors.blueGrey.shade50,
          child: TabBar(isScrollable: true, labelColor: Colors.black87, tabs: tabs),
        ),
        Expanded(
          child: TabBarView(children: [
            const _ResumenTab(),
            const _EmitidosTab(),
            const _RecibidosTab(),
            _SireTab(admin: admin),
            const _EmitirTab(),
            if (admin) const _ConfigTab(),
          ]),
        ),
      ]),
    );
  }
}

// Selector de mes reutilizable
class _Mes extends StatelessWidget {
  const _Mes({required this.periodo, required this.cambio});
  final String periodo;
  final ValueChanged<String> cambio;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      IconButton(
          icon: const Icon(Icons.chevron_left),
          onPressed: () => cambio(_periodoMover(periodo, -1))),
      Text(_nombrePeriodo(periodo),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      IconButton(
          icon: const Icon(Icons.chevron_right),
          onPressed: periodo == _periodoActual()
              ? null
              : () => cambio(_periodoMover(periodo, 1))),
    ]);
  }
}

// ===========================================================================
// Resumen
// ===========================================================================
class _ResumenTab extends StatefulWidget {
  const _ResumenTab();
  @override
  State<_ResumenTab> createState() => _ResumenTabState();
}

class _ResumenTabState extends State<_ResumenTab>
    with AutomaticKeepAliveClientMixin {
  String _p = _periodoActual();
  bool _cargando = true;
  String? _error;
  Map<String, dynamic>? _r;
  Map<String, dynamic>? _estado;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _cargar());
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final dio = _dioSunat(context);
      final r = await dio.get('/sunat/resumen', queryParameters: {'periodo': _p});
      final e = await dio.get('/sunat/estado');
      if (!mounted) return;
      setState(() {
        _r = Map<String, dynamic>.from(_body(r) as Map);
        _estado = Map<String, dynamic>.from(_body(e) as Map);
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _err(e);
        _cargando = false;
      });
    }
  }

  Widget _tarjeta(String titulo, IconData icono, Color color, List<Widget> filas) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icono, color: color),
            const SizedBox(width: 8),
            Text(titulo,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ]),
          const Divider(),
          ...filas,
        ]),
      ),
    );
  }

  Widget _fila(String t, Map<String, dynamic> m) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text('$t (${m['cantidad']})')),
          Text(_soles(m['total']), style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final r = _r;
    final est = _estado;
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        _Mes(periodo: _p, cambio: (v) { _p = v; _cargar(); }),
        if (_cargando) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        if (est != null && est['modo'] == 'beta')
          Card(
            color: Colors.orange.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'SUNAT está en modo PRUEBA: todavía no se emiten comprobantes reales desde el sistema.'
                '${(est['faltan'] as List).isNotEmpty ? '\nFalta configurar: ${(est['faltan'] as List).join(', ')}.' : '\nYa está todo cargado: un administrador puede activar Producción en Configuración.'}',
              ),
            ),
          ),
        if (est != null && est['certificado'] is Map && (est['certificado']['diasParaVencer'] ?? 999) < 60)
          Card(
            color: Colors.red.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('El certificado digital vence en ${est['certificado']['diasParaVencer']} días. Renuévalo en SUNAT.'),
            ),
          ),
        if (r != null) ...[
          _tarjeta('Emitidos por nosotros', Icons.north_east, Colors.green, [
            _fila('Boletas', Map<String, dynamic>.from(r['emitidos']['boletas'])),
            _fila('Facturas', Map<String, dynamic>.from(r['emitidos']['facturas'])),
            _fila('Notas de crédito', Map<String, dynamic>.from(r['emitidos']['notasCredito'])),
            const Divider(),
            Row(children: [
              const Expanded(child: Text('Total neto', style: TextStyle(fontWeight: FontWeight.bold))),
              Text(_soles(r['emitidos']['totalNeto']), style: const TextStyle(fontWeight: FontWeight.bold)),
            ]),
          ]),
          _tarjeta('Recibidos (compras y gastos)', Icons.south_west, Colors.blue, [
            _fila('Facturas', Map<String, dynamic>.from(r['recibidos']['facturas'])),
            _fila('Boletas', Map<String, dynamic>.from(r['recibidos']['boletas'])),
            _fila('Recibos por honorarios', Map<String, dynamic>.from(r['recibidos']['honorarios'])),
            const Divider(),
            Row(children: [
              const Expanded(child: Text('Total', style: TextStyle(fontWeight: FontWeight.bold))),
              Text(_soles(r['recibidos']['total']), style: const TextStyle(fontWeight: FontWeight.bold)),
            ]),
          ]),
          if ((r['avisos'] as List).isNotEmpty)
            _tarjeta('Para revisar', Icons.warning_amber, Colors.orange,
                [for (final a in r['avisos'] as List) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text('• $a'))]),
        ],
      ]),
    );
  }
}

// ===========================================================================
// Emitidos
// ===========================================================================
class _EmitidosTab extends StatefulWidget {
  const _EmitidosTab();
  @override
  State<_EmitidosTab> createState() => _EmitidosTabState();
}

class _EmitidosTabState extends State<_EmitidosTab>
    with AutomaticKeepAliveClientMixin {
  String _p = _periodoActual();
  String _filtro = 'TODOS';
  bool _cargando = true;
  String? _error;
  List<Map<String, dynamic>> _lista = [];

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _cargar());
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await _dioSunat(context).get('/sunat/emitidos', queryParameters: {'periodo': _p});
      final b = Map<String, dynamic>.from(_body(r) as Map);
      if (!mounted) return;
      setState(() {
        _lista = [for (final x in b['lista'] as List) Map<String, dynamic>.from(x as Map)];
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _err(e);
        _cargando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final vista = _filtro == 'TODOS' ? _lista : _lista.where((x) => x['tipo'] == _filtro).toList();
    return Column(children: [
      _Mes(periodo: _p, cambio: (v) { _p = v; _cargar(); }),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          for (final f in const ['TODOS', 'BOLETA', 'FACTURA', 'NOTA DE CREDITO'])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(f == 'NOTA DE CREDITO' ? 'NOTAS' : f),
                selected: _filtro == f,
                onSelected: (_) => setState(() => _filtro = f),
              ),
            ),
        ]),
      ),
      if (_cargando) const LinearProgressIndicator(),
      if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.red))),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _cargar,
          child: vista.isEmpty && !_cargando
              ? ListView(children: const [Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No hay comprobantes en este mes')))])
              : ListView.separated(
                  itemCount: vista.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final x = vista[i];
                    final pdf = x['pdf'];
                    return ListTile(
                      title: Text('${x['numero']}  ·  ${x['tipo']}'),
                      subtitle: Text('${_fecha(x['fecha'])} · ${(x['cliente'] ?? '').toString().isEmpty ? (x['documento'] ?? '') : x['cliente']}\n${x['detalle'] ?? ''}'),
                      isThreeLine: true,
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(_soles(x['total']), style: const TextStyle(fontWeight: FontWeight.bold)),
                        if (pdf != null)
                          IconButton(
                            icon: const Icon(Icons.picture_as_pdf, color: Colors.red),
                            onPressed: () => launchUrl(Uri.parse('$pdf'), mode: LaunchMode.externalApplication),
                          ),
                        // Anular (nota de crédito): toda boleta o factura emitida, de préstamo, venta o hecha a mano
                        if ((x['tipo'] == 'BOLETA' || x['tipo'] == 'FACTURA') && x['anulado'] != true && x['origen'] != null && x['origenId'] != null)
                          IconButton(
                            tooltip: 'Anular con nota de crédito',
                            icon: const Icon(Icons.do_not_touch_rounded, color: Colors.red),
                            onPressed: () async {
                              final nota = await confirmarYAnular(
                                context,
                                origen: '${x['origen']}',
                                id: int.tryParse('${x['origenId']}') ?? 0,
                                descripcion: 'la ${(x['tipo'] as String).toLowerCase()} ${x['numero']}',
                              );
                              if (nota != null) {
                                await _cargar();
                                launchUrl(Uri.parse(nota), mode: LaunchMode.externalApplication);
                              }
                            },
                          )
                        else if (x['anulado'] == true)
                          const Padding(
                            padding: EdgeInsets.only(left: 6),
                            child: Text('ANULADO', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 11)),
                          ),
                      ]),
                    );
                  },
                ),
        ),
      ),
    ]);
  }
}

// ===========================================================================
// Recibidos (registro manual)
// ===========================================================================
class _RecibidosTab extends StatefulWidget {
  const _RecibidosTab();
  @override
  State<_RecibidosTab> createState() => _RecibidosTabState();
}

class _RecibidosTabState extends State<_RecibidosTab>
    with AutomaticKeepAliveClientMixin {
  String _p = _periodoActual();
  bool _cargando = true;
  String? _error;
  List<Map<String, dynamic>> _lista = [];

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _cargar());
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await _dioSunat(context).get('/sunat/recibidos', queryParameters: {'periodo': _p});
      if (!mounted) return;
      setState(() {
        _lista = [for (final x in _body(r) as List) Map<String, dynamic>.from(x as Map)];
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _err(e);
        _cargando = false;
      });
    }
  }

  Future<void> _nuevo() async {
    final ok = await showDialog<bool>(context: context, builder: (_) => _RecibidoDialog(dio: _dioSunat(context)));
    if (ok == true) _cargar();
  }

  Future<void> _borrar(Map<String, dynamic> x) async {
    final sigue = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar'),
        content: Text('¿Eliminar ${x['tipo']} de ${x['proveedor']}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (sigue != true || !mounted) return;
    try {
      await _dioSunat(context).delete('/sunat/recibidos/${x['id']}');
      _cargar();
    } catch (e) {
      _msg(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final admin = context.read<Preferences>().token?.isAdmin == true;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _nuevo,
        icon: const Icon(Icons.add),
        label: const Text('Registrar'),
      ),
      body: Column(children: [
        _Mes(periodo: _p, cambio: (v) { _p = v; _cargar(); }),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text('Anota aquí las facturas, boletas y recibos por honorarios que te dieron (compras, servicios, pagos a trabajadores).', style: TextStyle(fontSize: 12)),
        ),
        if (_cargando) const LinearProgressIndicator(),
        if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _cargar,
            child: _lista.isEmpty && !_cargando
                ? ListView(children: const [Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No hay comprobantes recibidos este mes')))])
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 80),
                    itemCount: _lista.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final x = _lista[i];
                      final num = [x['serie'], x['numero']].where((e) => e != null && '$e'.isNotEmpty).join('-');
                      return ListTile(
                        title: Text('${x['tipo'] == 'RH' ? 'RECIBO POR HONORARIOS' : x['tipo']}  ${num.isEmpty ? '' : '· $num'}'),
                        subtitle: Text('${_fecha(x['fecha'])} · ${x['proveedor']}${x['documentoProveedor'] != null ? ' (${x['documentoProveedor']})' : ''}\n${x['descripcion'] ?? ''}'),
                        isThreeLine: true,
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(_soles(x['total']), style: const TextStyle(fontWeight: FontWeight.bold)),
                          if (admin) IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _borrar(x)),
                        ]),
                      );
                    },
                  ),
          ),
        ),
      ]),
    );
  }
}

class _RecibidoDialog extends StatefulWidget {
  const _RecibidoDialog({required this.dio});
  final Dio dio;
  @override
  State<_RecibidoDialog> createState() => _RecibidoDialogState();
}

class _RecibidoDialogState extends State<_RecibidoDialog> {
  String _tipo = 'FACTURA';
  DateTime _fecha = DateTime.now();
  final _serie = TextEditingController();
  final _numero = TextEditingController();
  final _doc = TextEditingController();
  final _prov = TextEditingController();
  final _desc = TextEditingController();
  final _total = TextEditingController();
  bool _guardando = false;

  Future<void> _guardar() async {
    setState(() => _guardando = true);
    try {
      await widget.dio.post('/sunat/recibidos', data: {
        'tipo': _tipo,
        'fecha': '${_fecha.year}-${_fecha.month.toString().padLeft(2, '0')}-${_fecha.day.toString().padLeft(2, '0')}',
        'serie': _serie.text,
        'numero': _numero.text,
        'documentoProveedor': _doc.text,
        'proveedor': _prov.text,
        'descripcion': _desc.text,
        'total': (parseMonto(_total.text) ?? 0).toString(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _guardando = false);
        _msg(context, _err(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Comprobante recibido'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            value: _tipo,
            decoration: const InputDecoration(labelText: 'Tipo'),
            items: const [
              DropdownMenuItem(value: 'FACTURA', child: Text('Factura')),
              DropdownMenuItem(value: 'BOLETA', child: Text('Boleta')),
              DropdownMenuItem(value: 'RH', child: Text('Recibo por honorarios')),
              DropdownMenuItem(value: 'OTRO', child: Text('Otro')),
            ],
            onChanged: (v) => setState(() => _tipo = v ?? 'FACTURA'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Fecha: ${_fecha.day.toString().padLeft(2, '0')}/${_fecha.month.toString().padLeft(2, '0')}/${_fecha.year}'),
            trailing: const Icon(Icons.calendar_today),
            onTap: () async {
              final d = await showDatePicker(context: context, initialDate: _fecha, firstDate: DateTime(2020), lastDate: DateTime.now());
              if (d != null) setState(() => _fecha = d);
            },
          ),
          Row(children: [
            Expanded(child: TextField(controller: _serie, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Serie'))),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: TextField(controller: _numero, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Número'))),
          ]),
          TextField(controller: _doc, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'RUC o DNI del proveedor')),
          TextField(controller: _prov, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Proveedor / quien emite')),
          TextField(controller: _desc, decoration: const InputDecoration(labelText: 'Detalle (opcional)')),
          TextField(controller: _total, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: const [MontoFormatter()], decoration: const InputDecoration(labelText: 'Total S/')),
          MontoVistaPrevia(controller: _total),
        ]),
      ),
      actions: [
        TextButton(onPressed: _guardando ? null : () => Navigator.pop(context, false), child: const Text('Cancelar')),
        ElevatedButton(onPressed: _guardando ? null : _guardar, child: Text(_guardando ? 'Guardando…' : 'Guardar')),
      ],
    );
  }
}

// ===========================================================================
// Registro SUNAT (SIRE): lo que SUNAT tiene de nuestras ventas y compras
// ===========================================================================
class _SireTab extends StatefulWidget {
  const _SireTab({required this.admin});
  final bool admin;
  @override
  State<_SireTab> createState() => _SireTabState();
}

class _SireTabState extends State<_SireTab> with AutomaticKeepAliveClientMixin {
  String _p = _periodoActual();
  String _libro = 'ventas';
  bool _cargando = false;
  bool _sync = false;
  String? _error;
  Map<String, dynamic>? _d;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _cargar());
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await _dioSunat(context).get('/sunat/sire', queryParameters: {'periodo': _p, 'libro': _libro});
      if (!mounted) return;
      setState(() {
        _d = Map<String, dynamic>.from(_body(r) as Map);
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _err(e);
        _cargando = false;
      });
    }
  }

  Future<void> _sincronizar() async {
    setState(() {
      _sync = true;
      _error = null;
    });
    try {
      final dio = _dioSunat(context);
      final libro = _libro;
      final periodo = _p;
      final r = await dio.post('/sunat/sire/sincronizar', data: {'periodo': periodo, 'libro': libro});
      final b = _body(r);
      // Si SUNAT todavía prepara el archivo, se espera preguntando cada pocos segundos (hasta 4 minutos)
      if (b is Map && b['pendiente'] == true) {
        for (int i = 0; i < 60 && mounted; i++) {
          await Future.delayed(const Duration(seconds: 4));
          final g = await dio.get('/sunat/sire', queryParameters: {'periodo': periodo, 'libro': libro});
          final d = Map<String, dynamic>.from(_body(g) as Map);
          final t = d['trabajo'];
          if (t is Map && t['estado'] == 'en curso') continue;
          if (t is Map && t['estado'] == 'error') throw Exception('${t['mensaje']}');
          break;
        }
      }
      if (!mounted) return;
      await _cargar();
      if (!mounted) return;
      final vacio = (_d?['cantidad'] ?? 0) == 0;
      _msg(context, vacio ? 'SUNAT no tiene comprobantes registrados en este mes' : 'Listo: datos traídos de SUNAT');
    } catch (e) {
      if (mounted) setState(() => _error = e is Exception && e is! DioException ? e.toString().replaceFirst('Exception: ', '') : _err(e));
    }
    if (mounted) setState(() => _sync = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final filas = (_d?['filas'] as List?) ?? [];
    return Column(children: [
      _Mes(periodo: _p, cambio: (v) { _p = v; _cargar(); }),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'ventas', label: Text('Lo que emitimos')),
            ButtonSegment(value: 'compras', label: Text('Lo que nos emitieron')),
          ],
          selected: {_libro},
          onSelectionChanged: (s) {
            _libro = s.first;
            _cargar();
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_d == null || _d!['sincronizadoAt'] == null
              ? 'Todavía no se trajo este mes desde SUNAT.'
              : (_d!['cantidad'] ?? 0) == 0
                  ? 'SUNAT no tiene comprobantes registrados en este mes.\nActualizado: ${_fecha(_d!['sincronizadoAt'])}'
                  : '${_d!['cantidad']} comprobantes · ${_soles(_d!['total'])}\nActualizado: ${_fecha(_d!['sincronizadoAt'])}',
              style: const TextStyle(fontSize: 13)),
          if (widget.admin)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _sync ? null : _sincronizar,
                  icon: _sync ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sync),
                  label: Text(_sync ? 'Pidiendo a SUNAT… (puede tardar unos minutos)' : 'Traer de SUNAT'),
                ),
              ),
            ),
        ]),
      ),
      if (_cargando) const LinearProgressIndicator(),
      if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.red))),
      Expanded(
        child: filas.isEmpty
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Sin datos. Un administrador puede traerlos de SUNAT (requiere las credenciales de SUNAT en Configuración).', textAlign: TextAlign.center)))
            : ListView.separated(
                itemCount: filas.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final f = Map<String, dynamic>.from(filas[i] as Map);
                  return ListTile(
                    dense: true,
                    title: Text('${const {'01': 'FACTURA', '03': 'BOLETA', '07': 'NOTA DE CRÉDITO', '08': 'NOTA DE DÉBITO'}[f['tipo']] ?? f['tipo'] ?? ''} ${f['serie'] ?? ''}-${f['numero'] ?? ''}'),
                    subtitle: Text('${f['fecha'] ?? ''} · ${f['nombre'] ?? ''} ${f['documento'] ?? ''}'),
                    trailing: Text(_soles(f['total']), style: const TextStyle(fontWeight: FontWeight.bold)),
                  );
                },
              ),
      ),
    ]);
  }
}

// ===========================================================================
// Emitir boleta / factura manual
// ===========================================================================
class _Concepto {
  final desc = TextEditingController();
  final cant = TextEditingController(text: '1');
  final precio = TextEditingController();
}

class _EmitirTab extends StatefulWidget {
  const _EmitirTab();
  @override
  State<_EmitirTab> createState() => _EmitirTabState();
}

class _EmitirTabState extends State<_EmitirTab> with AutomaticKeepAliveClientMixin {
  final _doc = TextEditingController();
  final _nombre = TextEditingController();
  final _dir = TextEditingController();
  final List<_Concepto> _items = [_Concepto()];
  bool _servicio = false;
  int _diasAtras = 0;
  bool _enviando = false;
  bool _buscando = false;
  String? _error;
  Map<String, dynamic>? _ultimo;

  @override
  bool get wantKeepAlive => true;

  double get _total => _items.fold(0.0, (s, i) => s + (double.tryParse(i.cant.text.replaceAll(',', '.')) ?? 0) * (parseMonto(i.precio.text) ?? 0));

  Future<void> _buscarCliente() async {
    final d = _doc.text.trim();
    if (d.length != 8 && d.length != 11) return;
    setState(() => _buscando = true);
    try {
      final r = await _dioSunat(context).get('/clientes/clientes/dni/$d/${context.read<Preferences>().token?.sucursal?.id ?? 1}?todas=1');
      final b = _body(r);
      if (b is Map && mounted) {
        setState(() {
          _nombre.text = '${b['nombres'] ?? ''} ${b['apellidos'] ?? ''}'.trim();
          if ((b['domicilio'] ?? '').toString().isNotEmpty) _dir.text = '${b['domicilio']}';
        });
      }
    } catch (_) {
      // si no existe, se escribe a mano
    }
    if (mounted) setState(() => _buscando = false);
  }

  /// Fecha de Lima (UTC-5) restando [dias], como AAAA-MM-DD
  String _fechaIso(int dias) {
    final d = DateTime.now().toUtc().subtract(Duration(hours: 5, days: dias));
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  /// Vista previa antes de emitir: se revisa todo y se puede volver a EDITAR. Una vez emitido ya no se corrige (solo se anula).
  Future<void> _confirmarYEmitir() async {
    final doc = _doc.text.trim();
    final esFactura = doc.length == 11;
    final total = _total;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(esFactura ? 'Revisa la factura antes de emitir' : 'Revisa la boleta antes de emitir'),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('Cliente: ${_nombre.text.trim().isEmpty ? '(sin nombre)' : _nombre.text.trim()}'),
            Text('Documento: ${doc.isEmpty ? '(sin documento)' : doc}'),
            if (_dir.text.trim().isNotEmpty) Text('Dirección: ${_dir.text.trim()}'),
            Text('Fecha: ${_fechaIso(_diasAtras)}'),
            const Divider(),
            for (final i in _items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text('${i.desc.text.trim()}\n   ${i.cant.text.trim()} x ${textoMonto(parseMonto(i.precio.text) ?? 0)}'),
              ),
            const Divider(),
            Text('TOTAL: ${textoMonto(total)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text(montoEnLetras(total), style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            const Text('¿Está seguro de emitir? Una vez emitido ya no se puede editar; solo se puede anular con nota de crédito.',
                style: TextStyle(color: Colors.red, fontSize: 12)),
          ]),
        ),
        actions: [
          TextButton.icon(onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.edit), label: const Text('Editar')),
          FilledButton.icon(onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.check), label: const Text('Sí, emitir')),
        ],
      ),
    );
    if (ok == true && mounted && !_enviando) await _emitir();
  }

  Future<void> _emitir() async {
    setState(() {
      _enviando = true;
      _error = null;
      _ultimo = null;
    });
    try {
      final user = context.read<Preferences>().token;
      final r = await _dioSunat(context).post('/sunat/emitir-manual', data: {
        'documento': _doc.text.trim(),
        'cliente': _nombre.text.trim(),
        'direccion': _dir.text.trim(),
        'servicio': _servicio,
        'fecha': _fechaIso(_diasAtras),
        'sucursalId': user?.sucursal?.id,
        'items': [
          for (final i in _items)
            {
              'descripcion': i.desc.text,
              'cantidad': double.tryParse(i.cant.text.replaceAll(',', '.')) ?? 0,
              'precioUnitario': (parseMonto(i.precio.text) ?? 0).toString(),
            }
        ],
      });
      if (!mounted) return;
      setState(() {
        _ultimo = Map<String, dynamic>.from(_body(r) as Map);
        _enviando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _err(e);
        _enviando = false;
      });
    }
  }

  void _limpiar() => setState(() {
        _doc.clear();
        _nombre.clear();
        _dir.clear();
        _items
          ..clear()
          ..add(_Concepto());
        _diasAtras = 0;
        _ultimo = null;
        _error = null;
      });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final esRuc = _doc.text.trim().length == 11;
    return ListView(padding: const EdgeInsets.all(12), children: [
      Text(esRuc ? 'Se emitirá una FACTURA (cliente con RUC)' : 'Se emitirá una BOLETA', style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      TextField(
        controller: _doc,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'DNI o RUC del cliente (vacío = clientes varios, hasta S/ 700)',
          suffixIcon: _buscando ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))) : IconButton(icon: const Icon(Icons.search), onPressed: _buscarCliente),
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _buscarCliente(),
      ),
      TextField(controller: _nombre, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Nombre o razón social')),
      if (esRuc) TextField(controller: _dir, decoration: const InputDecoration(labelText: 'Dirección (opcional)')),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Es un servicio (no un bien)'), value: _servicio, onChanged: (v) => setState(() => _servicio = v)),
      const SizedBox(height: 4),
      const Text('Fecha de emisión', style: TextStyle(fontWeight: FontWeight.w600)),
      Wrap(spacing: 8, children: [
        for (final e in const [(0, 'Hoy'), (1, 'Ayer'), (2, 'Anteayer')])
          ChoiceChip(
            label: Text('${e.$2} · ${_fechaIso(e.$1).split('-').reversed.join('/')}'),
            selected: _diasAtras == e.$1,
            onSelected: (_) => setState(() => _diasAtras = e.$1),
          ),
      ]),
      const Divider(),
      for (int k = 0; k < _items.length; k++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 4, child: TextField(controller: _items[k].desc, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Concepto'))),
            const SizedBox(width: 6),
            Expanded(child: TextField(controller: _items[k].cant, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Cant.'), onChanged: (_) => setState(() {}))),
            const SizedBox(width: 6),
            Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [TextField(controller: _items[k].precio, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: const [MontoFormatter()], decoration: const InputDecoration(labelText: 'Precio S/'), onChanged: (_) => setState(() {})), MontoVistaPrevia(controller: _items[k].precio)])),
            if (_items.length > 1) IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _items.removeAt(k))),
          ]),
        ),
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => setState(() => _items.add(_Concepto())), icon: const Icon(Icons.add), label: const Text('Agregar concepto'))),
      const Divider(),
      Text('Total: ${_soles(_total)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      // Así saldrá en la boleta: el monto en letras
      if (_total > 0) Text(montoEnLetras(_total), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
      if (_ultimo != null)
        Card(
          color: Colors.green.shade50,
          child: ListTile(
            leading: const Icon(Icons.check_circle, color: Colors.green),
            title: Text('${_ultimo!['numero']} · ${_ultimo!['estado']}'),
            subtitle: Text('${_ultimo!['mensaje'] ?? ''}'),
            trailing: IconButton(icon: const Icon(Icons.picture_as_pdf, color: Colors.red), onPressed: () => launchUrl(Uri.parse('${_ultimo!['pdf']}'), mode: LaunchMode.externalApplication)),
          ),
        ),
      Row(children: [
        Expanded(
          child: ElevatedButton.icon(
            onPressed: _enviando || _total <= 0 ? null : _confirmarYEmitir,
            icon: _enviando ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
            label: Text(_enviando ? 'Enviando a SUNAT…' : 'Emitir'),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton(onPressed: _enviando ? null : _limpiar, child: const Text('Limpiar')),
      ]),
    ]);
  }
}

// ===========================================================================
// Configuración (solo administrador)
// ===========================================================================
class _ConfigTab extends StatefulWidget {
  const _ConfigTab();
  @override
  State<_ConfigTab> createState() => _ConfigTabState();
}

class _ConfigTabState extends State<_ConfigTab> with AutomaticKeepAliveClientMixin {
  Map<String, dynamic>? _e;
  bool _cargando = true;
  bool _guardando = false;
  String? _error;
  String _modo = 'beta';
  String _boletaModo = 'individual';
  bool _exonerado = true;
  final _usuario = TextEditingController();
  final _clave = TextEditingController();
  final _pfxClave = TextEditingController();
  final _sireId = TextEditingController();
  final _sireSecret = TextEditingController();
  String? _pfxBase64;
  String? _pfxNombre;
  String? _resultadoPrueba;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _cargar());
  }

  Future<void> _cargar() async {
    try {
      final r = await _dioSunat(context).get('/sunat/estado');
      final b = Map<String, dynamic>.from(_body(r) as Map);
      if (!mounted) return;
      setState(() {
        _e = b;
        _modo = '${b['modo']}';
        _boletaModo = '${b['boletaModo']}';
        _exonerado = b['exonerado'] == true;
        _usuario.text = '${b['usuarioSol'] ?? ''}';
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _err(e);
        _cargando = false;
      });
    }
  }

  Future<void> _elegirPfx() async {
    final r = await FilePicker.platform.pickFiles(withData: true);
    final f = r?.files.single;
    if (f?.bytes == null) return;
    setState(() {
      _pfxBase64 = base64Encode(f!.bytes!);
      _pfxNombre = f.name;
    });
  }

  Future<void> _guardar() async {
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      final data = <String, dynamic>{
        'modo': _modo,
        'boletaModo': _boletaModo,
        'exonerado': _exonerado,
        'usuarioSol': _usuario.text.trim(),
      };
      if (_clave.text.isNotEmpty) data['claveSol'] = _clave.text;
      if (_pfxBase64 != null) {
        data['pfxBase64'] = _pfxBase64;
        data['pfxClave'] = _pfxClave.text;
      }
      if (_sireId.text.trim().isNotEmpty) data['sireClientId'] = _sireId.text.trim();
      if (_sireSecret.text.isNotEmpty) data['sireClientSecret'] = _sireSecret.text;
      await _dioSunat(context).post('/sunat/configuracion', data: data);
      _clave.clear();
      _sireSecret.clear();
      _pfxBase64 = null;
      _pfxNombre = null;
      _pfxClave.clear();
      await _cargar();
      _msg(context, 'Configuración guardada');
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    }
    if (mounted) setState(() => _guardando = false);
  }

  Future<void> _probar() async {
    setState(() => _resultadoPrueba = 'Probando con SUNAT… (puede tardar hasta 30 segundos)');
    _msg(context, 'Probando con SUNAT… espera unos segundos');
    String texto;
    try {
      final r = await _dioSunat(context).post('/sunat/probar');
      final b = Map<String, dynamic>.from(_body(r) as Map);
      texto = '${b['ok'] == true ? '✅ Funciona' : '❌ Falló'}: ${b['mensaje']}';
    } catch (e) {
      texto = '❌ ${_err(e)}';
    }
    if (!mounted) return;
    setState(() => _resultadoPrueba = texto);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Prueba con SUNAT'),
        content: Text(texto),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Aceptar'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_cargando) return const Center(child: CircularProgressIndicator());
    final e = _e;
    final cert = e?['certificado'];
    final faltan = (e?['faltan'] as List?) ?? [];
    return ListView(padding: const EdgeInsets.all(12), children: [
      if (e != null) Text('${e['empresa']['razonSocial']}\nRUC ${e['empresa']['ruc']}', style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Card(
        color: faltan.isEmpty ? Colors.green.shade50 : Colors.orange.shade50,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(faltan.isEmpty
              ? 'Todo cargado para emitir en producción.'
              : 'Falta para emitir en producción: ${faltan.join(', ')}.\n\nEn SUNAT (SOL Empresas): crea un usuario secundario con permiso de facturación electrónica y solicita gratis el Certificado Digital Tributario.'),
        ),
      ),
      DropdownButtonFormField<String>(
        value: _modo,
        decoration: const InputDecoration(labelText: 'Modo'),
        items: const [
          DropdownMenuItem(value: 'beta', child: Text('Prueba (sin valor tributario)')),
          DropdownMenuItem(value: 'produccion', child: Text('Producción (comprobantes reales)')),
        ],
        onChanged: (v) => setState(() => _modo = v ?? 'beta'),
      ),
      TextField(controller: _usuario, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Usuario SOL secundario')),
      TextField(controller: _clave, obscureText: true, decoration: const InputDecoration(labelText: 'Clave SOL (vacío = no cambiar)')),
      const SizedBox(height: 8),
      Text(cert == null ? 'Certificado digital: no cargado' : 'Certificado: ${cert['titular']} (vence en ${cert['diasParaVencer']} días)'),
      Row(children: [
        OutlinedButton.icon(onPressed: _elegirPfx, icon: const Icon(Icons.attach_file), label: Text(_pfxNombre ?? 'Elegir archivo .pfx')),
      ]),
      if (_pfxBase64 != null) TextField(controller: _pfxClave, obscureText: true, decoration: const InputDecoration(labelText: 'Contraseña del certificado')),
      const Divider(height: 24),
      const Text('Consultas a SUNAT (SIRE) — opcional', style: TextStyle(fontWeight: FontWeight.bold)),
      Text(e?['sire']?['configurado'] == true ? 'Ya configurado' : 'No configurado. Se crea en SOL > Credenciales de API SUNAT.', style: const TextStyle(fontSize: 12)),
      TextField(controller: _sireId, decoration: const InputDecoration(labelText: 'Client ID (vacío = no cambiar)')),
      TextField(controller: _sireSecret, obscureText: true, decoration: const InputDecoration(labelText: 'Client Secret (vacío = no cambiar)')),
      const Divider(height: 24),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Operaciones exoneradas de IGV (Amazonía)'), subtitle: const Text('Confírmalo con tu contador'), value: _exonerado, onChanged: (v) => setState(() => _exonerado = v)),
      DropdownButtonFormField<String>(
        value: _boletaModo,
        decoration: const InputDecoration(labelText: 'Envío de boletas'),
        items: const [
          DropdownMenuItem(value: 'individual', child: Text('Una por una (inmediato)')),
          DropdownMenuItem(value: 'resumen', child: Text('Por resumen diario')),
        ],
        onChanged: (v) => setState(() => _boletaModo = v ?? 'individual'),
      ),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: ElevatedButton(onPressed: _guardando ? null : _guardar, child: Text(_guardando ? 'Guardando…' : 'Guardar'))),
        const SizedBox(width: 8),
        Expanded(child: OutlinedButton(onPressed: _probar, child: const Text('Probar con SUNAT'))),
      ]),
      if (_resultadoPrueba != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_resultadoPrueba!)),
    ]);
  }
}
