import 'dart:convert';
import 'dart:typed_data';

import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/utils/contrato_compraventa.dart';
import 'package:casa_empenio_pe/presentation/app/utils/expediente_page.dart';
import 'package:casa_empenio_pe/presentation/app/utils/expedientes_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

/// Firma DIGITAL del contrato de compra y venta (el cliente nos vende el bien que dejó en préstamo):
/// firma del vendedor + huella del vendedor + firma de la empresa.
/// Al concretar, el PDF sellado queda anexado al expediente del préstamo como «Expediente N° 2» (correlativo).
class ContratoCompraFirmaPage extends StatefulWidget {
  const ContratoCompraFirmaPage({
    super.key,
    required this.compraId,
    required this.prestamoCodigo,
    required this.esVehiculo,
    required this.nombre,
    required this.dni,
    required this.domicilio,
    required this.descripcion,
    required this.marca,
    required this.modelo,
    required this.color,
    required this.serie,
    required this.placa,
    required this.motor,
    required this.carroceria,
    required this.anio,
    required this.estadoBien,
    required this.precio,
    required this.previoPrestamo,
    this.recibido,
    this.fechaLimite,
    this.motivoSaldo = '',
    this.medioPago = '',
  });

  final int compraId;
  final int prestamoCodigo;
  final bool esVehiculo;
  final String nombre, dni, domicilio, descripcion, marca, modelo, color, serie;
  final String placa, motor, carroceria, anio, estadoBien;
  final double precio;
  final double previoPrestamo;

  /// Lo ya recibido por el vendedor (si queda saldo pendiente). Null = pagado en su totalidad.
  final double? recibido;
  final DateTime? fechaLimite;
  final String motivoSaldo;
  final String medioPago;

  @override
  State<ContratoCompraFirmaPage> createState() => _ContratoCompraFirmaPageState();
}

class _ContratoCompraFirmaPageState extends State<ContratoCompraFirmaPage> {
  FirmaCapturada? _firmaVendedor;
  HuellaCapturada? _huella;
  Uint8List? _firmaEmpresa;
  bool _trabajando = false;
  bool _terminado = false;
  String? _error;
  Uint8List? _pdfFinal;
  late final TextEditingController _documento = TextEditingController(text: widget.esVehiculo ? 'Tarjeta de propiedad' : '');
  String _estadoCivil = '';

  bool get _listo => _firmaVendedor != null && _huella != null && _firmaEmpresa != null;

  DatosContrato _datos() => DatosContrato(
        empresaCompra: true,
        representante: representanteDe(context),
        esVehiculo: widget.esVehiculo,
        nombre: widget.nombre,
        dni: widget.dni,
        domicilio: widget.domicilio,
        descripcion: widget.descripcion,
        marca: widget.marca,
        modelo: widget.modelo,
        color: widget.color,
        serie: widget.serie,
        placa: widget.placa,
        motor: widget.motor,
        carroceria: widget.carroceria,
        anio: widget.anio,
        clase: 'Vehículo menor',
        estado: widget.estadoBien,
        precio: widget.precio,
        ciudad: 'Atalaya',
        fecha: DateTime.now(),
        adelanto: widget.recibido,
        fechaLimite: widget.fechaLimite,
        previoPrestamo: widget.previoPrestamo,
        prestamoCodigo: widget.prestamoCodigo,
        motivoSaldo: widget.motivoSaldo,
        medioPago: widget.medioPago,
        documentoPropiedad: _documento.text.trim(),
        estadoCivil: _estadoCivil,
      );

  Future<void> _firmarVendedor() async {
    final r = await capturarFirmaDigital(context, titulo: 'Firma del vendedor', nombreInicial: widget.nombre, dniInicial: widget.dni);
    if (r != null) setState(() => _firmaVendedor = r);
  }

  Future<void> _tomarHuella() async {
    final r = await capturarHuellaDigital(context, titulo: 'Huella del vendedor');
    if (r != null) setState(() => _huella = r);
  }

  Future<void> _firmarEmpresa() async {
    final r = await obtenerFirmaEmpresa(context);
    if (r != null) setState(() => _firmaEmpresa = r);
  }

  void _verBorrador() {
    abrirVistaPdf(
      context,
      titulo: 'Contrato de compra y venta',
      archivo: 'Contrato_compra_borrador.pdf',
      build: () => crearContratoCompraVentaPdf(
        _datos(),
        firmaPersona: _firmaVendedor?.png,
        firmaEmpresa: _firmaEmpresa,
        huellaPersona: _huella?.imagenPng,
      ),
    );
  }

  Future<void> _concretar() async {
    if (!_listo || _trabajando) return;
    final repo = context.read<SalesRepository>();
    final prefs = context.read<Preferences>();
    setState(() {
      _trabajando = true;
      _error = null;
    });
    final d = _datos();
    final ahora = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
    final sello = 'Contrato firmado digitalmente el $ahora · Compra del préstamo N° ${widget.prestamoCodigo} · Firma y huella del vendedor registradas.';
    final pdf = await crearContratoCompraVentaPdf(
      d,
      firmaPersona: _firmaVendedor!.png,
      firmaEmpresa: _firmaEmpresa,
      huellaPersona: _huella!.imagenPng,
      selloDigital: sello,
    );
    final err = await repo.guardarContratoVenta({
      'tipo': 'COMPRA',
      'compraId': widget.compraId,
      'prestamoCodigo': widget.prestamoCodigo,
      'compradorNombre': widget.nombre.trim(),
      'compradorDni': widget.dni.trim(),
      'precio': widget.precio,
      if (d.parcial) 'adelanto': d.adelanto,
      if (d.parcial) 'saldo': d.saldo,
      if (d.parcial && widget.fechaLimite != null) 'fechaLimite': DateFormat('yyyy-MM-dd').format(widget.fechaLimite!),
      'pdfBase64': base64Encode(pdf),
      'firmaCompradorBase64': base64Encode(_firmaVendedor!.png),
      'firmaEmpresaBase64': base64Encode(_firmaEmpresa!),
      'huellaTemplateBase64': _huella!.template,
      'huellaTemplateType': _huella!.templateType,
      'huellaImagenBase64': base64Encode(_huella!.imagenPng),
      'huellaQuality': _huella!.quality,
      'usuarioId': prefs.token?.id,
    });
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _trabajando = false;
        _error = '$err\nLa compra ya quedó registrada en caja. Toca "Firmar y guardar" otra vez para guardar el contrato.';
      });
      return;
    }
    setState(() {
      _trabajando = false;
      _terminado = true;
      _pdfFinal = pdf;
    });
  }

  Widget _paso(int n, String titulo, String detalle, bool hecho, VoidCallback onTap, String boton, IconData icono) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: hecho ? Colors.green : Colors.grey[400],
          child: hecho ? const Icon(Icons.check, color: Colors.white) : Text('$n', style: const TextStyle(color: Colors.white)),
        ),
        title: Text(titulo, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(detalle),
        trailing: ElevatedButton.icon(
          onPressed: _trabajando ? null : onTap,
          icon: Icon(icono, size: 18),
          label: Text(hecho ? 'Repetir' : boton),
        ),
      ),
    );
  }

  Widget _exito() => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.verified, color: Colors.green, size: 72),
            const SizedBox(height: 12),
            const Text('Contrato firmado y anexado', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(
              'El contrato de compra y venta de ${widget.nombre.trim()} quedó guardado en el expediente del préstamo N° ${widget.prestamoCodigo} '
              '(Expediente N° 2 y siguientes, correlativos), con firma y huella.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 22),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16), backgroundColor: Colors.blue[700], foregroundColor: Colors.white),
              onPressed: () => imprimirPdf(_pdfFinal!, 'Contrato_compra_${widget.nombre.trim().replaceAll(' ', '_')}'),
              icon: const Icon(Icons.print),
              label: const Text('Imprimir copia para el cliente'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => abrirExpedienteCompleto(context, widget.prestamoCodigo),
              icon: const Icon(Icons.library_books),
              label: const Text('Ver expediente completo (todo en 1 PDF)'),
            ),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Terminar')),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final d = _datos();
    return WillPopScope(
      onWillPop: () async {
        if (_terminado) {
          Navigator.pop(context, true);
          return false;
        }
        return !_trabajando;
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Firmar contrato de compra')),
        body: _terminado
            ? _exito()
            : ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 30),
                children: [
                  Card(
                    color: Colors.blue[50],
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Vendedor: ${widget.nombre.toUpperCase()}', style: const TextStyle(fontWeight: FontWeight.bold)),
                        Text('DNI: ${widget.dni}'),
                        Text('Bien: ${widget.descripcion}'),
                        Text('Precio: S/. ${widget.precio.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                        Text('Deuda del cliente descontada (capital e intereses): S/. ${widget.previoPrestamo.toStringAsFixed(2)}'),
                        if (d.parcial) Text('Saldo pendiente: S/. ${d.saldo.toStringAsFixed(2)}${widget.fechaLimite != null ? ' hasta el ${DateFormat('dd/MM/yyyy').format(widget.fechaLimite!)}' : ''}'),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _documento,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'Documento con el que acredita ser dueño (ej. Tarjeta de propiedad)', border: OutlineInputBorder(), isDense: true),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _estadoCivil.isEmpty ? null : _estadoCivil,
                    decoration: const InputDecoration(labelText: 'Estado civil del vendedor', border: OutlineInputBorder(), isDense: true),
                    items: const ['Soltero', 'Casado', 'Conviviente', 'Viudo', 'Divorciado']
                        .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                        .toList(),
                    onChanged: (v) => setState(() => _estadoCivil = v ?? ''),
                  ),
                  const SizedBox(height: 8),
                  const Text('Se necesitan las tres firmas. Todo es digital y queda en el expediente del préstamo.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                  const SizedBox(height: 8),
                  _paso(1, 'Firma del vendedor', 'Que firme con el dedo en la pantalla', _firmaVendedor != null, _firmarVendedor, 'Firmar', Icons.draw),
                  _paso(2, 'Huella del vendedor', 'Con el lector de huellas', _huella != null, _tomarHuella, 'Tomar huella', Icons.fingerprint),
                  _paso(3, 'Firma de la empresa', 'Quien atiende (se guarda su firma)', _firmaEmpresa != null, _firmarEmpresa, 'Firmar', Icons.business),
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    onPressed: _trabajando ? null : _verBorrador,
                    icon: const Icon(Icons.visibility),
                    label: const Text('Ver el contrato'),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                  ],
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16), backgroundColor: Colors.green[700], foregroundColor: Colors.white),
                    onPressed: _listo && !_trabajando ? _concretar : null,
                    icon: _trabajando
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.verified),
                    label: Text(_trabajando ? 'Guardando…' : 'Firmar y guardar en el expediente'),
                  ),
                ],
              ),
      ),
    );
  }
}
