import 'dart:convert';

import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Anular un comprobante electrónico (nota de crédito). Sirve para los tres orígenes:
/// intereses de un préstamo, una venta y una boleta/factura emitida a mano desde SUNAT.
/// Devuelve la dirección del PDF de la nota; si falla, lanza el motivo real (en palabras claras).
Future<String> anularComprobanteApi(
  BuildContext context, {
  required String origen, // PRESTAMO | VENTA | MANUAL
  required int id,
  String? motivo,
}) async {
  final dio = crearDio(BaseOptions(
    baseUrl: endPointPrincipal,
    connectTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(minutes: 3),
  ));
  final u = context.read<Preferences>().token;
  if (u != null) {
    dio.options.headers['x-usuario-id'] = u.id.toString();
    dio.options.headers['x-usuario-nombre'] = Uri.encodeComponent('${u.nombre ?? ''} ${u.apellido ?? ''}'.trim());
  }
  late final String path;
  late final Map<String, dynamic> data;
  switch (origen) {
    case 'PRESTAMO':
      path = '/facturacion/facturacion/nota/empenio';
      data = {'prestamoId': id.toString()};
      break;
    case 'VENTA':
      path = '/facturacion/facturacion/nota/venta';
      data = {'ventaId': id.toString()};
      break;
    default:
      path = '/sunat/anular-manual';
      data = {'id': id, 'motivo': motivo ?? ''};
  }
  try {
    final r = await dio.post(path, data: data);
    dynamic d = r.data;
    if (d is String) d = jsonDecode(d);
    final b = d is Map ? d['body'] : null;
    final pdf = b is Map ? '${b['pdf'] ?? ''}' : '';
    if (pdf.isEmpty) throw 'La nota se emitió pero no se recibió el archivo. Búscala en SUNAT → Emitidos.';
    return pdf;
  } on DioException catch (e) {
    dynamic d = e.response?.data;
    if (d is String) {
      try {
        d = jsonDecode(d);
      } catch (_) {}
    }
    if (d is Map && d['message'] != null) {
      final m = d['message'];
      throw m is List ? m.join(', ') : '$m';
    }
    throw 'No se pudo anular. Revisa la conexión e intenta de nuevo.';
  }
}

/// Pide confirmación y anula. Devuelve la dirección del PDF de la nota, o null si cancelaron o falló (ya avisó).
Future<String?> confirmarYAnular(
  BuildContext context, {
  required String origen,
  required int id,
  required String descripcion,
}) async {
  final motivo = TextEditingController(text: 'Se emitió por error');
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Anular comprobante'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Se emitirá una NOTA DE CRÉDITO que anula $descripcion. Esto lo informa a SUNAT y no se puede deshacer.', style: const TextStyle(fontSize: 13)),
        if (origen == 'MANUAL') TextField(controller: motivo, maxLength: 150, decoration: const InputDecoration(labelText: 'Motivo')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Anular')),
      ],
    ),
  );
  final m = motivo.text.trim();
  motivo.dispose();
  if (ok != true || !context.mounted) return null;
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text('Anulando el comprobante en SUNAT…'), duration: Duration(minutes: 2)));
  try {
    final pdf = await anularComprobanteApi(context, origen: origen, id: id, motivo: m);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Comprobante anulado: nota de crédito emitida')));
    return pdf;
  } catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$e'), duration: const Duration(seconds: 8)));
    return null;
  }
}
