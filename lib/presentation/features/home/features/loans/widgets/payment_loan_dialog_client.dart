import 'package:casa_empenio_pe/presentation/features/home/features/loans/widgets/renew_interest_dialog.dart';
import 'dart:io';

import 'package:casa_empenio_pe/data/remoto/http_loans_repository.dart' show ultimoErrorPago, ultimaRenovacionCodigo, ultimaRenovacionEnEspera;
import 'package:casa_empenio_pe/domain/loans/loans_repository.dart';

import 'package:casa_empenio_pe/presentation/app/assets/assets.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/acuerdo_pago.dart';
import 'package:casa_empenio_pe/presentation/app/utils/custom_image_picker.dart';
import 'package:casa_empenio_pe/presentation/app/utils/utils.dart';
import 'package:casa_empenio_pe/presentation/app/widgets/widgets.dart';
import 'package:casa_empenio_pe/presentation/features/auth/auth.dart';
import 'package:casa_empenio_pe/presentation/features/home/features/loans/blocs/loans_bloc/loans_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

class PaymentLoanDialogClient extends StatefulWidget {
  const PaymentLoanDialogClient({
    super.key,
    required this.nroPrestamo,
  });
  final int? nroPrestamo;

  @override
  State<PaymentLoanDialogClient> createState() =>
      _PaymentLoanDialogClientState();
}

class _PaymentLoanDialogClientState extends State<PaymentLoanDialogClient> {
  final montoCtrl = TextEditingController();
  List<XFile>? selectedPhotosLiquidar = [];

  bool liquidar = false;
  bool renovarCapital = false;
  /// Renovación en espera de este préstamo (el cliente dijo que pagará más): minutosRestantes, capitalPendiente...
  Map<String, dynamic>? espera;
  /// Mora/interés que se puede perdonar antes de cobrar (lo da el servidor)
  Map<String, dynamic>? mora;
  bool actuandoEspera = false;
  double restante = 0;
  bool efectivo = true;
  String medioPago = 'EFECTIVO';
  String? banco;
  final otroBancoCtrl = TextEditingController();

  static const _medios = <String, String>{
    'EFECTIVO': '💵 Efectivo',
    'DEPOSITO': '🏦 Depósito',
    'YAPE': '📱 Yape',
    'PLIN': '📱 Plin',
    'OTRO': '➕ Otro',
  };
  static const _bancos = [
    'BCP',
    'Interbank',
    'BBVA',
    'Scotiabank',
    'Caja Huancayo',
    'Banco de la Nación',
    'Otro banco',
  ];

  String? get _bancoFinal {
    if (medioPago != 'DEPOSITO') return null;
    if (banco == 'Otro banco') {
      final t = otroBancoCtrl.text.trim();
      return t.isEmpty ? null : t;
    }
    return banco;
  }

  bool get _medioValido => medioPago != 'DEPOSITO' || _bancoFinal != null;

  @override
  void initState() {
    super.initState();
    if (widget.nroPrestamo != null) {
      context.read<LoansBloc>().add(GetDetailsLoan(widget.nroPrestamo!));
      _cargarEspera();
      _cargarMora();
    }
  }

  Future<void> _cargarMora() async {
    final m = await context.read<LoansRepository>().estadoMora(widget.nroPrestamo!);
    if (mounted) setState(() => mora = m);
  }

  /// Pregunta cuánto y por qué se perdona, lo registra y recarga el préstamo (el interés pendiente baja)
  Future<void> _perdonarMora(String userId, double interesPend, double sugerido) async {
    final monto = TextEditingController(text: sugerido.toStringAsFixed(2));
    final motivo = TextEditingController(text: 'Mora de días vencidos');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Perdonar mora'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Interés y mora pendientes: S/ ${interesPend.toStringAsFixed(2)}.\nLo que perdones se resta del interés: después el cliente paga el interés que queda y se renueva con el capital exacto.', style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 8),
          TextField(controller: monto, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Monto a perdonar (S/)')),
          TextField(controller: motivo, maxLength: 100, decoration: const InputDecoration(labelText: 'Motivo')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Perdonar')),
        ],
      ),
    );
    final m = double.tryParse(monto.text.replaceAll(',', '.')) ?? 0;
    final txt = motivo.text.trim();
    monto.dispose();
    motivo.dispose();
    if (ok != true || !mounted) return;
    final repo = context.read<LoansRepository>();
    final hecho = await repo.perdonarMora(prestamoId: widget.nroPrestamo!, userId: userId, monto: m, motivo: txt);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(hecho ? 'Mora perdonada: S/ ${m.toStringAsFixed(2)}' : (ultimoErrorPago ?? 'No se pudo perdonar'))));
    if (hecho) {
      context.read<LoansBloc>().add(GetDetailsLoan(widget.nroPrestamo!));
      await _cargarMora();
    }
  }

  Future<void> _deshacerPerdon(String userId) async {
    final repo = context.read<LoansRepository>();
    final hecho = await repo.revertirPerdonMora(prestamoId: widget.nroPrestamo!, userId: userId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(hecho ? 'Perdón deshecho: el interés volvió a como estaba' : (ultimoErrorPago ?? 'No se pudo deshacer'))));
    if (hecho) {
      context.read<LoansBloc>().add(GetDetailsLoan(widget.nroPrestamo!));
      await _cargarMora();
    }
  }

  Widget _moraCard(String userId, double interesPend, double montoEscrito, double deuda) {
    final perdonado = ((mora?['perdonadoTotal'] as num?) ?? 0).toDouble();
    final unDia = ((mora?['moraUnDia'] as num?) ?? (deuda * 0.01)).toDouble();
    // Si el cliente va a pagar un poco menos que el interés, se sugiere perdonar justo la diferencia
    final diferencia = montoEscrito > 0.005 && montoEscrito + 0.005 < interesPend ? interesPend - montoEscrito : 0.0;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.orange.shade200)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Interés y mora pendientes: S/ ${interesPend.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
        if (perdonado > 0.005) Text('Ya se perdonó S/ ${perdonado.toStringAsFixed(2)} de mora en este préstamo.', style: const TextStyle(fontSize: 11)),
        Wrap(spacing: 6, children: [
          TextButton.icon(
            style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 30)),
            icon: const Icon(Icons.volunteer_activism, size: 16),
            label: Text(diferencia > 0 ? 'Perdonar S/ ${diferencia.toStringAsFixed(2)} (lo que falta)' : 'Perdonar mora…', style: const TextStyle(fontSize: 12)),
            onPressed: () => _perdonarMora(userId, interesPend, diferencia > 0 ? diferencia : unDia.clamp(0, interesPend).toDouble()),
          ),
          if (perdonado > 0.005)
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 30)),
              onPressed: () => _deshacerPerdon(userId),
              child: const Text('Deshacer perdón', style: TextStyle(fontSize: 12, color: Colors.red)),
            ),
        ]),
      ]),
    );
  }

  Future<void> _cargarEspera() async {
    final e = await context.read<LoansRepository>().estadoEsperaRenovacion(widget.nroPrestamo!);
    if (mounted) setState(() => espera = e);
  }

  /// Antes de renovar: ¿renueva ya o el cliente va a pagar algo más? Devuelve 'ahora', 'esperar' o null (cancelar).
  Future<String?> _preguntarRenovar(double cobrado, double capital) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Renovar ahora?'),
        content: Text(
          'El cliente paga S/ ${cobrado.toStringAsFixed(2)} y quedan S/ ${capital.toStringAsFixed(2)} de capital por renovar.\n\n'
          '• Renovar ahora: el capital pasa de inmediato a un préstamo nuevo.\n'
          '• Va a pagar más: se registra este pago y el capital queda pendiente. Si paga después, se descuenta. '
          'Si no, el sistema lo renueva solo hoy a las 7:30 pm (antes del cierre de caja); '
          'y si el préstamo aún no vence, espera hasta el día de su vencimiento.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'esperar'), child: const Text('Va a pagar más (esperar)')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, 'ahora'), child: const Text('Renovar ahora')),
        ],
      ),
    );
  }

  Widget _avisoEspera(String userId) {
    final cap = (espera?['capitalPendiente'] as num?)?.toDouble() ?? 0;
    final vence = DateTime.tryParse('${espera?['venceAt'] ?? ''}');
    final cuando = vence == null ? 'más tarde' : DateFormat('dd/MM/yyyy - HH:mm').format(vence.toUtc().subtract(const Duration(hours: 5)));
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.amber.shade50, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.amber.shade400)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Renovación en espera: el cliente iba a pagar más. '
            'Si no paga antes, el sistema renueva solo los S/ ${cap.toStringAsFixed(2)} de capital pendiente el $cuando.',
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              TextButton(
                onPressed: actuandoEspera
                    ? null
                    : () async {
                        setState(() => actuandoEspera = true);
                        final repo = context.read<LoansRepository>();
                        final ok = await repo.cancelarEsperaRenovacion(prestamoId: widget.nroPrestamo!, userId: userId);
                        if (!mounted) return;
                        setState(() => actuandoEspera = false);
                        if (ok) {
                          await _cargarEspera();
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ultimoErrorPago ?? 'No se pudo cancelar')));
                        }
                      },
                child: const Text('No renovar solo', style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                onPressed: actuandoEspera
                    ? null
                    : () async {
                        setState(() => actuandoEspera = true);
                        final repo = context.read<LoansRepository>();
                        final nuevo = await repo.renovarEsperaAhora(prestamoId: widget.nroPrestamo!, userId: userId);
                        if (!mounted) return;
                        setState(() => actuandoEspera = false);
                        if (nuevo != null) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Capital renovado en el préstamo N° $nuevo')));
                          Navigator.pop(context, true);
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ultimoErrorPago ?? 'No se pudo renovar')));
                        }
                      },
                child: const Text('Renovar ahora', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authBloc = context.read<AuthBloc>().state as Authenticated;

    return GestureDetector(
      onTap: () => Keyboard.unfocus(context),
      child: AlertDialog(
        insetPadding: EdgeInsets.zero,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        clipBehavior: Clip.antiAliasWithSaveLayer,
        content: BlocConsumer<LoansBloc, LoansState>(
          listener: (context, state) {
            if (state.isLoansPaymentSuccess) {
              showDialog(
                barrierDismissible: false,
                context: context,
                builder: (context) {
                  return AlertDialog(
                    title: const Text(
                      'Pago registrado',
                      style: TextStyle(
                        color: Colors.green,
                      ),
                    ),
                    content: Text(ultimaRenovacionEnEspera
                        ? 'Pago registrado. El capital queda pendiente: si el cliente paga más se descuenta; si no, el sistema lo renueva solo antes del cierre de caja (o al vencer el préstamo si aún no vence).'
                        : ultimaRenovacionCodigo != null
                            ? 'Pago registrado y capital renovado en el préstamo N° $ultimaRenovacionCodigo (no entró ni salió dinero de caja por esa parte).'
                            : 'El pago se ha registrado correctamente'),
                    actions: [
                      TextButton(
                        onPressed: () {
                          ultimaRenovacionCodigo = null;
                          ultimaRenovacionEnEspera = false;
                          Navigator.pop(context);
                          Navigator.pop(context, true);
                        },
                        child: const Text('Aceptar'),
                      ),
                    ],
                  );
                },
              );
            }

            if (state.isLoansSettlementSuccess) {
              showDialog(
                barrierDismissible: false,
                context: context,
                builder: (context) {
                  return AlertDialog(
                    title: const Text(
                      'Liquidación registrado',
                      style: TextStyle(
                        color: Colors.green,
                      ),
                    ),
                    content: const Text(
                        'La liquidación se ha registrado correctamente'),
                    actions: [
                      TextButton(
                        onPressed: () {
                          //Navigator.pop(context);
                          Navigator.pop(context);
                          Navigator.pop(context, true);
                        },
                        child: const Text('Aceptar'),
                      ),
                    ],
                  );
                },
              );
            }

            if (state.isLoansPaymentError) {
              showDialog(
                barrierDismissible: false,
                context: context,
                builder: (context) {
                  return AlertDialog(
                    title: const Text(
                      'Ocurrió un error',
                      style: TextStyle(
                        color: Colors.red,
                      ),
                    ),
                    content: Text(ultimoErrorPago ?? 'Vuelve a intentarlo de nuevo'),
                    actions: [
                      TextButton(
                        onPressed: () {
                          Navigator.pop(context);
                        },
                        child: const Text('Aceptar'),
                      ),
                    ],
                  );
                },
              );
            }

            if (state.isLoansSettlementError) {
              showDialog(
                barrierDismissible: false,
                context: context,
                builder: (context) {
                  return AlertDialog(
                    title: const Text(
                      'Ocurrió un error',
                      style: TextStyle(
                        color: Colors.red,
                      ),
                    ),
                    content: Text(ultimoErrorPago ?? 'Vuelve a intentarlo de nuevo'),
                    actions: [
                      TextButton(
                        onPressed: () {
                          //Navigator.pop(context);
                          Navigator.pop(context);
                        },
                        child: const Text('Aceptar'),
                      ),
                    ],
                  );
                },
              );
            }
          },
          builder: (context, state) {
            if (state.loanDetails == null) {
              return const SizedBox(
                width: 320,
                height: 300,
                child: Center(
                  child: CircularProgressIndicator(),
                ),
              );
            } else {
              final loan = state.loanDetails;

              final montosPagos = loan?.pagos?.map((e) {
                return double.parse(e.monto ?? '0.00');
              }).toList();

              final resultMontos = montosPagos != null
                  ? montosPagos.isNotEmpty
                      ? montosPagos.reduce((value, element) => value + element)
                      : null
                  : null;

              final montoRestante = double.parse(loan?.monto ?? '0.00') +
                  double.parse(loan?.ganancia ?? '0.00') -
                  (resultMontos ?? 0.00);

              final montoEscrito = double.tryParse(montoCtrl.text.replaceAll(',', '.')) ?? 0;
              final excede = montoEscrito > montoRestante + 0.005;
              // Recuperación de crédito: a la venta, o vencido hace más de 6 meses. Se cobra capital, con pocos o ningún interés.
              final venc = DateTime.tryParse(loan?.fechaPago ?? '');
              final diasVencido = venc == null ? 0 : DateTime.now().difference(venc).inDays;
              final enRecuperacion = loan?.estado == 'VENTA' || (loan?.estado == 'VENCIDO' && diasVencido > 180);
              final capitalTotal = double.tryParse(loan?.monto ?? '') ?? 0;
              final capitalPendiente = (capitalTotal - (resultMontos ?? 0)).clamp(0, double.infinity).toDouble();
              final interesQueCobra = (montoEscrito - capitalPendiente).clamp(0, double.infinity).toDouble();
              // Pagar y renovar con este dinero: el interés se cobra en caja y el capital que queda sigue prestado en un préstamo nuevo
              final gananciaNum = double.tryParse(loan?.ganancia ?? '') ?? 0;
              final puedeRenovar = !liquidar && !enRecuperacion && (loan?.estado == 'VIGENTE' || loan?.estado == 'VENCIDO') && capitalPendiente > 0.005;
              final interesPend = (gananciaNum - (resultMontos ?? 0)).clamp(0, double.infinity).toDouble();
              final capitalPagadoDespues = ((resultMontos ?? 0) + montoEscrito - gananciaNum).clamp(0, double.infinity).toDouble();
              final capitalARenovar = (capitalTotal - capitalPagadoDespues).clamp(0, double.infinity).toDouble();
              final renovando = renovarCapital && puedeRenovar;
              // Si el cliente paga menos que el interés/mora, la diferencia se perdona y se renueva todo el capital (como al liquidar)
              final perdona = renovando && montoEscrito + 0.005 < interesPend ? interesPend - montoEscrito : 0.0;
              final renovacionValida = renovando && capitalARenovar > 0.005 && !excede;
              return SizedBox(
                width: 320,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 20),
                      Container(
                        width: double.infinity,
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(
                            Icons.close,
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            liquidar ? 'Liquidar Prestamo' : 'Registrar Pago',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: liquidar ? Colors.red : Colors.black,
                            ),
                          ),
                          IconButton(
                            onPressed: () {
                              setState(() {
                                liquidar = !liquidar;
                              });
                            },
                            icon: Icon(
                              liquidar ? Icons.lock : Icons.lock_clock_sharp,
                              color: liquidar ? Colors.green : Colors.red,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      ItemPaymentLoan(
                        title: 'Fecha de Pago',
                        value: DateFormat('dd/MM/yyyy - kk:mm').format(
                          DateTime.now(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      ItemPaymentLoan(
                        title: 'Fecha de Vencimiento',
                        value: DateFormat('dd/MM/yyyy').format(
                          loan?.fechaPago == null
                              ? DateTime.now()
                              : DateTime.parse(loan!.fechaPago!).toLocal(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (loan?.pagos == null) ...[
                        const Text(
                          'Cargando información...',
                          style: TextStyle(fontSize: 15),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (loan?.ganancia != null) ...[
                        ItemPaymentLoan(
                          title: 'Capital',
                          value:
                              'S/. ${oCcy.format(double.parse(loan!.monto.toString()))}',
                        ),
                        const SizedBox(height: 10),
                        ItemPaymentLoan(
                          title: 'Interés',
                          value:
                              'S/. ${oCcy.format(double.parse(loan.ganancia.toString()))}',
                        ),
                        const SizedBox(height: 10),
                        ItemPaymentLoan(
                          title: 'Deuda Total',
                          value:
                              'S/. ${oCcy.format(double.parse(loan!.ganancia.toString()) + double.parse(loan.monto!))}',
                        ),
                        const SizedBox(height: 10),
                        ItemPaymentLoan(
                          title: 'Deuda Restante',
                          value: 'S/. ${oCcy.format(montoRestante)}',
                        ),
                        const SizedBox(height: 15),
                      ],
                      if (enRecuperacion)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.orange.shade50,
                            border: Border.all(color: Colors.orange),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              const Icon(Icons.warning_amber_rounded, color: Colors.deepOrange),
                              const SizedBox(width: 6),
                              Text('RECUPERACIÓN DE CRÉDITO',
                                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.deepOrange.shade700)),
                            ]),
                            const SizedBox(height: 6),
                            Text(
                              loan?.estado == 'VENTA'
                                  ? 'Este préstamo está a la venta. El pago se recibe para recuperar el capital (pendiente: S/. ${capitalPendiente.toStringAsFixed(2)}), con pocos intereses o sin ellos.'
                                  : 'Este préstamo lleva más de 6 meses vencido. El pago se recibe para recuperar el capital (pendiente: S/. ${capitalPendiente.toStringAsFixed(2)}), con pocos intereses o sin ellos.',
                              style: const TextStyle(fontSize: 12),
                            ),
                            if (montoEscrito > 0) ...[
                              const SizedBox(height: 6),
                              Text(
                                interesQueCobra <= 0.005
                                    ? 'Este pago es SIN INTERESES: solo recupera capital (S/. ${montoEscrito.toStringAsFixed(2)} de S/. ${capitalPendiente.toStringAsFixed(2)}).'
                                    : 'Este pago cubre el capital y cobra S/. ${interesQueCobra.toStringAsFixed(2)} de interés'
                                        '${capitalPendiente > 0 ? ' (${(interesQueCobra / capitalPendiente * 100).toStringAsFixed(1)}% del capital)' : ''}.',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.deepOrange.shade800),
                              ),
                            ],
                          ]),
                        ),
                      AppTextFormField(
                        controller: montoCtrl,
                        labelText: 'Monto a pagar',
                esMonto: true,
                        keyboardType: TextInputType.number,
                        preffix: const Text('S/.'),
                        onChanged: (value) {
                          if (double.parse(value == '' ? '0' : value) >
                              montoRestante) {
                            setState(() {
                              restante = 0;
                            });
                          } else {
                            setState(() {
                              restante = montoRestante -
                                  double.parse(value == '' ? '0' : value);
                            });
                          }
                        },
                      ),
                      if (excede)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Cobras S/. ${(montoEscrito - montoRestante).toStringAsFixed(2)} más que la deuda. '
                            'Está permitido: el sobrante entra a caja y se cuenta como ganancia.',
                            style: const TextStyle(fontSize: 12, color: Colors.green),
                          ),
                        ),
                      const SizedBox(height: 15),
                      const Text(
                        '¿Cómo te pagó el cliente?',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final e in _medios.entries)
                            ChoiceChip(
                              label: Text(e.value),
                              selected: medioPago == e.key,
                              onSelected: (_) {
                                setState(() {
                                  medioPago = e.key;
                                  efectivo = e.key == 'EFECTIVO';
                                  if (e.key != 'DEPOSITO') banco = null;
                                });
                              },
                            ),
                        ],
                      ),
                      if (medioPago == 'DEPOSITO') ...[
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          value: banco,
                          decoration: const InputDecoration(
                            labelText: '¿En qué banco depositó?',
                          ),
                          items: _bancos
                              .map((b) =>
                                  DropdownMenuItem(value: b, child: Text(b)))
                              .toList(),
                          onChanged: (v) => setState(() => banco = v),
                        ),
                        if (banco == 'Otro banco') ...[
                          const SizedBox(height: 10),
                          TextField(
                            controller: otroBancoCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Nombre del banco',
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 6),
                      Text(
                        medioPago == 'EFECTIVO'
                            ? 'El dinero entra como efectivo a la caja.'
                            : 'Se registra en caja como ${_medios[medioPago]!.substring(3)}'
                                '${_bancoFinal != null ? ' ($_bancoFinal)' : ''}, '
                                'no como efectivo en mano.',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.secondaryText,
                        ),
                      ),
                      const SizedBox(height: 15),
                      ItemPaymentLoan(
                        title: liquidar ? 'Descuento' : 'Monto restante',
                        value: 'S/. ${oCcy.format(restante)}',
                      ),
                      const SizedBox(height: 16),
                      if (!liquidar)
                        restante != 0
                            ? const Text(
                                'El monto a pagar no cubre el total de la deuda, se considerará como un pago parcial.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.red,
                                ),
                              )
                            : const SizedBox(),
                      // Acuerdo de pago en partes (cliente vencido que paga en varias veces y se lleva el bien al completar)
                      if (widget.nroPrestamo != null)
                        AcuerdoPagoCard(
                          prestamoId: widget.nroPrestamo!,
                          userId: authBloc.user?.id ?? 1,
                          montoEscrito: montoEscrito,
                          onPagarFalta: (falta) => setState(() => montoCtrl.text = falta.toStringAsFixed(2)),
                          onLiquidar: (falta) => setState(() {
                            liquidar = true;
                            montoCtrl.text = falta.toStringAsFixed(2);
                          }),
                        ),
                      if (espera != null && !liquidar) _avisoEspera(authBloc.user?.id.toString() ?? '1'),
                      if (!liquidar && !enRecuperacion && (loan?.estado == 'VIGENTE' || loan?.estado == 'VENCIDO') && interesPend > 0.005)
                        _moraCard(authBloc.user?.id.toString() ?? '1', interesPend, montoEscrito, montoRestante),
                      if (loan != null && !liquidar && !enRecuperacion && (loan.estado == 'VIGENTE' || loan.estado == 'VENCIDO') &&
                          (capitalTotal * (loan.interes ?? 0) / 100) > 0.005 &&
                          montoEscrito + 0.005 >= (capitalTotal * (loan.interes ?? 0) / 100) &&
                          montoEscrito + 0.005 < capitalPendiente) ...[
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: Colors.amber.shade50, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.amber.shade700)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                              'Si el cliente paga SOLO INTERÉS (${(montoEscrito / (capitalTotal * (loan.interes ?? 0) / 100) + 0.0001).floor()} periodo(s) de S/ ${(capitalTotal * (loan.interes ?? 0) / 100).toStringAsFixed(2)}), '
                              'el préstamo sigue igual con el mismo capital y se corre la fecha de vencimiento.',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 30)),
                              icon: const Icon(Icons.event_available, size: 18),
                              label: const Text('Pagar solo interés (adelantado)…', style: TextStyle(fontSize: 13)),
                              onPressed: () async {
                                final ok = await showDialog<bool>(
                                  barrierDismissible: false,
                                  context: context,
                                  builder: (_) => RenewInterestDialog(prestamo: loan, montoInicial: montoEscrito),
                                );
                                if (ok == true && context.mounted) Navigator.pop(context, true);
                              },
                            ),
                          ]),
                        ),
                      ],
                      if (puedeRenovar) ...[
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: const Text('Renovar con este dinero', style: TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: const Text('El capital que queda sigue prestado en un préstamo nuevo (sin mover caja)', style: TextStyle(fontSize: 11)),
                          value: renovarCapital,
                          onChanged: (v) => setState(() => renovarCapital = v),
                        ),
                        if (renovando) ...[
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 30)),
                              icon: const Icon(Icons.bolt, size: 16),
                              label: Text('Cliente paga solo el interés: S/ ${interesPend.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12)),
                              onPressed: () => setState(() => montoCtrl.text = interesPend.toStringAsFixed(2)),
                            ),
                          ),
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: perdona > 0 ? Colors.orange.shade50 : Colors.blue.shade50, borderRadius: BorderRadius.circular(8), border: Border.all(color: perdona > 0 ? Colors.orange.shade300 : Colors.blue.shade200)),
                            child: Text(
                              'Cliente paga: S/ ${montoEscrito.toStringAsFixed(2)} (${medioPago})  → entra a caja\n'
                                      '• Interés y mora: S/ ${interesPend.toStringAsFixed(2)}'
                                      '${perdona > 0 ? '  (se cobra ${montoEscrito.toStringAsFixed(2)} y se PERDONA S/ ${perdona.toStringAsFixed(2)})' : ''}\n'
                                      '• Abona a capital: S/ ${(montoEscrito - interesPend).clamp(0, double.infinity).toStringAsFixed(2)}\n'
                                      '• Capital que se renueva: S/ ${capitalARenovar.toStringAsFixed(2)} → préstamo NUEVO enlazado (no sale dinero de caja)\n'
                                      'Este préstamo queda pagado.',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 10),
                      CustomImagePicker(
                        onImagesSelected: (photo) {
                          if (photo != null) {
                            setState(() {
                              selectedPhotosLiquidar = photo;
                            });
                          }
                        },
                        initialSelectedPhotos: selectedPhotosLiquidar,
                        limit: 5,
                      ),
                      const SizedBox(height: 20),
                      if (liquidar)
                        PrimaryButton(
                          onPressed: (loan?.ganancia != null &&
                                      montoCtrl.text != "" &&
                                      montoCtrl.text != "0" &&
                                      liquidar &&
                                      _medioValido &&
                                      selectedPhotosLiquidar!.isNotEmpty) &&
                                  state.loansStatus != LoansStatus.loading
                              ? () {
                                  showDialog(
                                    barrierDismissible: false,
                                    context: context,
                                    builder: (_) {
                                      return AlertDialog(
                                        title: const Text('Liquidar Prestamo'),
                                        content: const Text(
                                          '¿Estás seguro que deseas liquidar el préstamo?, esta acción cerrará la deuda y no se podrá deshacer',
                                          style: TextStyle(
                                            fontWeight: FontWeight.normal,
                                          ),
                                        ),
                                        actions: [
                                          TextButton(
                                            style: const ButtonStyle(
                                              backgroundColor:
                                                  MaterialStatePropertyAll(
                                                Colors.red,
                                              ),
                                            ),
                                            onPressed: () =>
                                                Navigator.pop(context),
                                            child: const Text(
                                              'Regresar',
                                              style: TextStyle(
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                          TextButton(
                                            style: const ButtonStyle(
                                              backgroundColor:
                                                  MaterialStatePropertyAll(
                                                Colors.blue,
                                              ),
                                            ),
                                            onPressed: state.loansStatus !=
                                                    LoansStatus.loading
                                                ? () {
                                                    Navigator.pop(context);
                                                    context
                                                        .read<LoansBloc>()
                                                        .add(
                                                          SaveSettlementLoan(
                                                            idPrestamo: widget
                                                                    .nroPrestamo ??
                                                                0,
                                                            monto:
                                                                montoCtrl.text,
                                                            userId: authBloc
                                                                    .user?.id
                                                                    .toString() ??
                                                                '1',
                                                            codigo:
                                                                loan?.codigo ??
                                                                    0,
                                                            photos:
                                                                selectedPhotosLiquidar,
                                                            efectivo: efectivo,
                                                            medioPago: medioPago,
                                                            banco: _bancoFinal,
                                                          ),
                                                        );
                                                  }
                                                : null,
                                            child: const Text(
                                              'Guardar',
                                              style: TextStyle(
                                                color: Colors.white,
                                              ),
                                            ),
                                          )
                                        ],
                                      );
                                    },
                                  );
                                }
                              : null,
                          child: const Text('Liquidar'),
                        ),
                      if (!liquidar)
                        PrimaryButton(
                          onPressed: (renovando
                                      ? (renovacionValida && _medioValido && (montoEscrito <= 0 || selectedPhotosLiquidar!.isNotEmpty))
                                      : (loan?.ganancia != null &&
                                          montoCtrl.text != "" &&
                                          montoCtrl.text != "0" &&
                                          _medioValido &&
                                          selectedPhotosLiquidar!.isNotEmpty)) &&
                                  state.loansStatus != LoansStatus.loading
                              ? () async {
                                  var esperar = false;
                                  if (renovando) {
                                    // Antes de renovar se pregunta: puede que el cliente pague más (ej. Yape ahora y efectivo luego)
                                    final r = await _preguntarRenovar(montoEscrito, capitalARenovar);
                                    if (r == null || !mounted) return;
                                    esperar = r == 'esperar';
                                  }
                                  if (!mounted) return;
                                  context.read<LoansBloc>().add(
                                        SavePaymentLoan(
                                          esperarRenovar: esperar,
                                          renovarCapital: renovando,
                                          perdonarInteres: perdona > 0,
                                          idPrestamo: widget.nroPrestamo ?? 0,
                                          monto: montoCtrl.text.trim().isEmpty ? '0' : montoCtrl.text,
                                          userId:
                                              authBloc.user?.id.toString() ??
                                                  '1',
                                          photos: selectedPhotosLiquidar,
                                          montoRestante:
                                              montoRestante.toString(),
                                          codigo: loan?.codigo ?? 0,
                                          efectivo: efectivo,
                                          medioPago: medioPago,
                                          banco: _bancoFinal,
                                        ),
                                      );
                                }
                              : null,
                          child: Text(
                            renovando ? 'Pagar y renovar…' : 'Registrar Pago',
                          ),
                        )
                    ],
                  ),
                ),
              );
            }
          },
        ),
        actions: [],
      ),
    );
  }
}

class ItemPaymentLoan extends StatelessWidget {
  const ItemPaymentLoan({
    super.key,
    required this.title,
    required this.value,
  });
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text('$title:'),
        const Spacer(),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.normal,
          ),
        ),
      ],
    );
  }
}
