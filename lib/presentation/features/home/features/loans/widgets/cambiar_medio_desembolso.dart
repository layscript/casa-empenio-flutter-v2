import 'package:casa_empenio_pe/data/remoto/http_loans_repository.dart' show ultimoErrorPago;
import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/utils/desembolso_evidencia.dart';
import 'package:casa_empenio_pe/presentation/app/utils/medio_desembolso.dart';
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
  List<ParteEntrega>? partes;
  String? errorPartes;
  final repo = context.read<LoansRepository>();
  final userId = '${context.read<Preferences>().token?.id ?? 0}';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) => AlertDialog(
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
            if (partes == null)
              SelectorMedioPago(
                pregunta: '¿Cómo se lo entregaste al cliente?',
                ayudaEfectivo: 'Salió efectivo de la caja.',
                alCambiar: (m, b, c) {
                  medio = m;
                  banco = b;
                  completo = c;
                },
              ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Se entregó en partes (ej.: efectivo + Yape)', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
              value: partes != null,
              onChanged: (v) => set(() {
                errorPartes = null;
                partes = v ? [ParteEntrega(medio: 'EFECTIVO'), ParteEntrega(medio: 'YAPE')] : null;
              }),
            ),
            if (partes != null) EntregaEnPartes(partes: partes!, total: () => monto.toDouble(), conCaptura: false),
            if (errorPartes != null) Text(errorPartes!, style: const TextStyle(color: Colors.red, fontSize: 12)),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar')),
        ElevatedButton(
          onPressed: () {
            if (partes != null) {
              final e = (() {
                final sinCaptura = MedioDesembolso.partes;
                final prev = MedioDesembolso.partes;
                MedioDesembolso.partes = partes;
                final r = MedioDesembolso.errorPartes(monto.toDouble());
                MedioDesembolso.partes = prev ?? sinCaptura;
                return r;
              })();
              if (e != null) {
                set(() => errorPartes = e);
                return;
              }
              Navigator.pop(ctx, true);
              return;
            }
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
    )),
  );
  if (ok != true) return false;
  final hecho = await repo.cambiarMedioDesembolso(
      prestamoId: prestamoCodigo,
      userId: userId,
      medioPago: medio,
      banco: banco,
      partes: partes?.map((p) => p.toJson()).toList());
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(hecho
            ? (partes != null ? 'Listo: el préstamo salió en partes' : 'Listo: el préstamo salió por $medio')
            : (ultimoErrorPago ?? 'No se pudo cambiar'))));
  }
  if (hecho) {
    MediosDesembolso.olvidar(prestamoCodigo);
    // Si ahora fue Yape/Plin/depósito, se ofrece subir la captura como evidencia
    if ((partes != null || medio != 'EFECTIVO') && context.mounted) {
      await mostrarDetalleDesembolso(
          context, prestamoCodigo, partes != null ? InfoDesembolso('MIXTO', null, 0, partes!.map((p) => <String, dynamic>{'medioPago': p.medio, 'banco': p.banco, 'monto': p.monto}).toList()) : InfoDesembolso(medio, banco, 0));
    }
  }
  return hecho;
}
