import 'package:casa_empenio_pe/presentation/app/utils/custom_image_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:casa_empenio_pe/presentation/app/utils/monto_utils.dart';
import 'package:casa_empenio_pe/presentation/app/utils/monto_vista_previa.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'dart:convert';

import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/widgets/selector_medio_pago.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Renovar un préstamo cobrando SOLO el interés del periodo.
/// El contrato, el número y el bien en garantía no cambian; el capital sigue
/// igual hasta liquidar; solo se corre la fecha de vencimiento.
class RenewInterestDialog extends StatefulWidget {
  const RenewInterestDialog({super.key, required this.prestamo, this.montoInicial});

  final LoansEntity prestamo;

  /// Monto que ya se había escrito en Registrar Pago (ej. 6,000 = 2 meses de interés)
  final double? montoInicial;

  @override
  State<RenewInterestDialog> createState() => _RenewInterestDialogState();
}

class _RenewInterestDialogState extends State<RenewInterestDialog> {
  final Dio _dio = crearDio(
    BaseOptions(
      baseUrl: endPointPrincipal,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 60),
    ),
  );
  late final TextEditingController _montoCtrl;
  late final TextEditingController _diasCtrl;
  final TextEditingController _obsCtrl = TextEditingController();
  String _medio = 'EFECTIVO';
  String? _banco;
  bool _medioCompleto = true;
  bool _enviando = false;
  String? _error;
  // Adelanto de intereses: fecha elegida a mano (si no, se calcula con los periodos pagados)
  DateTime? _fechaElegida;
  // Mora pendiente (interés que el sistema suma por los días vencidos, por encima del interés del periodo)
  double _moraPendiente = 0;
  bool _perdonarMora = false;
  bool _perdonoYa = false;
  // Voucher / capturas del pago (obligatorias, igual que en Registrar Pago)
  List<XFile> _fotos = [];

  double get _capital => double.tryParse(widget.prestamo.monto ?? '0') ?? 0;
  double get _interesPeriodo {
    final i = (widget.prestamo.interes ?? 0).toDouble();
    return (_capital * i / 100 * 100).round() / 100;
  }

  int get _plazo => widget.prestamo.plazoDias ?? 30;

  @override
  void initState() {
    super.initState();
    _montoCtrl = TextEditingController(
        text: (widget.montoInicial != null && widget.montoInicial! > 0 ? widget.montoInicial! : _interesPeriodo).toStringAsFixed(2));
    _diasCtrl = TextEditingController(text: _plazo.toString());
    _cargarMora();
  }

  Future<void> _cargarMora() async {
    try {
      final r = await _dio.get<dynamic>('/prestamos/prestamos/perdon-mora/${widget.prestamo.codigo}');
      dynamic d = r.data;
      if (d is String) d = jsonDecode(d);
      final b = d is Map ? d['body'] : null;
      final pend = ((b is Map ? b['interesPendiente'] : null) as num?)?.toDouble() ?? 0;
      final mora = pend - _interesPeriodo;
      if (mounted) {
        setState(() {
          _moraPendiente = mora > 0.005 ? (mora * 100).round() / 100 : 0;
          _perdonarMora = _moraPendiente > 0;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _montoCtrl.dispose();
    _diasCtrl.dispose();
    _obsCtrl.dispose();
    super.dispose();
  }

  DateTime? get _venceActual {
    final f = widget.prestamo.fechaPago;
    if (f == null) return null;
    return DateTime.tryParse(f)?.toLocal();
  }

  /// Cuántos periodos de interés cubre lo que se escribe (6,000 con 3,000 por periodo = 2).
  int get _periodos {
    final m = parseMonto(_montoCtrl.text) ?? 0;
    if (_interesPeriodo <= 0) return 1;
    final n = ((m + 0.005) / _interesPeriodo).floor();
    return n < 1 ? 1 : n;
  }

  /// Vencimiento fijo: el elegido a mano, o (si paga 2 o más periodos) el vencimiento actual + esos meses. Con 1 periodo no se fija.
  DateTime? get _fijo {
    if (_fechaElegida != null) return _fechaElegida;
    final actual = _venceActual;
    if (_periodos < 2 || actual == null) return null;
    final mes = actual.month - 1 + _periodos;
    final anio = actual.year + mes ~/ 12;
    final m = mes % 12 + 1;
    final ultimo = DateTime(anio, m + 1, 0).day;
    return DateTime(anio, m, actual.day > ultimo ? ultimo : actual.day);
  }

  String _iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _elegirFecha() async {
    final hoy = DateTime.now();
    final inicial = _fijo ?? _nuevoVence;
    final f = await showDatePicker(
      context: context,
      initialDate: inicial.isAfter(hoy) ? inicial : hoy.add(const Duration(days: 1)),
      firstDate: hoy.add(const Duration(days: 1)),
      lastDate: hoy.add(const Duration(days: 365)),
      helpText: 'Nuevo vencimiento',
    );
    if (f != null) setState(() => _fechaElegida = f);
  }

  DateTime get _nuevoVence {
    final fijo = _fijo;
    if (fijo != null) return fijo;
    final dias = int.tryParse(_diasCtrl.text.trim()) ?? _plazo;
    final ahora = DateTime.now();
    final actual = _venceActual;
    final base = (actual != null && actual.isAfter(ahora)) ? actual : ahora;
    return base.add(Duration(days: dias));
  }

  String _fecha(DateTime? d) {
    if (d == null) return '-';
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(d.day)}/${dos(d.month)}/${d.year}';
  }

  Future<int?> _cajaId(int sucursalId) async {
    final r = await _dio.get<dynamic>('/finanza/caja/actual/$sucursalId');
    dynamic d = r.data;
    if (d is String) d = jsonDecode(d);
    final body = d is Map ? d['body'] : null;
    return body is Map ? (body['id'] as num?)?.toInt() : null;
  }

  Future<void> _renovar() async {
    final monto = parseMonto(_montoCtrl.text);
    if (monto == null || monto + 0.005 < _interesPeriodo) {
      setState(() => _error =
          'Para renovar se cobra como mínimo el interés: S/ ${_interesPeriodo.toStringAsFixed(2)}');
      return;
    }
    if (_fotos.isEmpty) {
      setState(() => _error = 'Falta la foto o captura del voucher del pago');
      return;
    }
    if (!_medioCompleto) {
      setState(() => _error = 'Elija el banco del depósito');
      return;
    }
    final dias = int.tryParse(_diasCtrl.text.trim());
    if (dias == null || dias <= 0) {
      setState(() => _error = 'Escriba los días del nuevo plazo');
      return;
    }
    final prefs = context.read<Preferences>();
    final user = prefs.token;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final sucursalId = user?.sucursal?.id ?? 1;
      final cajaId = await _cajaId(sucursalId);
      if (cajaId == null) {
        throw Exception('Abra la caja de hoy antes de renovar');
      }
      // Primero se suben las capturas: si alguna falla, no se registra nada
      final repo = context.read<LoansRepository>();
      final urls = <String>[];
      for (final f in _fotos) {
        final r = await repo.createImagePagos(path: f.path);
        final u = r.fold((err) => '', (ok) => ok);
        if (u.isNotEmpty) urls.add(u);
      }
      if (urls.length < _fotos.length) {
        throw Exception('No se pudieron subir las capturas del voucher. Revisa la conexión y vuelve a intentar (no se registró nada).');
      }
      if (_perdonarMora && _moraPendiente > 0.005) {
        await _dio.post<dynamic>('/prestamos/prestamos/perdonar-mora', data: {
          'prestamoId': widget.prestamo.codigo,
          'usuarioId': user?.id,
          'monto': _moraPendiente,
          'motivo': 'Mora perdonada al renovar pagando intereses por adelantado',
        });
        _perdonoYa = true;
      }
      await _dio.post<dynamic>('/prestamos/pagos/renovar-intereses', data: {
        'prestamoId': widget.prestamo.codigo,
        'usuarioId': user?.id,
        'cajaId': cajaId,
        'medioPago': _medio,
        'banco': _banco,
        'monto': monto,
        'dias': dias,
        if (_fijo != null) 'nuevoVencimiento': _iso(_fijo!),
        if (_periodos >= 2) 'periodos': _periodos,
        'url': urls.first,
        if (urls.length > 1) 'urls': urls,
        'observaciones': _obsCtrl.text.trim(),
      });
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Préstamo renovado',
              style: TextStyle(color: Colors.green)),
          content: Text(
            'Se cobró S/ ${monto.toStringAsFixed(2)} de intereses.\n'
            'El capital sigue en S/ ${_capital.toStringAsFixed(2)}.\n'
            'Nuevo vencimiento: ${_fecha(_nuevoVence)}.',
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('Aceptar')),
          ],
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      // Si se perdonó la mora y la renovación no se pudo hacer, se deshace el perdón para no dejar nada a medias
      if (_perdonoYa) {
        try {
          await _dio.post<dynamic>('/prestamos/prestamos/revertir-perdon-mora', data: {'prestamoId': widget.prestamo.codigo, 'usuarioId': context.read<Preferences>().token?.id});
          _perdonoYa = false;
        } catch (_) {}
      }
      var msg = e.toString().replaceFirst('Exception: ', '');
      if (e is DioException) {
        final d = e.response?.data;
        try {
          final m = d is String ? jsonDecode(d) : d;
          if (m is Map && m['message'] != null) {
            msg = m['message'] is List
                ? (m['message'] as List).join(', ')
                : m['message'].toString();
          } else {
            msg = 'No se pudo conectar con el servidor';
          }
        } catch (_) {
          msg = 'No se pudo conectar con el servidor';
        }
      }
      if (mounted) {
        setState(() {
          _enviando = false;
          _error = msg;
        });
      }
    }
  }

  Widget _fila(String a, String b, {bool fuerte = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: Text(a, style: const TextStyle(fontSize: 13))),
            Text(b,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: fuerte ? FontWeight.bold : FontWeight.normal)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.prestamo;
    return AlertDialog(
      scrollable: true,
      title: const Text('Renovar (solo intereses)'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fila('Contrato', p.codigoFormateado ?? '${p.codigo}', fuerte: true),
          _fila('Capital (no cambia)', 'S/ ${_capital.toStringAsFixed(2)}'),
          _fila('Interés del periodo (${p.interes ?? 0}%)',
              'S/ ${_interesPeriodo.toStringAsFixed(2)}'),
          _fila('Vence ahora', _fecha(_venceActual)),
          _fila('Nuevo vencimiento', _fecha(_nuevoVence), fuerte: true),
          if (_periodos >= 2) _fila('Periodos de interés que paga', '$_periodos'),
          const SizedBox(height: 4),
          const Text(
            'El contrato y el bien siguen igual; solo se corre la fecha. '
            'Si ya venció, el nuevo plazo cuenta desde hoy.',
            style: TextStyle(fontSize: 11, color: Colors.black54),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _montoCtrl,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [MontoFormatter()],
            decoration: const InputDecoration(
              labelText: 'Monto de intereses a cobrar (S/)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          MontoVistaPrevia(controller: _montoCtrl),
          if (_moraPendiente > 0.005)
            Container(
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                color: _perdonarMora ? Colors.green.shade50 : Colors.red.shade50,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _perdonarMora ? Colors.green : Colors.red),
              ),
              child: CheckboxListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                controlAffinity: ListTileControlAffinity.leading,
                value: _perdonarMora,
                onChanged: _enviando ? null : (v) => setState(() => _perdonarMora = v ?? false),
                title: Text('Perdonar la mora pendiente: S/ ${_moraPendiente.toStringAsFixed(2)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text(
                  _perdonarMora
                      ? 'Se perdona primero (queda en Auditoría) y luego se renueva: la deuda queda en capital más el interés del próximo periodo.'
                      : 'Sin perdonar, esa mora sigue pendiente y seguirá en la deuda del cliente.',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
          if (_periodos >= 2 || _fechaElegida != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                border: Border.all(color: Colors.amber.shade700),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  'ADELANTO DE INTERESES: paga $_periodos periodos de S/ ${_interesPeriodo.toStringAsFixed(2)}. '
                  'El préstamo vence el ${_fecha(_nuevoVence)}.',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                TextButton.icon(
                  onPressed: _elegirFecha,
                  icon: const Icon(Icons.edit_calendar, size: 18),
                  label: const Text('Cambiar fecha de vencimiento'),
                ),
              ]),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _diasCtrl,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Días del nuevo plazo',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          SelectorMedioPago(
            pregunta: '¿Cómo pagó el cliente?',
            ayudaEfectivo: 'Entra dinero a la caja (efectivo).',
            verbo: 'entró',
            alCambiar: (m, b, ok) {
              _medio = m;
              _banco = b;
              _medioCompleto = ok;
            },
          ),
          const SizedBox(height: 10),
          const Text('Foto o captura del voucher (obligatoria)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 6),
          CustomImagePicker(
            onImagesSelected: (fotos) {
              if (fotos != null) setState(() => _fotos = List<XFile>.from(fotos));
            },
            initialSelectedPhotos: _fotos,
            limit: 5,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _obsCtrl,
            decoration: const InputDecoration(
              labelText: 'Observación (opcional)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 13)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _enviando ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _enviando ? null : _renovar,
          child: _enviando
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Renovar'),
        ),
      ],
    );
  }
}
