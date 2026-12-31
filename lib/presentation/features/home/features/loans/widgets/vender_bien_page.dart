import 'dart:convert';
import 'dart:typed_data';
import 'package:casa_empenio_pe/presentation/app/utils/selector_fecha_emision.dart';
import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/contrato_compraventa.dart';
import 'package:casa_empenio_pe/presentation/app/utils/custom_image_picker.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:casa_empenio_pe/presentation/features/auth/auth.dart';
import 'package:casa_empenio_pe/presentation/features/home/features/loans/blocs/loans_bloc/loans_bloc.dart';
import 'package:casa_empenio_pe/presentation/features/home/features/loans/widgets/contrato_venta_firma_page.dart';
import 'package:casa_empenio_pe/presentation/features/home/features/loans/widgets/payment_loan_dialog_client.dart';
import 'package:casa_empenio_pe/presentation/features/home/features/loans/widgets/venta_autorizada_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

/// Resultado de la pantalla: 'RECOJO' (el cliente recoge su bien),
/// 'VENDIDO' (se registró la venta) o null (se canceló).
class VenderBienPage extends StatefulWidget {
  const VenderBienPage({super.key, required this.prestamo});

  final LoansEntity prestamo;

  @override
  State<VenderBienPage> createState() => _VenderBienPageState();
}

enum _Doc { contrato, proforma, boleta }

class _VenderBienPageState extends State<VenderBienPage> {
  bool _venta = false;
  _Doc _doc = _Doc.contrato;
  int _diasBoleta = 0;
  bool _buscando = false;
  bool _guardando = false;
  String? _error;

  final _dni = TextEditingController();
  final _nombre = TextEditingController();
  final _domicilio = TextEditingController();
  final _celular = TextEditingController();
  final _adelanto = TextEditingController();
  final _cochera = TextEditingController();
  bool _parcial = false;
  DateTime _fechaLimite = DateTime.now().add(const Duration(days: 15));
  late final TextEditingController _precio;

  // Datos del producto (se pueden corregir al vender).
  late Map<String, String> _prod;
  bool _prodEditado = false;
  String _dniBuscado = '';
  bool _autoLlenado = false;
  String? _aviso;

  /// Un préstamo que ya está en VENTA (se vendió un bien o está adjudicado) pasa directo a vender: sin «Recojo».
  bool get _yaEnVenta => widget.prestamo.estado == 'VENTA';

  List<WarrantyEntity> get _bienes => widget.prestamo.bienesGarantia ?? [];

  bool get _yaVencio {
    final f = DateTime.tryParse(widget.prestamo.fechaPago ?? '');
    if (f == null) return true;
    return !f.toLocal().isAfter(DateTime.now());
  }

  Future<void> _pedirVenta() async {
    if (!_yaVencio || _diasDejado < 60) {
      final texto = !_yaVencio
          ? 'Aún no venció este préstamo.\n\n¿Está seguro que desea vender el bien?'
          : 'Hace solo $_diasDejado días que el cliente dejó el bien o hizo su último pago (menos de 60 cumplidos).\n\n¿Está seguro que desea vender el bien?';
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('¿Vender antes de tiempo?'),
          content: Text(texto),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('No, volver')),
            ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Sí, vender')),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (mounted) setState(() => _venta = true);
  }

  /// Días cumplidos desde que el cliente dejó el bien (de aquí se cuentan los 60 días de adjudicación).
  int get _diasDejado {
    var f = DateTime.tryParse(widget.prestamo.fecha ?? '') ?? DateTime.tryParse(widget.prestamo.createdAt ?? '') ?? DateTime.tryParse(widget.prestamo.fechaPago ?? '');
    // Si el cliente hizo un pago después, los 60 días se cuentan desde el último pago
    for (final pg in widget.prestamo.pagos ?? const <PayEntity>[]) {
      final d = DateTime.tryParse(pg.fecha ?? '');
      if (d != null && (f == null || d.isAfter(f))) f = d;
    }
    if (f == null) return 0;
    final d = DateTime.now().difference(f.toLocal()).inDays;
    return d < 0 ? 0 : d;
  }

  int get _diasVencido {
    final f = DateTime.tryParse(widget.prestamo.fechaPago ?? '');
    if (f == null) return 0;
    final d = DateTime.now().difference(f.toLocal()).inDays;
    return d < 0 ? 0 : d;
  }

  @override
  void initState() {
    super.initState();
    if (_yaEnVenta) _venta = true;
    final val = _bienes.fold<int>(0, (a, b) => a + (b.valorizacion ?? 0));
    final deuda = (double.tryParse(widget.prestamo.monto ?? '') ?? 0) +
        (double.tryParse(widget.prestamo.ganancia ?? '') ?? 0);
    final sugerido = val > 0 ? val.toDouble() : deuda;
    _precio = TextEditingController(
        text: sugerido > 0 ? sugerido.toStringAsFixed(2) : '');
    final b = _bienes.isNotEmpty ? _bienes.first : null;
    _prod = {
      'descripcion': _bienes
          .map((e) => (e.description ?? '').trim())
          .where((e) => e.isNotEmpty)
          .join(' + '),
      'marca': (b?.marca ?? '').trim(),
      'modelo': (b?.modelo ?? '').trim(),
      'color': (b?.color ?? '').trim(),
      'serie': (b?.serie ?? '').trim(),
      'placa': (b?.placa ?? '').trim(),
    };
  }

  @override
  void dispose() {
    _dni.dispose();
    _nombre.dispose();
    _domicilio.dispose();
    _celular.dispose();
    _adelanto.dispose();
    _cochera.dispose();
    _precio.dispose();
    super.dispose();
  }

  /// Busca primero en los clientes del sistema y, si no está, en RENIEC/SUNAT.
  Future<void> _buscarDni({bool auto = false}) async {
    final dni = _dni.text.trim();
    if (dni.length != 8 && dni.length != 11) {
      if (!auto) setState(() => _error = 'Escriba el DNI (8 dígitos) o RUC (11)');
      return;
    }
    if (auto && dni == _dniBuscado) return;
    _dniBuscado = dni;
    setState(() {
      _buscando = true;
      _error = null;
      _aviso = null;
    });
    final repo = context.read<CustomerRepository>();
    final sucursal = context.read<Preferences>().token?.sucursal?.id ?? 1;

    String? nombre;
    String? domicilio;
    String? celular;
    String origen = '';

    final local =
        await repo.getCustomerByDni(dni: dni, userId: null, sucursal: sucursal);
    local.fold((_) {}, (c) {
      final n = c.customerFullName.trim();
      if (n.isNotEmpty && n != 'null') {
        nombre = n;
        domicilio = (c.domicilio ?? '').trim();
        celular = (c.celular ?? '').trim();
        origen = 'del sistema';
      }
    });

    if (nombre == null) {
      final r = await repo.getCustomerSunatByDni(dni: dni);
      r.fold((_) {}, (c) {
        final n = c.customerFullName.trim();
        if (n.isNotEmpty) {
          nombre = n;
          domicilio = (c.domicilio?.direccion ?? '').trim();
          origen = 'de RENIEC/SUNAT';
        }
      });
    }
    if (!mounted || _dni.text.trim() != dni) return;

    setState(() {
      _buscando = false;
      if (nombre != null) {
        _nombre.text = nombre!;
        if ((domicilio ?? '').isNotEmpty || _domicilio.text.trim().isEmpty) {
          _domicilio.text = domicilio ?? '';
        }
        if ((celular ?? '').isNotEmpty && _celular.text.trim().isEmpty) _celular.text = celular!;
        _autoLlenado = true;
        _aviso = 'Datos $origen. Puede corregirlos si hace falta.';
      } else {
        _autoLlenado = false;
        _aviso =
            'No se encontró este documento. Escriba el nombre y el domicilio a mano.';
      }
    });
  }

  Future<void> _editarProducto() async {
    final ctl = {
      for (final e in _prod.entries) e.key: TextEditingController(text: e.value)
    };
    const etiquetas = {
      'descripcion': 'Descripción (ej. Televisor, Moto lineal)',
      'marca': 'Marca',
      'modelo': 'Modelo',
      'color': 'Color',
      'serie': 'Serie / IMEI / Chasis',
      'placa': 'Placa (si es vehículo)',
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Editar datos del producto'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final k in etiquetas.keys)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: ctl[k],
                    maxLines: k == 'descripcion' ? 3 : 1,
                    minLines: 1,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                        labelText: etiquetas[k],
                        border: const OutlineInputBorder(),
                        isDense: true),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Guardar')),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() {
        for (final k in ctl.keys) {
          _prod[k] = ctl[k]!.text.trim();
        }
        _prodEditado = true;
      });
    }
    for (final c in ctl.values) {
      c.dispose();
    }
  }

  Widget _productoCard() {
    final filas = <(String, String)>[
      ('Descripción', _prod['descripcion'] ?? ''),
      ('Marca', _prod['marca'] ?? ''),
      ('Modelo', _prod['modelo'] ?? ''),
      ('Color', _prod['color'] ?? ''),
      ('Serie', _prod['serie'] ?? ''),
      if ((_prod['placa'] ?? '').isNotEmpty) ('Placa', _prod['placa']!),
    ];
    final faltan = (_prod['modelo'] ?? '').isEmpty ||
        (_prod['color'] ?? '').isEmpty ||
        (_prod['serie'] ?? '').isEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Producto que se vende',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                OutlinedButton.icon(
                  onPressed: _editarProducto,
                  icon: const Icon(Icons.edit, size: 16),
                  label: const Text('Editar'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final f in filas)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Text.rich(TextSpan(children: [
                  TextSpan(
                      text: '${f.$1}: ',
                      style: const TextStyle(color: Colors.black54)),
                  TextSpan(
                      text: f.$2.isEmpty ? '— falta —' : f.$2,
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: f.$2.isEmpty ? Colors.orange[800] : null)),
                ])),
              ),
            if (faltan)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Faltan datos. Toque Editar para completarlos antes de imprimir.',
                    style: TextStyle(fontSize: 12, color: Colors.orange)),
              ),
            if (_prodEditado)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Corregido para esta venta.',
                    style: TextStyle(fontSize: 12, color: Colors.green)),
              ),
          ],
        ),
      ),
    );
  }

  DatosContrato _datos(double precio) {
    final b = _bienes.isNotEmpty ? _bienes.first : null;
    final vehiculo = (b?.motor ?? '').isNotEmpty || (_prod['placa'] ?? '').isNotEmpty;
    final desc = _prod['descripcion'] ?? '';
    return DatosContrato(
      empresaCompra: false,
      representante: representanteDe(context),
      esVehiculo: vehiculo,
      nombre: _nombre.text,
      dni: _dni.text,
      domicilio: _domicilio.text,
      celular: _celular.text.trim(),
      descripcion: desc,
      marca: _prod['marca'] ?? '',
      modelo: _prod['modelo'] ?? '',
      color: _prod['color'] ?? '',
      serie: _prod['serie'] ?? '',
      placa: _prod['placa'] ?? '',
      motor: b?.motor ?? '',
      carroceria: b?.carroceria ?? '',
      anio: b?.anio?.toString() ?? '',
      clase: 'Vehículo menor',
      estado: b?.estado ?? '',
      precio: precio,
      ciudad: 'Atalaya',
      fecha: DateTime.now(),
      adelanto: _adelantoValor(precio),
      fechaLimite: _adelantoValor(precio) != null ? _fechaLimite : null,
      cocheraDia: _adelantoValor(precio) != null ? double.tryParse(_cochera.text.replaceAll(',', '.')) : null,
    );
  }

  double? _adelantoValor(double precio) {
    if (!(_parcial && _doc == _Doc.contrato)) return null;
    final a = double.tryParse(_adelanto.text.replaceAll(',', '.'));
    if (a == null || a <= 0 || a >= precio) return null;
    return a;
  }

  Future<void> _vender() async {
    final papel = _papel && _doc == _Doc.contrato && !_parcial;
    _papel = false;
    final precio = double.tryParse(_precio.text.replaceAll(',', '.'));
    if (_dni.text.trim().isEmpty) {
      setState(() => _error = 'Falta el DNI o RUC de quien compra');
      return;
    }
    if (_nombre.text.trim().isEmpty) {
      setState(() => _error = 'Falta el nombre de quien compra. Si el DNI no se encontró, escríbalo a mano.');
      return;
    }
    if (_celular.text.trim().isNotEmpty && _celular.text.trim().length != 9) {
      setState(() => _error = 'El celular debe tener 9 dígitos (o déjelo vacío)');
      return;
    }
    if ((_prod['descripcion'] ?? '').isEmpty) {
      setState(() => _error = 'Falta la descripción del producto. Toque Editar.');
      return;
    }
    if (precio == null || precio <= 0) {
      setState(() => _error = 'Escriba el precio de venta');
      return;
    }
    if (_parcial && _doc == _Doc.contrato) {
      final a = double.tryParse(_adelanto.text.replaceAll(',', '.'));
      if (a == null || a <= 0 || a >= precio) {
        setState(() => _error = 'El adelanto debe ser mayor a 0 y menor al precio (S/. ${precio.toStringAsFixed(2)})');
        return;
      }
      if (!_fechaLimite.isAfter(DateTime.now().subtract(const Duration(days: 1)))) {
        setState(() => _error = 'La fecha límite para cancelar el saldo debe ser de hoy en adelante');
        return;
      }
    }
    final datos = _datos(precio);

    // La proforma de un bien con código SÍ vende: registra la venta, mueve la caja y liquida el préstamo (como la boleta).
    // Solo se ve la cotización sin vender con el botón «Solo ver cotización».
    if (_doc == _Doc.proforma && !_soloCotizar) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Vender con proforma'),
          content: Text('Se registrará la venta de S/ ${precio.toStringAsFixed(2)} a ${_nombre.text.trim()} (DNI ${_dni.text.trim()}), entrará a caja y el préstamo quedará liquidado.\n\n¿Continuar?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sí, vender')),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (_doc == _Doc.proforma && _soloCotizar) {
      _soloCotizar = false;
      abrirVistaPdf(
        context,
        titulo: 'Proforma (cotización)',
        archivo: 'Proforma_${_nombre.text.trim().replaceAll(' ', '_')}.pdf',
        build: () => crearProformaPdf(datos),
      );
      return;
    }

    if (_bienes.isEmpty) {
      setState(() => _error = 'Este préstamo no tiene bienes registrados');
      return;
    }

    var fotosPapel = <XFile>[];
    if (papel) {
      final f = await _pedirFotosPapel(precio);
      if (f == null || !mounted) return;
      fotosPapel = f;
    }

    final auth = context.read<AuthBloc>().state as Authenticated;
    final prefs = context.read<Preferences>();
    final repo = context.read<SalesRepository>();

    setState(() {
      _guardando = true;
      _error = null;
    });

    // Reparte el precio entre los bienes (el resto va al primero).
    final n = _bienes.length;
    final parte = (precio / n * 100).floorToDouble() / 100;
    final primero = double.parse((precio - parte * (n - 1)).toStringAsFixed(2));
    final detalles = <Map<String, dynamic>>[
      for (var i = 0; i < n; i++)
        {
          'cantidad': 1,
          'precio': i == 0 ? primero : parte,
          'bienGarantiaId': _bienes[i].id,
          'bienTemporal': null,
          'gastoAdicional': 0,
          'observaciones':
              'Préstamo N° ${widget.prestamo.codigoFormateado ?? widget.prestamo.codigo}'
              '${i == 0 && _prodEditado ? ' · ${[for (final k in ['descripcion', 'marca', 'modelo', 'color', 'serie', 'placa']) if ((_prod[k] ?? '').isNotEmpty) '${k.toUpperCase()}: ${_prod[k]}'].join(', ')}' : ''}',
        }
    ];

    final partes = _nombre.text.trim().split(RegExp(r'\s+'));
    final nombres = partes.first;
    final apellidos = partes.length > 1 ? partes.sublist(1).join(' ') : '-';

    final payloadVenta = <String, dynamic>{
      'detalleVentaDto': detalles,
      'total': precio,
      'nombres': nombres,
      'apellidos': apellidos,
      'direccion': _domicilio.text.trim().isEmpty ? '-' : _domicilio.text.trim(),
      'dni': _dni.text.trim(),
      if (_celular.text.trim().isNotEmpty) 'celular': _celular.text.trim(),
      'usuarioId': auth.user?.id ?? 1,
      'sucursalId': prefs.token?.sucursal?.id ?? 1,
      'documento': _doc == _Doc.contrato ? 'CONTRATO_PRIVADO' : _doc == _Doc.proforma ? 'PROFORMA' : 'BOLETA',
      'prestamoCodigo': widget.prestamo.codigo,
      if (datos.parcial) 'adelanto': datos.adelanto,
      if (datos.parcial) 'fechaLimite': DateFormat('yyyy-MM-dd').format(_fechaLimite),
      if (datos.parcial && (datos.cocheraDia ?? 0) > 0) 'cocheraDia': datos.cocheraDia,
    };

    // Contrato privado: la venta se concreta con firma + huella del comprador.
    if (_doc == _Doc.contrato && !papel) {
      setState(() => _guardando = false);
      final ok = await Navigator.push<bool>(
        context,
        MaterialPageRoute<bool>(
          builder: (_) => ContratoVentaFirmaPage(
            datos: datos,
            payloadVenta: payloadVenta,
            prestamoCodigo: widget.prestamo.codigo,
          ),
        ),
      );
      if (ok == true && mounted) Navigator.pop(context, 'VENDIDO');
      return;
    }

    final ventaId = await repo.registrarVenta(payloadVenta);

    if (!mounted) return;
    if (ventaId == null) {
      setState(() {
        _guardando = false;
        _error = 'No se pudo registrar la venta. Revise que la caja esté abierta e intente de nuevo.';
      });
      return;
    }

    var aviso = 'Venta registrada y enlazada a ${_nombre.text.trim()}';
    if (_doc == _Doc.boleta) {
      final ok = await repo.emitirBoleta(ventaId, fecha: fechaEmisionParaEnviar(_diasBoleta));
      aviso = ok
          ? 'Venta registrada y boleta emitida'
          : 'Venta registrada, pero la boleta no se pudo emitir. Reintente desde Ventas';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(aviso)));

    setState(() {
      _guardando = false;
      _vendido = true;
    });
    // Contrato firmado en papel: las fotos del contrato se anexan al expediente (la venta ya quedó en caja y el préstamo cerrado).
    if (papel) {
      try {
        final bytes = <Uint8List>[for (final f in fotosPapel) await f.readAsBytes()];
        final pdfPapel = await crearPdfDeFotos(bytes, titulo: 'Contrato de venta firmado en papel', detalle: 'Venta N° $ventaId · ${_nombre.text.trim()} · DNI ${_dni.text.trim()} · S/ ${precio.toStringAsFixed(2)} · Préstamo ${widget.prestamo.codigo}');
        final fallo = await repo.guardarContratoVenta({
          'tipo': 'VENTA_PAPEL',
          'ventaId': ventaId,
          'prestamoCodigo': widget.prestamo.codigo,
          'compradorNombre': _nombre.text.trim(),
          'compradorDni': _dni.text.trim(),
          'precio': precio,
          'pdfBase64': base64Encode(pdfPapel),
          'usuarioId': auth.user?.id ?? 1,
        });
        if (!mounted) return;
        if (fallo != null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.orange, content: Text('Venta registrada, pero las fotos no se anexaron al expediente: $fallo. Adjúntalas después desde el expediente.')));
        }
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.orange, content: Text('Venta registrada, pero las fotos no se anexaron al expediente ($e).')));
      }
    }
    // La venta ya quedó registrada: se muestra la proforma como comprobante.
    if (_doc == _Doc.proforma) {
      // Se guarda en el historial y se anexa al expediente del préstamo (a quién se vendió, precio y el PDF).
      final bytes = await crearProformaPdf(datos, vendida: true);
      final fallo = await repo.guardarContratoVenta({
        'tipo': 'PROFORMA',
        'ventaId': ventaId,
        'prestamoCodigo': widget.prestamo.codigo,
        'compradorNombre': _nombre.text.trim(),
        'compradorDni': _dni.text.trim(),
        'precio': precio,
        'pdfBase64': base64Encode(bytes),
        'usuarioId': auth.user?.id ?? 1,
      });
      if (!mounted) return;
      if (fallo != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          backgroundColor: Colors.orange,
          content: Text('Venta registrada, pero la proforma no se anexó al expediente: $fallo'),
        ));
      }
      await abrirVistaPdf(
        context,
        titulo: 'Proforma (venta registrada)',
        archivo: 'Proforma_${_nombre.text.trim().replaceAll(' ', '_')}.pdf',
        build: () async => bytes,
      );
      if (!mounted) return;
    }
    Navigator.pop(context, 'VENDIDO');
  }

  bool _vendido = false;
  bool _soloCotizar = false;
  bool _papel = false;

  /// El cliente ya firmó el contrato en papel y se fue: se piden las fotos del contrato firmado (1 a 3).
  Future<List<XFile>?> _pedirFotosPapel(double precio) async {
    var fotos = <XFile>[];
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Contrato firmado en papel'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                'Se registrará la venta de S/ ${precio.toStringAsFixed(2)} a ${_nombre.text.trim()} (DNI ${_dni.text.trim()}): entrará a caja, el préstamo quedará cerrado y las fotos del contrato firmado se guardarán en el expediente.\n\nToma foto del contrato con la firma y la huella (mínimo 1, máximo 3).',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 10),
              CustomImagePicker(onImagesSelected: (x) => set(() => fotos = x ?? []), initialSelectedPhotos: fotos, limit: 3),
              if (fotos.isEmpty) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Sin foto no se puede registrar.', style: TextStyle(fontSize: 12, color: Colors.red))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: fotos.isEmpty ? null : () => Navigator.pop(c, true), child: const Text('Registrar la venta')),
          ],
        ),
      ),
    );
    return ok == true && fotos.isNotEmpty ? fotos : null;
  }

  Widget _resumen() {
    final p = widget.prestamo;
    final cli = p.cliente;
    final venc = DateTime.tryParse(p.fechaPago ?? '');
    final deuda = (double.tryParse(p.monto ?? '') ?? 0) +
        (double.tryParse(p.ganancia ?? '') ?? 0);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Préstamo N° ${p.codigoFormateado ?? p.codigo}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 4),
            if (cli != null) Text('Cliente: ${cli.nombres ?? ''} ${cli.apellidos ?? ''}'),
            for (final b in _bienes)
              Text('• ${b.description ?? ''}${(b.serie ?? '').isNotEmpty ? ' · Serie ${b.serie}' : ''}'),
            const SizedBox(height: 4),
            Text(
              venc == null
                  ? 'Vencido'
                  : !_yaVencio
                      ? 'Vence el ${DateFormat('dd/MM/yyyy').format(venc.toLocal())} (aún vigente)'
                      : 'Venció el ${DateFormat('dd/MM/yyyy').format(venc.toLocal())} · hace $_diasVencido días',
              style: TextStyle(
                color: !_yaVencio ? Colors.blue[800] : _diasDejado >= 60 ? Colors.red[700] : Colors.orange[800],
                fontWeight: FontWeight.w600,
              ),
            ),
            Text('Deuda total: S/. ${deuda.toStringAsFixed(2)}'),
            Text('Hace $_diasDejado días que el cliente dejó el bien o hizo su último pago (el plazo de adjudicación es de 60 días cumplidos).', style: const TextStyle(fontSize: 12, color: Colors.black54)),
            if (_yaVencio && _diasDejado < 60)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Aún no se cumplen 60 días desde que dejó el bien o su último pago. Se le pedirá confirmar.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _eleccion() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('¿Qué se hace con este bien?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 18),
                backgroundColor: Colors.green[700],
                foregroundColor: Colors.white),
            onPressed: _pedirVenta,
            icon: const Icon(Icons.sell),
            label: const Text('VENTA  (se lo vendemos a alguien)',
                style: TextStyle(fontSize: 15)),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 18),
                backgroundColor: Colors.teal[700],
                foregroundColor: Colors.white),
            onPressed: () async {
              await Navigator.push<bool>(
                context,
                MaterialPageRoute<bool>(
                  builder: (_) => VentaAutorizadaPage(prestamo: widget.prestamo),
                ),
              );
              if (mounted) Navigator.pop(context, 'VENDIDO');
            },
            icon: const Icon(Icons.verified_user),
            label: const Text('VENTA CON AUTORIZACIÓN DEL CLIENTE\n(el cliente nos pidió venderlo)',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 14)),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 18)),
            onPressed: () => Navigator.pop(context, 'RECOJO'),
            icon: const Icon(Icons.handshake),
            label: const Text('RECOJO  (el cliente lo recoge y paga)',
                style: TextStyle(fontSize: 15)),
          ),
        ],
      );

  Widget _formVenta() {
    const docs = {
      _Doc.contrato: ('Contrato privado', Icons.description),
      _Doc.proforma: ('Proforma', Icons.request_quote),
      _Doc.boleta: ('Boleta', Icons.receipt_long),
    };
    const guardaVenta = true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('1. ¿Qué documento?',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final e in docs.entries)
              ChoiceChip(
                avatar: Icon(e.value.$2, size: 18),
                label: Text(e.value.$1),
                selected: _doc == e.key,
                onSelected: (_) => setState(() => _doc = e.key),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          switch (_doc) {
            _Doc.contrato => 'Contrato digital: el comprador firma y pone su huella, la empresa firma, y el contrato queda guardado en el expediente del préstamo. La venta se registra al concretar.',
            _Doc.proforma => 'Registra la venta con precio y DNI del comprador, entra a caja, liquida el préstamo y guarda la proforma en el expediente de este código (sin boleta electrónica).',
            _Doc.boleta => 'Registra la venta y emite la boleta electrónica.',
          },
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
        if (_doc == _Doc.boleta) ...[
          const SizedBox(height: 8),
          SelectorFechaEmision(dias: _diasBoleta, onChanged: (v) => setState(() => _diasBoleta = v)),
        ],
        const SizedBox(height: 16),
        const Text('2. ¿Quién compra?',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _dni,
                keyboardType: TextInputType.number,
                maxLength: 11,
                onChanged: (v) {
                  final t = v.trim();
                  if (t.length == 8 || t.length == 11) {
                    _buscarDni(auto: true);
                  } else if (_dniBuscado.isNotEmpty) {
                    setState(() {
                      _dniBuscado = '';
                      _aviso = null;
                      if (_autoLlenado) {
                        _nombre.clear();
                        _domicilio.clear();
                        _autoLlenado = false;
                      }
                    });
                  }
                },
                decoration: const InputDecoration(
                    labelText: 'DNI o RUC',
                    border: OutlineInputBorder(),
                    isDense: true,
                    counterText: ''),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)), // el tema pone ancho infinito: dentro de una fila rompe la pantalla
              onPressed: _buscando ? null : _buscarDni,
              child: _buscando
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Buscar'),
            ),
          ],
        ),
        if (_aviso != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_aviso!,
                style: TextStyle(
                    fontSize: 12,
                    color: _aviso!.startsWith('No se') ? Colors.orange[800] : Colors.green[700])),
          ),
        const SizedBox(height: 10),
        TextField(
          controller: _nombre,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
              labelText: 'Nombre completo',
              border: OutlineInputBorder(),
              isDense: true),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _domicilio,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
              labelText: 'Domicilio',
              border: OutlineInputBorder(),
              isDense: true),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _celular,
          keyboardType: TextInputType.phone,
          maxLength: 9,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
              labelText: 'Celular del comprador (9 dígitos)',
              counterText: '',
              border: OutlineInputBorder(),
              isDense: true),
        ),
        const SizedBox(height: 16),
        const Text('3. Producto',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        _productoCard(),
        const SizedBox(height: 16),
        const Text('4. Precio de venta',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        TextField(
          controller: _precio,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
              prefixText: 'S/. ',
              border: OutlineInputBorder(),
              isDense: true),
        ),
        if (_doc == _Doc.contrato) ...[
          const SizedBox(height: 16),
          const Text('5. ¿Cómo paga el cliente?',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Pago total'),
                selected: !_parcial,
                onSelected: (_) => setState(() => _parcial = false),
              ),
              ChoiceChip(
                label: const Text('Deja adelanto (pago parcial)'),
                selected: _parcial,
                onSelected: (_) => setState(() => _parcial = true),
              ),
            ],
          ),
          if (_parcial) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _adelanto,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Adelanto que deja ahora',
                  prefixText: 'S/. ',
                  border: OutlineInputBorder(),
                  isDense: true),
            ),
            const SizedBox(height: 10),
            const Text('¿En cuánto tiempo cancela el resto y recoge el bien?'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final d in const [7, 15, 30])
                  ActionChip(
                    label: Text('$d días'),
                    onPressed: () => setState(() =>
                        _fechaLimite = DateTime.now().add(Duration(days: d))),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.event, size: 16),
                  label: const Text('Elegir fecha'),
                  onPressed: () async {
                    final r = await showDatePicker(
                      context: context,
                      initialDate: _fechaLimite,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (r != null) setState(() => _fechaLimite = r);
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _cochera,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Cochera y cuidado por día de retraso (opcional)',
                  helperText: 'Si pasa la fecha límite, el comprador paga esto por cada día. Vacío = "el monto que acuerden".',
                  helperMaxLines: 2,
                  prefixText: 'S/. ',
                  border: OutlineInputBorder(),
                  isDense: true),
            ),
            const SizedBox(height: 6),
            Builder(builder: (_) {
              final precio = double.tryParse(_precio.text.replaceAll(',', '.')) ?? 0;
              final a = double.tryParse(_adelanto.text.replaceAll(',', '.')) ?? 0;
              final saldo = precio - a;
              return Text(
                'Cancela el saldo${saldo > 0 && a > 0 ? ' de S/. ${saldo.toStringAsFixed(2)}' : ''} '
                'hasta el ${DateFormat('dd/MM/yyyy').format(_fechaLimite)}.\n'
                'El bien queda reservado y sale del almacén. Al volver a cancelar se firma una constancia.',
                style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.blue),
              );
            }),
          ],
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: const TextStyle(color: Colors.red)),
        ],
        const SizedBox(height: 18),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: _guardando ? null : _vender,
          icon: Icon(guardaVenta ? Icons.check_circle : Icons.picture_as_pdf),
          label: Text(guardaVenta
              ? (_doc == _Doc.contrato ? (_parcial ? 'Continuar a firmar (con adelanto)' : 'Continuar a firmar el contrato') : 'Vender y emitir boleta')
              : 'Vender y emitir proforma'),
        ),
        if (_doc == _Doc.contrato && !_parcial)
          OutlinedButton.icon(
            onPressed: _guardando ? null : () { _papel = true; _vender(); },
            icon: const Icon(Icons.edit_document),
            label: const Text('Ya firmó en papel (el cliente ya se fue)'),
          ),
        if (_doc == _Doc.proforma)
          TextButton.icon(
            onPressed: _guardando ? null : () { _soloCotizar = true; _vender(); },
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('Solo ver cotización (no vende)'),
          ),
        TextButton(
          onPressed: _guardando
              ? null
              : () => _yaEnVenta ? Navigator.pop(context, _vendido ? 'VENDIDO' : null) : setState(() => _venta = false),
          child: const Text('Volver'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Si ya se vendió con contrato, al volver del PDF se cierra la pantalla.
    return WillPopScope(
      onWillPop: () async {
        Navigator.pop(context, _vendido ? 'VENDIDO' : null);
        return false;
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Vender o recoger')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
          children: [
            _resumen(),
            const SizedBox(height: 16),
            if (_venta)
              _formVenta()
            else
              _eleccion(),
          ],
        ),
      ),
    );
  }
}

/// Punto de entrada: pregunta Venta o Recojo para un préstamo vencido.
/// Devuelve true si algo cambió (hay que refrescar la lista).
Future<bool> abrirVenderBien(
  BuildContext context,
  LoansEntity prestamo,
  LoansBloc bloc,
) async {
  final r = await Navigator.push<String>(
    context,
    MaterialPageRoute<String>(
      builder: (_) => VenderBienPage(prestamo: prestamo),
    ),
  );
  if (r == 'VENDIDO') return true;
  if (r == 'RECOJO' && context.mounted) {
    final pagado = await showDialog<bool>(
      barrierDismissible: false,
      context: context,
      builder: (_) => BlocProvider.value(
        value: bloc,
        child: PaymentLoanDialogClient(nroPrestamo: prestamo.codigo),
      ),
    );
    return pagado ?? true;
  }
  return false;
}
