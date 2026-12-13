import 'package:casa_empenio_pe/domain/domain.dart';
import 'dart:convert';

import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/monto_en_letras.dart';
import 'package:casa_empenio_pe/presentation/app/utils/monto_utils.dart';
import 'package:casa_empenio_pe/presentation/app/utils/monto_vista_previa.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';

/// Depósito de caja a banco: el dinero que entró en EFECTIVO se lleva al banco días después.
/// Sale del efectivo de la caja (la caja cuadra), con la foto del voucher y en Auditoría.
/// El pago original no se toca: fue efectivo y así queda.
const _bancos = ['BCP', 'Interbank', 'BBVA', 'Scotiabank', 'Caja Huancayo', 'Banco de la Nación', 'Otro banco'];

Future<bool?> mostrarDepositoBanco(BuildContext context) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _DepositoBancoDialog(),
  );
}

class _DepositoBancoDialog extends StatefulWidget {
  const _DepositoBancoDialog();

  @override
  State<_DepositoBancoDialog> createState() => _DepositoBancoDialogState();
}

class _DepositoBancoDialogState extends State<_DepositoBancoDialog> {
  final _dio = crearDio(BaseOptions(
    baseUrl: endPointPrincipal,
    connectTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(minutes: 5),
    sendTimeout: const Duration(minutes: 5),
  ));
  final _montoCtrl = TextEditingController();
  final _opCtrl = TextEditingController();
  final _motivoCtrl = TextEditingController();
  final _otroBancoCtrl = TextEditingController();
  String? _banco;
  XFile? _foto;
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _montoCtrl.dispose();
    _opCtrl.dispose();
    _motivoCtrl.dispose();
    _otroBancoCtrl.dispose();
    super.dispose();
  }

  String? get _bancoFinal => _banco == 'Otro banco' ? (_otroBancoCtrl.text.trim().isEmpty ? null : _otroBancoCtrl.text.trim()) : _banco;

  Future<void> _elegirFoto() async {
    final origen = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Elegir el voucher de la galería'), onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Tomar foto del voucher'), onTap: () => Navigator.pop(ctx, ImageSource.camera)),
        ]),
      ),
    );
    if (origen == null) return;
    final x = await ImagePicker().pickImage(source: origen);
    if (x != null) setState(() => _foto = x);
  }

  Future<void> _enviar() async {
    final monto = parseMonto(_montoCtrl.text);
    if (monto == null || monto <= 0) return setState(() => _error = 'Escribe el monto depositado');
    if (_bancoFinal == null) return setState(() => _error = 'Elige el banco');
    if (_foto == null) return setState(() => _error = 'Falta la foto del voucher del depósito');
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Confirmas el depósito?'),
        content: Text('Depósito a $_bancoFinal\n${textoMonto(monto)}\n${montoEnLetras(monto)}\n\nEste dinero SALE del efectivo de la caja y queda en el banco.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Revisar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sí, registrar')),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;
    final user = context.read<Preferences>().token;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final form = FormData.fromMap({
        'sucursalId': user?.sucursal?.id ?? 1,
        'usuarioId': user?.id,
        'monto': monto,
        'banco': _bancoFinal,
        'operacion': _opCtrl.text.trim(),
        'motivo': _motivoCtrl.text.trim(),
        'archivo': await MultipartFile.fromFile(_foto!.path, filename: _foto!.name),
      });
      await _dio.post('/finanza/caja/depositar-banco', data: form);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      var msg = 'No se pudo registrar el depósito. Intenta de nuevo.';
      if (e is DioException) {
        try {
          final d = e.response?.data;
          final m = d is String ? jsonDecode(d) : d;
          if (m is Map && m['message'] != null) msg = m['message'] is List ? (m['message'] as List).join(', ') : m['message'].toString();
        } catch (_) {}
      }
      if (mounted) setState(() {
        _enviando = false;
        _error = msg;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Depositar efectivo al banco'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: Colors.blue[50], borderRadius: BorderRadius.circular(8)),
          child: const Text(
            'Úsalo cuando llevas al banco dinero que ya está en la caja (ej.: cobraste en efectivo un sábado y depositas el lunes). '
            'Sale del efectivo de la caja y queda en el banco. El pago original no se cambia.',
            style: TextStyle(fontSize: 12),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _montoCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: const [MontoFormatter()],
          decoration: const InputDecoration(labelText: 'Monto depositado (S/)', border: OutlineInputBorder(), isDense: true),
        ),
        MontoVistaPrevia(controller: _montoCtrl),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          value: _banco,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '¿En qué banco?'),
          items: _bancos.map((b) => DropdownMenuItem(value: b, child: Text(b))).toList(),
          onChanged: (v) => setState(() => _banco = v),
        ),
        if (_banco == 'Otro banco') TextField(controller: _otroBancoCtrl, decoration: const InputDecoration(labelText: 'Nombre del banco')),
        const SizedBox(height: 10),
        TextField(controller: _opCtrl, decoration: const InputDecoration(labelText: 'N° de operación (opcional)', border: OutlineInputBorder(), isDense: true)),
        const SizedBox(height: 10),
        TextField(controller: _motivoCtrl, decoration: const InputDecoration(labelText: 'Detalle (ej.: pago del contrato 012244)', border: OutlineInputBorder(), isDense: true)),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _enviando ? null : _elegirFoto,
          icon: Icon(_foto == null ? Icons.add_a_photo_outlined : Icons.check_circle, color: _foto == null ? null : Colors.green),
          label: Text(_foto == null ? 'Foto del voucher (obligatoria)' : 'Voucher listo: ${_foto!.name}', overflow: TextOverflow.ellipsis),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 13)),
        ],
      ]),
      actions: [
        TextButton(onPressed: _enviando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _enviando ? null : _enviar, child: Text(_enviando ? 'Guardando…' : 'Registrar depósito')),
      ],
    );
  }
}
