import 'dart:convert';

import 'package:casa_empenio_pe/domain/domain.dart';

import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

/// Solo administrador: corrige la fecha de vencimiento de un préstamo abierto
/// (ej.: se pagaron 2 meses de interés por adelantado y la fecha quedó en 1). No mueve dinero; queda en Auditoría.
Future<bool?> corregirVencimiento(BuildContext context, {required int prestamoId, required DateTime? vencimientoActual}) async {
  final user = context.read<Preferences>().token;
  if (user == null || user.isAdmin != true) return null;
  final dio = crearDio(BaseOptions(baseUrl: endPointPrincipal, connectTimeout: const Duration(seconds: 30), receiveTimeout: const Duration(seconds: 60)));
  final motivo = TextEditingController(text: 'Adelanto de intereses: la fecha debía ser otra');
  var fecha = (vencimientoActual ?? DateTime.now()).add(const Duration(days: 31));
  String? error;
  var enviando = false;
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('Corregir fecha de vencimiento'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Ahora vence: ${vencimientoActual == null ? '-' : DateFormat('dd/MM/yyyy').format(vencimientoActual)}'),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.event),
              label: Text('Nuevo vencimiento: ${DateFormat('dd/MM/yyyy').format(fecha)}'),
              onPressed: () async {
                final d = await showDatePicker(
                  context: ctx,
                  initialDate: fecha.isAfter(DateTime.now()) ? fecha : DateTime.now().add(const Duration(days: 1)),
                  firstDate: DateTime.now().add(const Duration(days: 1)),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (d != null) set(() => fecha = d);
              },
            ),
            TextField(controller: motivo, decoration: const InputDecoration(labelText: 'Motivo')),
            const SizedBox(height: 6),
            const Text('No mueve dinero ni cambia los pagos. Queda registrado en Auditoría.', style: TextStyle(fontSize: 11)),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(error!, style: const TextStyle(color: Colors.red, fontSize: 12))),
          ]),
        ),
        actions: [
          TextButton(onPressed: enviando ? null : () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            onPressed: enviando
                ? null
                : () async {
                    set(() {
                      enviando = true;
                      error = null;
                    });
                    try {
                      await dio.post('/prestamos/prestamos/corregir-vencimiento', data: {
                        'prestamoId': prestamoId,
                        'usuarioId': user.id,
                        'fecha': DateFormat('yyyy-MM-dd').format(fecha),
                        'motivo': motivo.text.trim(),
                      });
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } catch (e) {
                      var msg = 'No se pudo corregir el vencimiento.';
                      if (e is DioException) {
                        try {
                          final d = e.response?.data;
                          final m = d is String ? jsonDecode(d) : d;
                          if (m is Map && m['message'] != null) msg = m['message'].toString();
                        } catch (_) {}
                      }
                      set(() {
                        enviando = false;
                        error = msg;
                      });
                    }
                  },
            child: Text(enviando ? 'Guardando…' : 'Corregir'),
          ),
        ],
      ),
    ),
  );
}
