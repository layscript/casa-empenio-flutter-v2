import 'package:casa_empenio_pe/data/remoto/http_loans_repository.dart' show ultimoErrorPago;
import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/utils/desembolso_evidencia.dart';
import 'package:casa_empenio_pe/presentation/app/widgets/selector_medio_pago.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Corrige CÓMO salió el dinero de un préstamo ya hecho (por ejemplo, se entregó por depósito y quedó como efectivo).
/// El préstamo y su monto no cambian: solo deja de descontar del efectivo de la caja si fue depósito, Yape o Plin.
/// Devuelve true si se cambió.
Future<bool> mostrarCambioMedioDesembolso(
  BuildContext context, {
  required int prestamoCodigo,
  required num monto,
}) async {
  var medio = 'EFECTIVO';
  String? banco;
  var completo = true;
  final repo = context.read<LoansRepository>();
  final userId = '${context.read<Preferences>().token?.id ?? 0}';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('¿Cómo salió el préstamo N° $prestamoCodigo?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Monto: S/ ${monto.toStringAsFixed(2)}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            const Text(
                'Si se lo depositaste, elige Depósito: el sistema deja de descontar ese dinero del efectivo de la caja. '
                'Si antes agregaste dinero a la caja para cuadrar, elimina ese aumento para que no se cuente dos veces.',
                style: TextStyle(fontSize: 12)),
            const SizedBox(height: 10),
            SelectorMedioPago(
              pregunta: '¿Cómo se lo entregaste al cliente?',
              ayudaEfectivo: 'Salió efectivo de la caja.',
              alCambiar: (m, b, c) {
                medio = m;
                banco = b;
                completo = c;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar')),
        ElevatedButton(
          onPressed: () {
            if (!completo) {
              ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Elige el banco del depósito')));
              return;
            }
            Navigator.pop(ctx, true);
          },
          child: const Text('Guardar'),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  final hecho = await repo.cambiarMedioDesembolso(
      prestamoId: prestamoCodigo, userId: userId, medioPago: medio, banco: banco);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(hecho
            ? 'Listo: el préstamo salió por $medio'
            : (ultimoErrorPago ?? 'No se pudo cambiar'))));
  }
  if (hecho) {
    MediosDesembolso.olvidar(prestamoCodigo);
    // Si ahora fue Yape/Plin/depósito, se ofrece subir la captura como evidencia
    if (medio != 'EFECTIVO' && context.mounted) {
      await mostrarDetalleDesembolso(
          context, prestamoCodigo, InfoDesembolso(medio, banco, 0));
    }
  }
  return hecho;
}
