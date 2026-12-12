import 'dart:convert';

import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Acuerdo de pago en partes: el cliente de un préstamo vencido (o a la venta) se compromete a pagar un monto
/// en varias partes dentro de un plazo (por ejemplo 15 días). Mientras dure, el bien queda reservado (no se adjudica
/// ni sale a la venta). Los pagos se siguen registrando normal; al completar el monto se liquida y se entrega el bien.
final Dio _dioAcuerdo = crearDio(BaseOptions(
  baseUrl: endPointPrincipal,
  connectTimeout: const Duration(seconds: 30),
  receiveTimeout: const Duration(seconds: 60),
));

dynamic _cuerpoAcuerdo(Response r) {
  dynamic d = r.data;
  if (d is String) {
    try {
      d = jsonDecode(d);
    } catch (_) {}
  }
  if (d is Map && d.containsKey('body')) return d['body'];
  return d;
}

String _motivo(Object e) {
  if (e is DioException) {
    dynamic d = e.response?.data;
    if (d is String) {
      try {
        d = jsonDecode(d);
      } catch (_) {}
    }
    if (d is Map && d['message'] != null) {
      final m = d['message'];
      return m is List ? m.join(', ') : '$m';
    }
  }
  return 'No se pudo completar. Revisa la conexión e intenta de nuevo.';
}

double _n(dynamic v) => double.tryParse('${v ?? 0}') ?? 0;

class AcuerdoPagoCard extends StatefulWidget {
  const AcuerdoPagoCard({
    super.key,
    required this.prestamoId,
    required this.userId,
    required this.montoEscrito,
    required this.onPagarFalta,
    required this.onLiquidar,
  });

  final int prestamoId;
  final int userId;

  /// Lo que se está escribiendo en "Monto a pagar" (para avisar cuando este pago completa el acuerdo)
  final double montoEscrito;

  /// Pone en "Monto a pagar" lo que falta del acuerdo
  final void Function(double falta) onPagarFalta;

  /// Pasa el pago a modo Liquidar (cierra el préstamo y perdona el saldo no cobrado)
  final void Function(double falta) onLiquidar;

  @override
  State<AcuerdoPagoCard> createState() => _AcuerdoPagoCardState();
}

class _AcuerdoPagoCardState extends State<AcuerdoPagoCard> {
  Map<String, dynamic>? info;
  bool cargando = true;
  bool ocupado = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final r = await _dioAcuerdo.post('/prestamos/prestamos/acuerdo-pago/estado', data: {'prestamoId': widget.prestamoId});
      final b = _cuerpoAcuerdo(r);
      info = b is Map ? Map<String, dynamic>.from(b) : null;
    } catch (_) {
      info = null;
    }
    if (mounted) setState(() => cargando = false);
  }

  void _aviso(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _crear() async {
    final deuda = _n(info?['deuda']);
    final pagado = _n(info?['pagado']);
    final monto = TextEditingController(text: deuda.toStringAsFixed(2));
    final nota = TextEditingController();
    var fecha = DateTime.now().add(const Duration(days: 15));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Acuerdo de pago en partes'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                'Deuda total: S/ ${deuda.toStringAsFixed(2)}   ·   Ya pagó: S/ ${pagado.toStringAsFixed(2)}\n'
                'Pon el monto TOTAL que el cliente pagará para llevarse su bien (contando lo que ya pagó) y hasta cuándo. '
                'Mientras dure el acuerdo el bien queda reservado: no se adjudica ni sale a la venta.',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: monto,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Monto total acordado (S/)'),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text('Hasta el ${DateFormat('dd/MM/yyyy').format(fecha)}'),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: fecha,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 180)),
                  );
                  if (d != null) set(() => fecha = d);
                },
              ),
              TextField(controller: nota, maxLength: 250, decoration: const InputDecoration(labelText: 'Nota (opcional)')),
              const Text('Si acuerdas menos que la deuda, la diferencia se perdona y solo lo autoriza el administrador.', style: TextStyle(fontSize: 11, color: Colors.black54)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar acuerdo')),
          ],
        ),
      ),
    );
    final m = double.tryParse(monto.text.replaceAll(',', '.')) ?? 0;
    final n = nota.text.trim();
    monto.dispose();
    nota.dispose();
    if (ok != true || !mounted) return;
    setState(() => ocupado = true);
    try {
      await _dioAcuerdo.post('/prestamos/prestamos/acuerdo-pago', data: {
        'prestamoId': widget.prestamoId,
        'usuarioId': widget.userId,
        'montoAcordado': m,
        'fechaLimite': DateFormat('yyyy-MM-dd').format(fecha),
        'observacion': n,
      });
      _aviso('Acuerdo guardado');
    } catch (e) {
      _aviso(_motivo(e));
    }
    if (mounted) setState(() => ocupado = false);
    await _cargar();
  }

  Future<void> _cancelar() async {
    final motivo = TextEditingController(text: 'El cliente no cumplió');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancelar acuerdo'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('El bien deja de estar reservado y el proceso normal continúa. Los pagos ya hechos se mantienen.', style: TextStyle(fontSize: 12)),
          TextField(controller: motivo, maxLength: 100, decoration: const InputDecoration(labelText: 'Motivo')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Volver')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cancelar acuerdo')),
        ],
      ),
    );
    final t = motivo.text.trim();
    motivo.dispose();
    if (ok != true || !mounted) return;
    setState(() => ocupado = true);
    try {
      await _dioAcuerdo.post('/prestamos/prestamos/acuerdo-pago/cancelar', data: {'prestamoId': widget.prestamoId, 'usuarioId': widget.userId, 'motivo': t});
      _aviso('Acuerdo cancelado');
    } catch (e) {
      _aviso(_motivo(e));
    }
    if (mounted) setState(() => ocupado = false);
    await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    if (cargando) return const SizedBox.shrink();
    final i = info;
    if (i == null) return const SizedBox.shrink();
    final estado = '${i['estadoPrestamo']}';
    if (i['cerrado'] == true || !['VIGENTE', 'VENCIDO', 'VENTA'].contains(estado)) return const SizedBox.shrink();
    final a = i['acuerdo'];
    if (a is! Map) {
      // Solo se ofrece en préstamos vencidos o a la venta (donde el cliente negocia pagar en partes)
      if (estado == 'VIGENTE') return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.handshake_outlined),
            label: const Text('Acordar pago en partes con el cliente'),
            onPressed: ocupado ? null : _crear,
          ),
        ),
      );
    }
    final acordado = _n(a['montoAcordado']);
    final pagado = _n(i['pagado']);
    final falta = _n(a['falta']);
    final dias = int.tryParse('${a['diasRestantes']}') ?? 0;
    final vencido = a['plazoVencido'] == true;
    final cumplido = a['cumplido'] == true;
    final requiereLiquidar = a['requiereLiquidar'] == true;
    final completaConEste = !cumplido && widget.montoEscrito > 0 && widget.montoEscrito + 0.005 >= falta;
    final color = cumplido ? Colors.green : (vencido ? Colors.orange : Colors.indigo);
    final limite = DateTime.tryParse('${a['fechaLimite']}');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: color.withOpacity(0.07), border: Border.all(color: color), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.handshake_outlined, color: color),
          const SizedBox(width: 6),
          Expanded(child: Text(cumplido ? 'ACUERDO CUMPLIDO' : 'ACUERDO DE PAGO EN PARTES', style: TextStyle(fontWeight: FontWeight.bold, color: color))),
        ]),
        const SizedBox(height: 6),
        LinearProgressIndicator(value: acordado <= 0 ? 0 : (pagado / acordado).clamp(0.0, 1.0).toDouble(), color: color, backgroundColor: color.withOpacity(0.15)),
        const SizedBox(height: 6),
        Text(
          'Acordado: S/ ${acordado.toStringAsFixed(2)}   ·   Pagado: S/ ${pagado.toStringAsFixed(2)}\n'
          'Falta: S/ ${falta.toStringAsFixed(2)}   ·   Hasta el ${limite == null ? a['fechaLimite'] : DateFormat('dd/MM/yyyy').format(limite)} '
          '${vencido ? '(el plazo venció)' : dias == 0 ? '(vence hoy)' : '(quedan $dias día${dias == 1 ? '' : 's'})'}',
          style: const TextStyle(fontSize: 12),
        ),
        if (a['observacion'] != null && '${a['observacion']}'.isNotEmpty) Text('Nota: ${a['observacion']}', style: const TextStyle(fontSize: 11, color: Colors.black54)),
        const SizedBox(height: 4),
        Text(
          vencido
              ? 'El plazo del acuerdo venció: el bien ya no está reservado. Puedes cancelar este acuerdo y hacer uno nuevo.'
              : 'Mientras dure, el bien está reservado: no se adjudica ni sale a la venta.',
          style: TextStyle(fontSize: 11, color: vencido ? Colors.deepOrange : Colors.black54),
        ),
        if (completaConEste || cumplido) ...[
          const SizedBox(height: 6),
          Text(
            requiereLiquidar
                ? (cumplido ? 'El cliente ya completó lo acordado.' : 'Con este pago se completa lo acordado.') +
                    ' Para cerrar el préstamo y entregar el bien usa Liquidar: el saldo no cobrado queda como perdonado.'
                : (cumplido ? 'El cliente ya completó la deuda.' : 'Con este pago se completa la deuda.'),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
        const SizedBox(height: 4),
        Wrap(spacing: 8, children: [
          if (!cumplido && falta > 0.005)
            TextButton.icon(
              icon: const Icon(Icons.bolt, size: 16),
              label: Text('Pagar lo que falta: S/ ${falta.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12)),
              onPressed: () => widget.onPagarFalta(falta),
            ),
          if (requiereLiquidar && (cumplido || completaConEste))
            TextButton.icon(
              icon: const Icon(Icons.lock, size: 16),
              label: const Text('Liquidar y entregar el bien', style: TextStyle(fontSize: 12)),
              onPressed: () => widget.onLiquidar(falta),
            ),
          TextButton(onPressed: ocupado ? null : _cancelar, child: const Text('Cancelar acuerdo', style: TextStyle(fontSize: 12, color: Colors.red))),
        ]),
      ]),
    );
  }
}
