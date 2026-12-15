import 'dart:async';
import 'dart:convert';

import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/medio_desembolso.dart';
import 'package:casa_empenio_pe/presentation/app/utils/monto_utils.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'package:casa_empenio_pe/presentation/app/widgets/selector_medio_pago.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';

/// Cómo salió el dinero de cada préstamo (efectivo, Yape, Plin, depósito) y su captura de evidencia.
/// Se usa en los reportes (icono), al registrar el préstamo (se pide la captura) y al corregir el medio.
final Dio _dioDes = crearDio(BaseOptions(
  baseUrl: endPointPrincipal,
  connectTimeout: const Duration(seconds: 30),
  receiveTimeout: const Duration(minutes: 30),
  sendTimeout: const Duration(minutes: 30),
));

dynamic _cuerpo(Response r) {
  dynamic d = r.data;
  if (d is String) {
    try {
      d = jsonDecode(d);
    } catch (_) {}
  }
  if (d is Map && d.containsKey('body')) return d['body'];
  return d;
}

class InfoDesembolso {
  InfoDesembolso(this.medio, this.banco, this.evidencias, [this.partes]);
  final String medio;
  final String? banco;
  int evidencias;
  /// Entrega mixta: cada parte (medio, banco, monto)
  final List<Map<String, dynamic>>? partes;

  bool get esEfectivo => medio == 'EFECTIVO';
  bool get esMixto => medio == 'MIXTO';
  String _nombreMedio(String m, String? b) {
    switch (m) {
      case 'DEPOSITO':
        return (b ?? '').trim().isEmpty ? 'Depósito' : 'Depósito $b';
      case 'YAPE':
        return 'Yape';
      case 'PLIN':
        return 'Plin';
      case 'OTRO':
        return 'Otro medio';
      default:
        return 'Efectivo';
    }
  }

  String get texto {
    if (esMixto) {
      return 'Entrega mixta: ${(partes ?? const []).map((p) => '${_nombreMedio('${p['medioPago']}', p['banco'] as String?)} ${textoMonto(num.tryParse('${p['monto']}') ?? 0)}').join(' + ')}';
    }
    switch (medio) {
      case 'DEPOSITO':
        return (banco ?? '').trim().isEmpty ? 'Depósito' : 'Depósito · $banco';
      case 'YAPE':
        return 'Yape';
      case 'PLIN':
        return 'Plin';
      case 'OTRO':
        return 'Otro medio';
      default:
        return 'Efectivo';
    }
  }

  IconData get icono => esMixto
      ? Icons.call_split
      : (medio == 'DEPOSITO' ? Icons.account_balance : Icons.smartphone);
  Color get color => esMixto
      ? Colors.deepOrange
      : (medio == 'DEPOSITO'
          ? Colors.blue
          : (medio == 'YAPE' ? Colors.purple : Colors.teal));
}

/// Pide al servidor los medios de varios préstamos juntos (un solo viaje) y los guarda para no repetir la consulta.
class MediosDesembolso {
  static final Map<int, InfoDesembolso> _cache = <int, InfoDesembolso>{};
  static final Map<int, Completer<InfoDesembolso?>> _pendientes =
      <int, Completer<InfoDesembolso?>>{};
  static Timer? _timer;

  static void olvidar(int codigo) => _cache.remove(codigo);

  static Future<InfoDesembolso?> obtener(int codigo) {
    final c = _cache[codigo];
    if (c != null) return Future.value(c);
    final ya = _pendientes[codigo];
    if (ya != null) return ya.future;
    final comp = Completer<InfoDesembolso?>();
    _pendientes[codigo] = comp;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 60), _enviar);
    return comp.future;
  }

  static Future<void> _enviar() async {
    final lote = Map<int, Completer<InfoDesembolso?>>.from(_pendientes);
    _pendientes.clear();
    if (lote.isEmpty) return;
    try {
      final r = await _dioDes.post('/prestamos/prestamos/medios-desembolso',
          data: {'codigos': lote.keys.toList()});
      final b = _cuerpo(r);
      for (final e in lote.entries) {
        final m = b is Map ? b['${e.key}'] : null;
        if (m is Map) {
          final i = InfoDesembolso('${m['medioPago'] ?? 'EFECTIVO'}',
              m['banco'] as String?, int.tryParse('${m['evidencias'] ?? 0}') ?? 0,
              m['partes'] is List ? (m['partes'] as List).whereType<Map>().map((x) => Map<String, dynamic>.from(x)).toList() : null);
          _cache[e.key] = i;
          e.value.complete(i);
        } else {
          e.value.complete(null);
        }
      }
    } catch (_) {
      for (final c in lote.values) {
        if (!c.isCompleted) c.complete(null);
      }
    }
  }
}

/// Sube la captura (Yape/Plin/depósito) como evidencia del préstamo. Devuelve true si se guardó.
Future<bool> subirCapturaDesembolso({
  required int prestamoId,
  required int userId,
  required String path,
  String? nombre,
}) async {
  try {
    final form = FormData.fromMap({
      'prestamoId': prestamoId,
      'usuarioId': userId,
      'archivo': await MultipartFile.fromFile(path, filename: nombre ?? path.split('/').last),
    });
    await _dioDes.post('/prestamos/prestamos/evidencia-desembolso', data: form);
    MediosDesembolso.olvidar(prestamoId);
    return true;
  } catch (_) {
    return false;
  }
}

Future<XFile?> _elegirCaptura(BuildContext context) async {
  final origen = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.photo_library_outlined),
          title: const Text('Elegir la captura de la galería'),
          onTap: () => Navigator.pop(ctx, ImageSource.gallery),
        ),
        ListTile(
          leading: const Icon(Icons.photo_camera_outlined),
          title: const Text('Tomar una foto'),
          onTap: () => Navigator.pop(ctx, ImageSource.camera),
        ),
      ]),
    ),
  );
  if (origen == null) return null;
  return ImagePicker().pickImage(source: origen);
}

/// En el paso 2 del préstamo: cómo se entrega + la captura que respalda Yape/Plin/depósito.
class SelectorMedioConCaptura extends StatefulWidget {
  const SelectorMedioConCaptura({super.key, this.montoTotal});

  /// Monto del préstamo (para comprobar que las partes de la entrega sumen lo mismo).
  final double Function()? montoTotal;

  @override
  State<SelectorMedioConCaptura> createState() => _SelectorMedioConCapturaState();
}

class _SelectorMedioConCapturaState extends State<SelectorMedioConCaptura> {
  @override
  Widget build(BuildContext context) {
    final pide = MedioDesembolso.medio != 'EFECTIVO';
    final enPartes = MedioDesembolso.partes != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!enPartes)
          SelectorMedioPago(
            pregunta: '¿Cómo le entregas el préstamo al cliente?',
            ayudaEfectivo: 'Sale efectivo de la caja y se descuenta del cuadre.',
            alCambiar: (medio, banco, completo) {
              final antes = MedioDesembolso.medio;
              MedioDesembolso.medio = medio;
              MedioDesembolso.banco = banco;
              MedioDesembolso.completo = completo;
              if ((antes == 'EFECTIVO') != (medio == 'EFECTIVO')) {
                if (medio == 'EFECTIVO') MedioDesembolso.capturaPath = null;
                if (mounted) setState(() {});
              }
            },
          ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Entregar en partes (ej.: efectivo + Yape)', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
          subtitle: const Text('Una parte en efectivo y otra por Yape, Plin o depósito', style: TextStyle(fontSize: 11)),
          value: enPartes,
          onChanged: (v) => setState(() {
            if (v) {
              MedioDesembolso.medio = 'EFECTIVO';
              MedioDesembolso.banco = null;
              MedioDesembolso.completo = true;
              MedioDesembolso.capturaPath = null;
              MedioDesembolso.partes = [ParteEntrega(medio: 'EFECTIVO'), ParteEntrega(medio: 'YAPE')];
            } else {
              MedioDesembolso.partes = null;
            }
          }),
        ),
        if (enPartes)
          EntregaEnPartes(
            partes: MedioDesembolso.partes!,
            total: widget.montoTotal ?? () => 0,
            conCaptura: true,
          ),
        if (!enPartes && pide) ...[
          const SizedBox(height: 8),
          Text(
            'Adjunta la captura del ${MedioDesembolso.medio == 'DEPOSITO' ? 'depósito' : MedioDesembolso.medio == 'YAPE' ? 'Yape' : 'pago'}: queda como evidencia de cómo se entregó.',
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            icon: Icon(MedioDesembolso.capturaPath == null
                ? Icons.add_photo_alternate_outlined
                : Icons.check_circle,
                color: MedioDesembolso.capturaPath == null ? null : Colors.green),
            label: Text(MedioDesembolso.capturaPath == null
                ? 'Adjuntar captura (obligatorio)'
                : 'Captura lista: ${MedioDesembolso.capturaPath!.split('/').last}'),
            onPressed: () async {
              final x = await _elegirCaptura(context);
              if (x != null && mounted) {
                setState(() => MedioDesembolso.capturaPath = x.path);
              }
            },
          ),
        ],
      ],
    );
  }
}

const _bancosEntrega = ['BCP', 'Interbank', 'BBVA', 'Scotiabank', 'Caja Huancayo', 'Banco de la Nación', 'Otro banco'];

/// Editor de las partes de una entrega: cada parte con su medio, monto, banco (si es depósito) y captura.
/// Muestra cuánto suman las partes y cuánto falta para llegar al monto del préstamo.
class EntregaEnPartes extends StatefulWidget {
  const EntregaEnPartes({super.key, required this.partes, required this.total, this.conCaptura = true});
  final List<ParteEntrega> partes;
  final double Function() total;
  final bool conCaptura;

  @override
  State<EntregaEnPartes> createState() => _EntregaEnPartesState();
}

class _EntregaEnPartesState extends State<EntregaEnPartes> {
  final Map<ParteEntrega, TextEditingController> _ctrl = {};

  TextEditingController _c(ParteEntrega p) => _ctrl.putIfAbsent(p, () => TextEditingController(text: p.montoTxt));

  @override
  void dispose() {
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  double get _suma => widget.partes.fold<double>(0, (a, p) => a + p.monto);

  @override
  Widget build(BuildContext context) {
    final total = widget.total();
    final falta = ((total - _suma) * 100).round() / 100;
    final ok = total > 0 && falta.abs() < 0.005;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(border: Border.all(color: ok ? Colors.green : Colors.orange), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < widget.partes.length; i++) _fila(i, widget.partes[i]),
        TextButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Agregar otra parte'),
          onPressed: widget.partes.length >= 6
              ? null
              : () => setState(() {
                    final nueva = ParteEntrega(medio: 'YAPE', montoTxt: falta > 0 ? falta.toStringAsFixed(2) : '');
                    widget.partes.add(nueva);
                  }),
        ),
        Text(
          total <= 0
              ? 'Escribe primero el monto del préstamo.'
              : ok
                  ? 'Suma ${textoMonto(_suma)} = monto del préstamo ✔'
                  : 'Suma ${textoMonto(_suma)} de ${textoMonto(total)}: ${falta > 0 ? 'faltan' : 'sobran'} ${textoMonto(falta.abs())}',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: ok ? Colors.green.shade800 : Colors.deepOrange),
        ),
        if (widget.partes.any((p) => p.medio == 'EFECTIVO'))
          Text(
            'Solo la parte en efectivo (${textoMonto(widget.partes.where((p) => p.medio == 'EFECTIVO').fold<double>(0, (a, p) => a + p.monto))}) sale del efectivo de la caja.',
            style: const TextStyle(fontSize: 11),
          ),
      ]),
    );
  }

  Widget _fila(int i, ParteEntrega p) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            flex: 5,
            child: DropdownButtonFormField<String>(
              value: p.medio,
              isExpanded: true,
              decoration: InputDecoration(labelText: 'Parte ${i + 1}', isDense: true),
              items: const [
                DropdownMenuItem(value: 'EFECTIVO', child: Text('Efectivo')),
                DropdownMenuItem(value: 'YAPE', child: Text('Yape')),
                DropdownMenuItem(value: 'PLIN', child: Text('Plin')),
                DropdownMenuItem(value: 'DEPOSITO', child: Text('Depósito')),
                DropdownMenuItem(value: 'OTRO', child: Text('Otro medio')),
              ],
              onChanged: (v) => setState(() {
                p.medio = v ?? 'EFECTIVO';
                if (p.medio != 'DEPOSITO') p.banco = null;
                if (p.medio == 'EFECTIVO') p.capturaPath = null;
              }),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: TextField(
              controller: _c(p),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: const [MontoFormatter()],
              decoration: const InputDecoration(labelText: 'Monto S/', isDense: true),
              onChanged: (v) => setState(() => p.montoTxt = v),
            ),
          ),
          if (widget.partes.length > 2)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              onPressed: () => setState(() {
                _ctrl.remove(p)?.dispose();
                widget.partes.remove(p);
              }),
            ),
        ]),
        if (p.medio == 'DEPOSITO')
          DropdownButtonFormField<String>(
            value: p.banco,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Banco del depósito', isDense: true),
            items: _bancosEntrega.map((b) => DropdownMenuItem(value: b, child: Text(b))).toList(),
            onChanged: (v) => setState(() => p.banco = v),
          ),
        if (widget.conCaptura && p.medio != 'EFECTIVO')
          OutlinedButton.icon(
            icon: Icon(p.capturaPath == null ? Icons.add_photo_alternate_outlined : Icons.check_circle, color: p.capturaPath == null ? null : Colors.green),
            label: Text(p.capturaPath == null ? 'Captura de esta parte (obligatoria)' : 'Captura lista: ${p.capturaPath!.split('/').last}', overflow: TextOverflow.ellipsis),
            onPressed: () async {
              final x = await _elegirCaptura(context);
              if (x != null && mounted) setState(() => p.capturaPath = x.path);
            },
          ),
      ]),
    );
  }
}

/// Icono para las listas de préstamos y reportes: Yape / Plin / depósito. Al tocarlo se ve el detalle y las capturas.
/// En efectivo no se muestra nada. Si falta la captura, lleva un punto naranja.
class IconoMedioDesembolso extends StatelessWidget {
  const IconoMedioDesembolso({super.key, required this.prestamoCodigo});
  final int prestamoCodigo;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<InfoDesembolso?>(
      future: MediosDesembolso.obtener(prestamoCodigo),
      builder: (context, snap) {
        final i = snap.data;
        if (i == null || i.esEfectivo) return const SizedBox.shrink();
        return InkWell(
          onTap: () => mostrarDetalleDesembolso(context, prestamoCodigo, i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Stack(clipBehavior: Clip.none, children: [
              Icon(i.icono, color: i.color, size: 24),
              if (i.evidencias == 0)
                const Positioned(
                  right: -2,
                  top: -2,
                  child: Icon(Icons.circle, color: Colors.orange, size: 9),
                ),
            ]),
          ),
        );
      },
    );
  }
}

Future<void> mostrarDetalleDesembolso(
    BuildContext context, int prestamoCodigo, InfoDesembolso info) async {
  final userId = context.read<Preferences>().token?.id ?? 0;
  List<String> fotos = <String>[];
  var cargando = true;
  Future<void> cargar(StateSetter set) async {
    try {
      final r = await _dioDes.post('/prestamos/prestamos/evidencia-desembolso/listar',
          data: {'prestamoId': prestamoCodigo});
      final b = _cuerpo(r);
      fotos = b is List ? b.map((e) => '${e['archivo']}').toList() : <String>[];
      info.evidencias = fotos.length;
    } catch (_) {}
    cargando = false;
    set(() {});
  }

  var iniciado = false;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      if (!iniciado) {
        iniciado = true;
        cargar(set);
      }
      return AlertDialog(
        title: Text('Préstamo N° ${prestamoCodigo.toString().padLeft(6, '0')}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(info.icono, color: info.color),
                const SizedBox(width: 8),
                Text('Entregado por ${info.texto}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: 10),
              if (cargando)
                const Center(child: CircularProgressIndicator())
              else if (fotos.isEmpty)
                const Text('Todavía no tiene captura de evidencia.',
                    style: TextStyle(color: Colors.orange))
              else
                for (final f in fotos)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Image.network('$endPointPrincipal/$f',
                        errorBuilder: (_, __, ___) =>
                            const Text('No se pudo mostrar la imagen')),
                  ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Agregar captura'),
            onPressed: () async {
              final x = await _elegirCaptura(ctx);
              if (x == null) return;
              cargando = true;
              set(() {});
              final ok = await subirCapturaDesembolso(
                  prestamoId: prestamoCodigo, userId: userId, path: x.path, nombre: x.name);
              if (!ok && ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('No se pudo subir la captura. Intenta de nuevo.')));
              }
              await cargar(set);
            },
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
        ],
      );
    }),
  );
}
