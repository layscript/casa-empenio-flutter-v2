import 'dart:async';
import 'dart:convert';

import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/medio_desembolso.dart';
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
  InfoDesembolso(this.medio, this.banco, this.evidencias);
  final String medio;
  final String? banco;
  int evidencias;

  bool get esEfectivo => medio == 'EFECTIVO';
  String get texto {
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

  IconData get icono =>
      medio == 'DEPOSITO' ? Icons.account_balance : Icons.smartphone;
  Color get color => medio == 'DEPOSITO'
      ? Colors.blue
      : (medio == 'YAPE' ? Colors.purple : Colors.teal);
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
              m['banco'] as String?, int.tryParse('${m['evidencias'] ?? 0}') ?? 0);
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
  const SelectorMedioConCaptura({super.key});

  @override
  State<SelectorMedioConCaptura> createState() => _SelectorMedioConCapturaState();
}

class _SelectorMedioConCapturaState extends State<SelectorMedioConCaptura> {
  @override
  Widget build(BuildContext context) {
    final pide = MedioDesembolso.medio != 'EFECTIVO';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
        if (pide) ...[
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
