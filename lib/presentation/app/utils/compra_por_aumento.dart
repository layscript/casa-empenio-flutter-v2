import 'dart:convert';

import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/compra_firma_page.dart';
import 'package:casa_empenio_pe/presentation/app/utils/contrato_compraventa.dart';
import 'package:casa_empenio_pe/presentation/app/utils/custom_image_picker.dart';
import 'package:casa_empenio_pe/presentation/app/utils/expedientes_view.dart';
import 'package:casa_empenio_pe/presentation/app/utils/monto_utils.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'package:casa_empenio_pe/presentation/app/widgets/selector_medio_pago.dart';
import 'package:casa_empenio_pe/presentation/app/widgets/widgets.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

// ---------------------------------------------------------------------------
// AUMENTO «POR COMPRA»: el cliente que dejó su bien en préstamo decide vendérnoslo.
//  - Se paga hoy (precio total − lo ya prestado − saldo pendiente): sale de caja y queda en Auditoría.
//  - El préstamo pasa a VENTA (sin interés) y el bien queda en la tienda.
//  - Si queda un saldo pendiente se paga después, con evidencia obligatoria.
//  - Se genera el contrato de compra y venta con el saldo escrito.
// ---------------------------------------------------------------------------

Dio _dio() => crearDio(BaseOptions(
      baseUrl: endPointPrincipal,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 60),
    ));

String _mensajeError(Object e, String porDefecto) {
  if (e is DioException) {
    try {
      final d = e.response?.data;
      final m = d is String ? jsonDecode(d) : d;
      if (m is Map && m['message'] != null) return m['message'].toString();
    } catch (_) {}
  }
  return porDefecto;
}

dynamic _cuerpo(Response<dynamic> r) {
  final d = r.data;
  final m = d is String ? jsonDecode(d) : d;
  return m is Map ? m['body'] : null;
}

Future<String> _subirEvidencia(BuildContext context, XFile foto) async {
  final r = await context.read<LoansRepository>().createImagePagos(path: foto.path);
  return r.fold((err) => throw Exception('No se pudo subir la foto: $err'), (url) => url);
}

/// Compras (con sus pagos de saldo) de un préstamo.
Future<List<Map<String, dynamic>>> comprasDePrestamo(int codigo) async {
  try {
    final r = await _dio().get<dynamic>('/prestamos/prestamos/compra-por-aumento/prestamo/$codigo');
    final b = _cuerpo(r);
    if (b is List) return b.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  } catch (_) {}
  return [];
}

/// IDs de compras de este préstamo que ya tienen su contrato firmado en el expediente.
Future<Set<int>> comprasFirmadas(int codigo) async {
  try {
    final r = await _dio().get<dynamic>('/expediente/venta-contrato/prestamo/$codigo');
    final b = _cuerpo(r);
    if (b is List) {
      return b
          .where((e) => e is Map && e['tipo'] == 'COMPRA' && e['compraId'] != null)
          .map((e) => int.tryParse('${(e as Map)['compraId']}') ?? 0)
          .toSet();
    }
  } catch (_) {}
  return {};
}

double _num(dynamic v) => double.tryParse('${v ?? 0}') ?? 0;

/// Abre el contrato de compra y venta ya lleno y LISTO PARA FIRMAR (firma del vendedor + huella + firma de la empresa).
/// Al firmar queda anexado al expediente del préstamo.
Future<bool?> abrirContratoCompra(BuildContext context, LoansEntity loan, Map<String, dynamic> compra) {
  final cli = loan.cliente;
  final bien = (loan.bienesGarantia ?? const []).isNotEmpty ? loan.bienesGarantia!.first : null;
  final precio = _num(compra['precioTotal']);
  final previo = _num(compra['montoPrevio']);
  final pendiente = compra['estado'] == 'PENDIENTE' && _num(compra['saldoInicial']) > 0;
  final fecha = compra['fechaPrometida']?.toString();
  final esVehiculo = (bien?.motor ?? '').isNotEmpty || (bien?.placa ?? '').isNotEmpty;
  final medio = '${compra['medioPago'] ?? 'EFECTIVO'}'.toUpperCase();
  final banco = '${compra['banco'] ?? ''}'.trim();
  final medioTexto = medio == 'EFECTIVO'
      ? ''
      : medio == 'DEPOSITO'
          ? 'depósito en ${banco.isEmpty ? 'banco' : banco}'
          : medio == 'YAPE'
              ? 'Yape'
              : medio == 'PLIN'
                  ? 'Plin'
                  : 'otro medio de pago';
  return Navigator.push<bool>(
    context,
    MaterialPageRoute<bool>(
      builder: (_) => ContratoCompraFirmaPage(
        compraId: int.tryParse('${compra['id']}') ?? 0,
        prestamoCodigo: loan.codigo ?? 0,
        esVehiculo: esVehiculo,
        nombre: '${cli?.nombres ?? ''} ${cli?.apellidos ?? ''}'.trim(),
        dni: cli?.dni ?? '',
        domicilio: cli?.domicilio ?? '',
        descripcion: bien?.description ?? '',
        marca: bien?.marca ?? '',
        modelo: bien?.modelo ?? '',
        color: bien?.color ?? '',
        serie: bien?.serie ?? '',
        placa: bien?.placa ?? '',
        motor: bien?.motor ?? '',
        carroceria: bien?.carroceria ?? '',
        anio: bien?.anio?.toString() ?? '',
        estadoBien: bien?.estado ?? '',
        precio: precio,
        previoPrestamo: previo,
        recibido: pendiente ? previo + _num(compra['pagadoHoy']) : null,
        fechaLimite: pendiente && fecha != null ? DateTime.tryParse(fecha.substring(0, 10)) : null,
        motivoSaldo: compra['motivoSaldo']?.toString() ?? '',
        medioPago: medioTexto,
      ),
    ),
  );
}

/// Pantalla «Aumento por compra». Devuelve true si se registró.
Future<bool?> mostrarCompraPorAumento(BuildContext context, {required LoansEntity loan}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CompraPorAumentoDialog(loan: loan),
  );
}

class _CompraPorAumentoDialog extends StatefulWidget {
  const _CompraPorAumentoDialog({required this.loan});
  final LoansEntity loan;

  @override
  State<_CompraPorAumentoDialog> createState() => _CompraPorAumentoDialogState();
}

class _CompraPorAumentoDialogState extends State<_CompraPorAumentoDialog> {
  final _precio = TextEditingController();
  late final TextEditingController _deudaCtrl;
  final _motivoDesc = TextEditingController(text: 'Acuerdo con el cliente');
  final _saldo = TextEditingController();
  final _motivo = TextEditingController(text: 'la firma de la placa por parte del propietario');
  final _obs = TextEditingController();
  DateTime _fecha = DateTime.now().add(const Duration(days: 1));
  String _medio = 'EFECTIVO';
  String? _banco;
  bool _medioCompleto = true;
  List<XFile>? _fotos = [];
  String? _error;
  bool _enviando = false;

  double get _capital => double.tryParse(widget.loan.monto ?? '0') ?? 0;
  double get _interes => double.tryParse(widget.loan.ganancia ?? '0') ?? 0;
  double get _pagado => (widget.loan.pagos ?? const []).fold<double>(0, (a, b) => a + (double.tryParse(b.monto ?? '0') ?? 0));

  /// Lo que el cliente debe HOY (capital + intereses − pagos): es lo que se descuenta del precio.
  double get _deudaSugerida => (_capital + _interes - _pagado).clamp(0, double.infinity).toDouble();

  @override
  void initState() {
    super.initState();
    _deudaCtrl = TextEditingController(text: _deudaSugerida.toStringAsFixed(2));
  }

  double get _previo => parseMonto(_deudaCtrl.text) ?? 0;
  bool get _cobraMenos => _previo < _deudaSugerida - 0.009;
  double get _precioN => parseMonto(_precio.text) ?? 0;
  double get _saldoN => parseMonto(_saldo.text) ?? 0;
  double get _hoy => _precioN - _previo - _saldoN;

  String? get _problema {
    if (_precioN <= 0) return 'Escribe el precio total de la compra';
    if (_precioN <= _previo) return 'El precio de compra debe ser mayor a lo que el cliente debe (${textoMonto(_previo)})';
    if (_saldoN < 0) return 'El saldo no puede ser negativo';
    if (_hoy < 0) return 'El saldo pendiente es mayor que lo que falta pagar';
    if (_saldoN > 0 && _motivo.text.trim().length < 3) return 'Escribe por qué queda un saldo pendiente';
    if (_cobraMenos && _motivoDesc.text.trim().length < 3) return 'Escribe el motivo por el que cobras menos de lo que debe';
    if (!_medioCompleto) return 'Completa el medio de pago';
    if ((_fotos ?? const []).isEmpty) return 'Falta la evidencia (foto del pago, voucher o entrega)';
    return null;
  }

  Future<void> _guardar() async {
    final p = _problema;
    if (p != null) {
      setState(() => _error = p);
      return;
    }
    final user = context.read<Preferences>().token;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final url = await _subirEvidencia(context, _fotos!.first);
      final r = await _dio().post<dynamic>('/prestamos/prestamos/compra-por-aumento', data: {
        'prestamoCodigo': widget.loan.codigo,
        'usuarioId': user?.id,
        'precioTotal': _precioN,
        'deudaCompensada': _previo,
        'motivoDescuento': _cobraMenos ? _motivoDesc.text.trim() : null,
        'saldoPendiente': _saldoN,
        'motivoSaldo': _saldoN > 0 ? _motivo.text.trim() : null,
        'fechaPrometida': _saldoN > 0 ? DateFormat('yyyy-MM-dd').format(_fecha) : null,
        'medioPago': _medio,
        'banco': _banco,
        'url': url,
        'observaciones': _obs.text.trim(),
      });
      final compra = Map<String, dynamic>.from(_cuerpo(r) as Map);
      if (!mounted) return;
      final rootCtx = Navigator.of(context, rootNavigator: true).context;
      Navigator.pop(context, true);
      // El contrato sale solo, ya lleno y listo para firmar (firma + huella + empresa)
      compra['medioPago'] = _medio;
      compra['banco'] = _banco;
      await abrirContratoCompra(rootCtx, widget.loan, compra);
    } catch (e) {
      setState(() {
        _enviando = false;
        _error = _mensajeError(e, e.toString().replaceFirst('Exception: ', ''));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final nuevo = _hoy;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 10),
      title: const Text('Aumento por compra'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'El cliente te vende el bien. Pasa a VENTA sin interés y el costo se recupera al vender.',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 8),
            Text(
              'El cliente debe hoy: capital ${textoMonto(_capital)} + intereses ${textoMonto(_interes)}${_pagado > 0 ? ' − pagos ${textoMonto(_pagado)}' : ''} = ${textoMonto(_deudaSugerida)}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            const SizedBox(height: 8),
            const Text('¿Cuánto cobras de lo anterior?', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  label: Text('Cobrar todo ${textoMonto(_deudaSugerida)}'),
                  onPressed: () => setState(() => _deudaCtrl.text = _deudaSugerida.toStringAsFixed(2)),
                ),
                if (_interes > 0)
                  ActionChip(
                    label: Text('Solo el capital ${textoMonto(_capital)}'),
                    onPressed: () => setState(() => _deudaCtrl.text = _capital.toStringAsFixed(2)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            AppTextFormField(
              keyboardType: TextInputType.number,
              labelText: 'Monto que cobras de lo anterior (puedes poner otro: 550, 500...)',
              esMonto: true,
              controller: _deudaCtrl,
              validator: (v) => null,
              isValid: (_) => setState(() {}),
            ),
            if (_cobraMenos) ...[
              const SizedBox(height: 8),
              Text(
                'Cobras ${textoMonto(_deudaSugerida - _previo)} menos de lo que debe. Queda en Auditoría.',
                style: TextStyle(fontSize: 12, color: Colors.orange.shade800),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _motivoDesc,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Motivo del descuento', border: OutlineInputBorder(), isDense: true),
              ),
            ] else if (_previo > _deudaSugerida + 0.009)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Cobras ${textoMonto(_previo - _deudaSugerida)} más de lo que debe.', style: TextStyle(fontSize: 12, color: Colors.blue.shade800)),
              ),
            const SizedBox(height: 10),
            AppTextFormField(
              keyboardType: TextInputType.number,
              labelText: 'Precio TOTAL de la compra (incluye lo que el cliente debe)',
              esMonto: true,
              controller: _precio,
              validator: (v) => null,
              isValid: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            AppTextFormField(
              keyboardType: TextInputType.number,
              labelText: 'Saldo pendiente (lo que le quedas debiendo) — opcional',
              esMonto: true,
              controller: _saldo,
              validator: (v) => null,
              isValid: (_) => setState(() {}),
            ),
            if (_saldoN > 0) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _motivo,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: '¿Por qué queda pendiente?', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text('Se paga el: ${DateFormat('dd/MM/yyyy').format(_fecha)}'),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _fecha,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (d != null) setState(() => _fecha = d);
                },
              ),
            ],
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(8)),
              child: Text(
                _precioN <= 0
                    ? 'Escribe el precio total para ver cuánto sale hoy de caja.'
                    : nuevo < 0
                        ? 'Revisa los montos: no cuadran.'
                        : 'Hoy sale: ${textoMonto(nuevo)}  (precio ${textoMonto(_precioN)} − deuda del cliente ${textoMonto(_previo)}${_saldoN > 0 ? ' − saldo ${textoMonto(_saldoN)}' : ''})'
                            '${_saldoN > 0 ? '\nQueda pendiente: ${textoMonto(_saldoN)}' : ''}',
                style: const TextStyle(fontSize: 13),
              ),
            ),
            const SizedBox(height: 10),
            SelectorMedioPago(
              pregunta: '¿Cómo le pagas hoy?',
              ayudaEfectivo: 'Sale efectivo de la caja y se descuenta del cuadre.',
              alCambiar: (medio, b, completo) => setState(() {
                _medio = medio;
                _banco = b;
                _medioCompleto = completo;
              }),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _obs,
              decoration: const InputDecoration(labelText: 'Observación (opcional)', border: OutlineInputBorder(), isDense: true),
            ),
            const SizedBox(height: 10),
            const Text('Evidencia obligatoria (foto del pago / voucher / entrega):', style: TextStyle(fontSize: 12)),
            CustomImagePicker(
              onImagesSelected: (photos) => setState(() => _fotos = photos),
              initialSelectedPhotos: _fotos,
              limit: 1,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _enviando ? null : () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: _enviando ? null : _guardar, child: Text(_enviando ? 'Guardando…' : 'Registrar compra')),
      ],
    );
  }
}

/// Paga (todo o parte) el saldo pendiente de una compra. La evidencia es obligatoria.
Future<bool?> pagarSaldoCompra(BuildContext context, Map<String, dynamic> compra) {
  final resta = _num(compra['saldoRestante']);
  final monto = TextEditingController(text: resta.toStringAsFixed(2));
  final obs = TextEditingController();
  String medio = 'EFECTIVO';
  String? banco;
  var medioCompleto = true;
  List<XFile>? fotos = [];
  String? error;
  var enviando = false;
  final user = context.read<Preferences>().token;
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        scrollable: true,
        title: const Text('Pagar saldo de la compra'),
        content: SizedBox(
          width: 340,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Saldo pendiente: ${textoMonto(resta)}', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            AppTextFormField(
              keyboardType: TextInputType.number,
              labelText: 'Monto que se paga ahora',
              esMonto: true,
              controller: monto,
              validator: (v) => null,
              isValid: (_) => set(() {}),
            ),
            const SizedBox(height: 8),
            SelectorMedioPago(
              pregunta: '¿Cómo le pagas?',
              ayudaEfectivo: 'Sale efectivo de la caja y se descuenta del cuadre.',
              alCambiar: (m, b, completo) => set(() {
                medio = m;
                banco = b;
                medioCompleto = completo;
              }),
            ),
            const SizedBox(height: 8),
            TextField(controller: obs, decoration: const InputDecoration(labelText: 'Observación (opcional)', border: OutlineInputBorder(), isDense: true)),
            const SizedBox(height: 10),
            const Text('Evidencia obligatoria (voucher, foto del pago o del documento firmado):', style: TextStyle(fontSize: 12)),
            CustomImagePicker(
              onImagesSelected: (p) => set(() => fotos = p),
              initialSelectedPhotos: fotos,
              limit: 1,
            ),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: Colors.red, fontSize: 12))),
          ]),
        ),
        actions: [
          TextButton(onPressed: enviando ? null : () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            onPressed: enviando
                ? null
                : () async {
                    final m = parseMonto(monto.text) ?? 0;
                    if (m <= 0) return set(() => error = 'Escribe el monto');
                    if (m > resta + 0.0001) return set(() => error = 'El saldo pendiente es ${textoMonto(resta)}');
                    if (!medioCompleto) return set(() => error = 'Completa el medio de pago');
                    if ((fotos ?? const []).isEmpty) return set(() => error = 'Falta la evidencia (foto)');
                    set(() {
                      enviando = true;
                      error = null;
                    });
                    try {
                      final url = await _subirEvidencia(ctx, fotos!.first);
                      await _dio().post<dynamic>('/prestamos/prestamos/compra-por-aumento/pagar-saldo', data: {
                        'compraId': compra['id'],
                        'usuarioId': user?.id,
                        'monto': m,
                        'medioPago': medio,
                        'banco': banco,
                        'url': url,
                        'observaciones': obs.text.trim(),
                      });
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } catch (e) {
                      set(() {
                        enviando = false;
                        error = _mensajeError(e, e.toString().replaceFirst('Exception: ', ''));
                      });
                    }
                  },
            child: Text(enviando ? 'Guardando…' : 'Pagar saldo'),
          ),
        ],
      ),
    ),
  );
}

/// Recuadro para el contrato del préstamo: si hubo compra por aumento muestra el saldo pendiente y deja pagarlo.
class CompraPendienteCard extends StatefulWidget {
  const CompraPendienteCard({super.key, required this.loan});
  final LoansEntity loan;

  @override
  State<CompraPendienteCard> createState() => _CompraPendienteCardState();
}

class _CompraPendienteCardState extends State<CompraPendienteCard> {
  List<Map<String, dynamic>> _compras = [];
  Set<int> _firmadas = {};

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final codigo = widget.loan.codigo;
    if (codigo == null) return;
    final c = await comprasDePrestamo(codigo);
    final f = await comprasFirmadas(codigo);
    if (mounted) {
      setState(() {
        _compras = c;
        _firmadas = f;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_compras.isEmpty) return const SizedBox.shrink();
    final f = DateFormat('dd/MM/yyyy');
    return Column(
      children: [
        for (final c in _compras)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c['estado'] == 'PENDIENTE' ? Colors.amber.shade50 : Colors.green.shade50,
              border: Border.all(color: c['estado'] == 'PENDIENTE' ? Colors.amber.shade700 : Colors.green),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                'COMPRA del bien por ${textoMonto(_num(c['precioTotal']))} (deuda del cliente descontada ${textoMonto(_num(c['montoPrevio']))}, pagado el día de la compra ${textoMonto(_num(c['pagadoHoy']))})',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
              if (c['estado'] == 'PENDIENTE')
                Text(
                  'SALDO PENDIENTE: ${textoMonto(_num(c['saldoRestante']))}'
                  '${c['fechaPrometida'] != null ? ' · se paga el ${f.format(DateTime.parse('${c['fechaPrometida']}').toLocal())}' : ''}'
                  '${(c['motivoSaldo'] ?? '').toString().isNotEmpty ? '\nMotivo: ${c['motivoSaldo']}' : ''}',
                  style: const TextStyle(fontSize: 12),
                )
              else
                const Text('Compra pagada en su totalidad.', style: TextStyle(fontSize: 12, color: Colors.green)),
              for (final p in (c['pagos'] as List? ?? const []))
                Text('Pagado ${textoMonto(_num(p['monto']))} (${p['medioPago']}) el ${f.format(DateTime.parse('${p['creadoAt']}').toLocal())} · con evidencia', style: const TextStyle(fontSize: 11)),
              Wrap(spacing: 8, children: [
                if (c['estado'] == 'PENDIENTE')
                  FilledButton.icon(
                    icon: const Icon(Icons.payments, size: 16),
                    label: const Text('Pagar saldo'),
                    onPressed: () async {
                      final ok = await pagarSaldoCompra(context, c);
                      if (ok == true) _cargar();
                    },
                  ),
                if (_firmadas.contains(int.tryParse('${c['id']}') ?? -1))
                  OutlinedButton.icon(
                    icon: const Icon(Icons.library_books, size: 16),
                    label: const Text('Expediente completo'),
                    onPressed: () => abrirExpedienteCompleto(context, widget.loan.codigo ?? 0),
                  )
                else
                  FilledButton.icon(
                    icon: const Icon(Icons.draw, size: 16),
                    label: const Text('Firmar contrato'),
                    onPressed: () async {
                      final ok = await abrirContratoCompra(context, widget.loan, c);
                      if (ok == true) _cargar();
                    },
                  ),
              ]),
            ]),
          ),
      ],
    );
  }
}
