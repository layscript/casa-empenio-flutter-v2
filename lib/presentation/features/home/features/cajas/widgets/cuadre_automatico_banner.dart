import 'dart:async';
import 'dart:convert';

import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Aviso de la revisión automática de caja: el servidor cruza pagos, ventas y movimientos cada 5 minutos,
/// corrige solo lo seguro y marca lo que necesita una decisión. Si no se puede consultar, no muestra nada.
class CuadreAutomaticoBanner extends StatefulWidget {
  const CuadreAutomaticoBanner({super.key});

  @override
  State<CuadreAutomaticoBanner> createState() => _CuadreAutomaticoBannerState();
}

class _CuadreAutomaticoBannerState extends State<CuadreAutomaticoBanner> {
  final Dio _dio = crearDio(
    BaseOptions(
      baseUrl: endPointPrincipal,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
    ),
  );
  Map<String, dynamic>? _datos;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _cargar();
    _timer = Timer.periodic(const Duration(minutes: 2), (_) => _cargar());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      final sucursalId = context.read<Preferences>().token?.sucursal?.id ?? 1;
      final r = await _dio.get<dynamic>('/operacion/cuadre',
          queryParameters: {'sucursalId': sucursalId});
      dynamic d = r.data;
      if (d is String) d = jsonDecode(d);
      final body = d is Map ? d['body'] : null;
      if (mounted && body is Map) {
        setState(() => _datos = Map<String, dynamic>.from(body));
      }
    } catch (_) {
      // sin conexión o servidor antiguo: el aviso simplemente no se muestra
    }
  }

  String _hace(dynamic iso) {
    final f = DateTime.tryParse('$iso')?.toLocal();
    if (f == null) return '';
    final m = DateTime.now().difference(f).inMinutes;
    if (m < 1) return 'hace un momento';
    if (m < 60) return 'hace $m min';
    if (m < 1440) return 'hace ${m ~/ 60} h';
    return 'hace ${m ~/ 1440} días';
  }

  @override
  Widget build(BuildContext context) {
    final d = _datos;
    if (d == null) return const SizedBox.shrink();
    final alertas = (d['alertas'] as List?) ?? const [];
    final corregidos = (d['corregidos'] as List?) ?? const [];
    final ultima = d['ultimaRevision'];

    final hijos = <Widget>[];
    if (alertas.isEmpty) {
      hijos.add(_caja(
        color: Colors.green,
        icono: Icons.verified_outlined,
        titulo: 'Revisión automática: todo cuadra',
        detalle: ultima == null
            ? 'El sistema revisa tu caja cada 5 minutos.'
            : 'Última revisión ${_hace(ultima)}. El sistema revisa tu caja cada 5 minutos.',
      ));
    } else {
      for (final a in alertas) {
        hijos.add(_caja(
          color: Colors.deepOrange,
          icono: Icons.warning_amber_rounded,
          titulo: '${a['titulo']}',
          detalle: '${a['detalle']}',
        ));
      }
    }
    for (final c in corregidos) {
      hijos.add(_caja(
        color: Colors.blue,
        icono: Icons.auto_fix_high,
        titulo: '${c['titulo']}',
        detalle: '${c['detalle']} (${_hace(c['creadaAt'])})',
      ));
    }
    return Column(children: hijos);
  }

  Widget _caja({
    required MaterialColor color,
    required IconData icono,
    required String titulo,
    required String detalle,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color[50],
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 2),
                Text(detalle, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
