import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

/// Botón de la pantalla Movimientos de Caja: arma un resumen en texto de la caja (cada movimiento, totales por medio de pago,
/// efectivo que debería haber y lo raro: repetidos, anulados) para copiarlo o mandarlo por WhatsApp. Solo lee, no cambia nada.
/// Fecha de hoy en hora de Lima (UTC-5), como yyyy-MM-dd
String _hoyLima() {
  final d = DateTime.now().toUtc().subtract(const Duration(hours: 5));
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class ResumenCajaTextoButton extends StatelessWidget {
  const ResumenCajaTextoButton({super.key, required this.cajaId});

  final int cajaId;

  Future<void> _abrir(BuildContext context) async {
    final dif = TextEditingController();
    var soloHoy = true;
    final seguir = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
        title: const Text('Resumen de la caja'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                'Arma un resumen con todos los movimientos para revisar la caja o mandarlo por WhatsApp.',
                style: TextStyle(fontSize: 13)),
            const SizedBox(height: 10),
            TextField(
              controller: dif,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Si sobra o falta dinero, ¿cuánto? (opcional)',
                  hintText: 'Ej. 100',
                  border: OutlineInputBorder()),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: soloHoy,
              onChanged: (v) => setD(() => soloHoy = v == true),
              title: const Text('Solo los movimientos de hoy', style: TextStyle(fontSize: 13)),
              subtitle: const Text('Quítalo para ver toda la caja (si lleva varios días abierta)', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Armar resumen')),
        ],
      ),
      ),
    );
    if (seguir != true || !context.mounted) return;
    try {
      final dio = crearDio(BaseOptions(
        baseUrl: endPointPrincipal,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 60),
      ));
      final d = double.tryParse(dif.text.replaceAll(',', '.').trim());
      final r = await dio.get('/finanza/caja/$cajaId/resumen-texto',
          queryParameters: {if (d != null && d > 0) 'diferencia': d, if (soloHoy) 'dia': _hoyLima()});
      final b = r.data is Map ? r.data['body'] : null;
      final texto = b is Map ? '${b['texto'] ?? ''}' : '';
      if (texto.isEmpty) throw Exception('No se pudo armar el resumen');
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Resumen de la caja'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: SelectableText(texto, style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: texto));
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Resumen copiado')));
                }
              },
              child: const Text('Copiar'),
            ),
            TextButton(
              onPressed: () => Share.share(texto, subject: 'Resumen de caja $cajaId'),
              child: const Text('Compartir'),
            ),
            ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
          ],
        ),
      );
    } catch (e) {
      if (context.mounted) {
        String m = e.toString();
        if (e is DioException) {
          final data = e.response?.data;
          m = data is Map && data['message'] != null ? '${data['message']}' : (e.message ?? m);
        }
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Resumen de la caja para revisar o compartir',
      icon: const Icon(Icons.summarize),
      onPressed: () => _abrir(context),
    );
  }
}
