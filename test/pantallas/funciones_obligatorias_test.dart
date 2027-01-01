import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Funciones que NO pueden desaparecer con una actualización. Si alguien las quita por error,
/// esta prueba falla y la nueva versión no se publica.
String leer(String ruta) => File(ruta).readAsStringSync();

void main() {
  test('Vender un bien con código ofrece Proforma, Boleta y Contrato', () {
    final s = leer('lib/presentation/features/home/features/loans/widgets/vender_bien_page.dart');
    expect(s.contains('enum _Doc { contrato, proforma, boleta }'), isTrue);
    expect(s.contains('crearProformaPdf(datos)'), isTrue);
  });

  test('El ícono naranja de vender sigue en la lista de préstamos y en la vista del cliente', () {
    final a = leer('lib/presentation/features/home/features/loans/views/loans_loaded_view.dart');
    final b = leer('lib/presentation/features/home/features/loans/views/loan_client_view.dart');
    expect(a.contains('abrirVenderBien('), isTrue);
    expect(b.contains('abrirVenderBien('), isTrue);
    expect(a.contains('Icons.sell'), isTrue);
    expect(b.contains('Icons.sell'), isTrue);
  });

  test('El contrato de compra y venta ofrece la proforma cuando la empresa vende', () {
    final s = leer('lib/presentation/app/utils/contrato_compraventa.dart');
    expect(s.contains('Ver proforma (cotización)'), isTrue);
    expect(s.contains('_generar(proforma: true)'), isTrue);
  });

  test('El módulo Proformas sigue abriendo su pantalla', () {
    final s = leer('lib/presentation/features/home/features/main/views/main.dart');
    expect(s.contains('ProformaView()'), isTrue);
  });

  test('El expediente permite firmar con autorización de tercero (video/foto) y finalizar sin firma del titular', () {
    final f = File('lib/presentation/app/utils/expediente_page.dart').readAsStringSync();
    expect(f, contains('_autorizacionTercero'));
    expect(f, contains('/expediente/autorizaciones'));
    expect(f, contains('firmaPorAutorizacion'));
    expect(f, contains('Firma con autorización de tercero'));
    expect(f, contains('No firma'));
  });

  test('El préstamo permite elegir efectivo/depósito al crear y corregirlo después', () {
    expect(leer('lib/presentation/features/home/features/loans/feature/loans_step/views/loans_step_two_view.dart'), contains('SelectorMedioConCaptura'));
    expect(leer('lib/presentation/app/utils/desembolso_evidencia.dart'), contains('SelectorMedioPago('));
    expect(leer('lib/data/remoto/http_loans_repository.dart'), contains('/prestamos/prestamos/medio-desembolso'));
    expect(leer('lib/presentation/features/home/features/loans/views/loan_client_view.dart'), contains('mostrarCambioMedioDesembolso'));
  });

  test('RRHH avisa antes de pagar a personal de otra sucursal y el refrigerio solo lista la sucursal propia', () {
    final f = leer('lib/presentation/app/utils/rrhh_view.dart');
    expect(f, contains('CONFIRMAR_SUCURSAL'));
    expect(f, contains('confirmarSucursal'));
    expect(f, contains("'/rrhh/refrigerio', {'fecha': _fecha, if (suc > 0) 'sucursalId': suc}"));
  });

  test('Administración tiene la pestaña para cerrar préstamos pagados sin liquidar', () {
    expect(leer('lib/presentation/app/utils/administracion_view.dart'), contains('PagadosSinLiquidarTab()'));
    expect(leer('lib/presentation/app/utils/pagados_sin_liquidar_tab.dart'), contains('/prestamos/prestamos/pagados-sin-liquidar'));
  });

  test('El ícono de depósito está en la Lista de Préstamos y en el Detalle del Cliente', () {
    expect(leer('lib/presentation/features/home/features/loans/views/loans_loaded_view.dart'), contains('mostrarCambioMedioDesembolso'));
    expect(leer('lib/presentation/features/home/features/loans/views/loan_client_view.dart'), contains('mostrarCambioMedioDesembolso'));
  });

  test('Sin liquidar permite buscar un préstamo por número y ver por qué no sale', () {
    expect(leer('lib/presentation/app/utils/pagados_sin_liquidar_tab.dart'), contains('revisar-sin-liquidar'));
  });

  test('Sin liquidar: el buscador ocupa todo el ancho para poder escribir', () {
    final f = leer('lib/presentation/app/utils/pagados_sin_liquidar_tab.dart');
    expect(f, contains('CrossAxisAlignment.stretch'));
    expect(f, contains('Buscar préstamo por número'));
  });

  test('Movimientos de Caja tiene el botón de resumen para revisar y compartir', () {
    expect(leer('lib/presentation/features/home/features/cajas/views/movements_view.dart'), contains('ResumenCajaTextoButton'));
    expect(leer('lib/presentation/features/home/features/cajas/widgets/resumen_caja_texto.dart'), contains('/resumen-texto'));
  });

  test('Los reportes muestran cómo se entregó el préstamo (Yape/depósito) y se pide la captura de evidencia', () {
    final r = leer('lib/presentation/features/home/features/reports/views/contract/widgets/list_prestamos.dart');
    final e = leer('lib/presentation/app/utils/desembolso_evidencia.dart');
    final b = leer('lib/presentation/features/home/features/loans/feature/loans_step/bloc/loans_step_bloc.dart');
    final p = leer('lib/presentation/features/home/features/loans/feature/loans_step/views/loans_step_two_view.dart');
    expect(r.contains('IconoMedioDesembolso('), isTrue);
    expect(e.contains('/prestamos/prestamos/evidencia-desembolso'), isTrue);
    expect(e.contains('/prestamos/prestamos/medios-desembolso'), isTrue);
    expect(b.contains('MedioDesembolso.faltaCaptura'), isTrue);
    expect(p.contains('SelectorMedioConCaptura('), isTrue);
  });

  test('El pago permite pagos parciales y el acuerdo de pago en partes (monto, plazo y bien reservado)', () {
    final d = leer('lib/presentation/features/home/features/loans/widgets/payment_loan_dialog_client.dart');
    final a = leer('lib/presentation/app/utils/acuerdo_pago.dart');
    expect(d.contains('AcuerdoPagoCard('), isTrue);
    expect(d.contains('se considerará como un pago parcial'), isTrue);
    expect(a.contains('/prestamos/prestamos/acuerdo-pago'), isTrue);
    expect(a.contains('Acordar pago en partes con el cliente'), isTrue);
    expect(a.contains('Liquidar y entregar el bien'), isTrue);
  });

  test('Anular comprobantes (nota de crédito): en préstamos, ventas y en SUNAT, con mensajes claros', () {
    final p = leer('lib/presentation/app/utils/pdf_preview_pages.dart');
    final a = leer('lib/presentation/app/utils/anular_comprobante.dart');
    final s = leer('lib/presentation/app/utils/sunat_view.dart');
    expect(p.contains('confirmarYAnular('), isTrue);
    expect(a.contains('/facturacion/facturacion/nota/empenio'), isTrue);
    expect(a.contains('/facturacion/facturacion/nota/venta'), isTrue);
    expect(a.contains('/sunat/anular-manual'), isTrue);
    expect(s.contains('Anular con nota de crédito'), isTrue);
    expect(s.contains('ANULADO'), isTrue);
  });

  test('Montos: 20.000 se lee como veinte mil y se muestra en letras al escribir', () {
    final w = leer('lib/presentation/app/widgets/fields/text_form_field.dart');
    expect(w.contains('esMonto'), isTrue);
    expect(w.contains('MontoFormatter'), isTrue);
    for (final f in [
      'lib/presentation/features/home/features/sales/views/add_sales.dart',
      'lib/presentation/features/home/features/proforma/view/add_proforma.dart',
      'lib/presentation/app/utils/sunat_view.dart',
    ]) {
      final c = leer(f);
      expect(c.contains('MontoFormatter'), isTrue, reason: f);
      expect(c.contains('MontoVistaPrevia'), isTrue, reason: f);
    }
    expect(leer('lib/presentation/features/home/features/loans/feature/loans_step/views/loans_step_two_view.dart').contains('esMonto: true'), isTrue);
    expect(leer('lib/presentation/features/home/features/loans/widgets/payment_loan_dialog_client.dart').contains('esMonto: true'), isTrue);
  });

  test('Emitir boleta/factura manual: vista previa con Editar y confirmación', () {
    final c = leer('lib/presentation/app/utils/sunat_view.dart');
    expect(c.contains('_confirmarYEmitir'), isTrue);
    expect(c.contains('Una vez emitido ya no se puede editar'), isTrue);
  });

  test('Adelanto de intereses y depósito de caja a banco', () {
    final r = leer('lib/presentation/features/home/features/loans/widgets/renew_interest_dialog.dart');
    expect(r.contains('nuevoVencimiento'), isTrue);
    expect(r.contains('ADELANTO DE INTERESES'), isTrue);
    final c = leer('lib/presentation/features/home/features/cajas/views/open_caja_view.dart');
    expect(c.contains('mostrarDepositoBanco'), isTrue);
    expect(leer('lib/presentation/app/utils/deposito_caja.dart').contains('/finanza/caja/depositar-banco'), isTrue);
  });

  test('Registrar Pago ofrece pagar solo interés adelantado', () {
    final p = leer('lib/presentation/features/home/features/loans/widgets/payment_loan_dialog_client.dart');
    expect(p.contains('Pagar solo interés (adelantado)'), isTrue);
    expect(p.contains('RenewInterestDialog(prestamo: loan, montoInicial: montoEscrito)'), isTrue);
  });

  test('Adelanto de intereses: perdonar la mora pendiente en el mismo paso, y deshacer si falla', () {
    final r = leer('lib/presentation/features/home/features/loans/widgets/renew_interest_dialog.dart');
    expect(r.contains('Perdonar la mora pendiente'), isTrue);
    expect(r.contains('/prestamos/prestamos/perdonar-mora'), isTrue);
    expect(r.contains('/prestamos/prestamos/revertir-perdon-mora'), isTrue);
  });

  test('Adelanto de intereses: exige foto del voucher y la guarda en el pago', () {
    final r = leer('lib/presentation/features/home/features/loans/widgets/renew_interest_dialog.dart');
    expect(r.contains('CustomImagePicker'), isTrue);
    expect(r.contains('Falta la foto o captura del voucher'), isTrue);
    expect(r.contains("'url': urls.first"), isTrue);
  });

  test('Contrato: muestra pagos recibidos y saldo pendiente además del total', () {
    for (final f in [
      'lib/presentation/features/home/features/loans/widgets/show_info_client_loans.dart',
      'lib/presentation/features/home/features/reports/widgets/show_details_report_loans.dart',
    ]) {
      final c = leer(f);
      expect(c.contains('SALDO PENDIENTE'), isTrue, reason: f);
      expect(c.contains('Total a Pagar'), isTrue, reason: f);
    }
  });

  test('Contrato con adelanto: avisa que está al día y cuándo se paga el saldo', () {
    expect(leer('lib/presentation/features/home/features/loans/widgets/show_info_client_loans.dart').contains('AL DÍA: hoy no tiene nada vencido'), isTrue);
    expect(leer('lib/presentation/features/home/features/reports/widgets/show_details_report_loans.dart').contains('AL DÍA: hoy no tiene nada vencido'), isTrue);
  });

  test('Admin puede corregir el vencimiento de un contrato', () {
    expect(leer('lib/presentation/features/home/features/loans/widgets/show_info_client_loans.dart').contains('Corregir fecha de vencimiento (admin)'), isTrue);
    expect(leer('lib/presentation/app/utils/corregir_vencimiento.dart').contains('/prestamos/prestamos/corregir-vencimiento'), isTrue);
  });

  test('Entrega del préstamo en partes (efectivo + Yape) al crear, al duplicar y al corregir', () {
    final m = leer('lib/presentation/app/utils/medio_desembolso.dart');
    expect(m.contains('errorPartes'), isTrue);
    expect(leer('lib/presentation/app/utils/desembolso_evidencia.dart').contains('Entregar en partes'), isTrue);
    expect(leer('lib/presentation/features/home/features/loans/feature/loans_step/views/loans_step_two_view.dart').contains('SelectorMedioConCaptura(montoTotal'), isTrue);
    // Crear nuevo a partir de un préstamo anterior (duplicar) también elige cómo se entrega
    final e = leer('lib/presentation/features/home/features/loans/widgets/edit_loan_bottom_sheet.dart');
    expect(e.contains('SelectorMedioConCaptura(montoTotal'), isTrue);
    expect(e.contains('MedioDesembolso.errorPartes'), isTrue);
    expect(leer('lib/data/remoto/http_loans_repository.dart').contains("'desembolsos'"), isTrue);
    expect(leer('lib/presentation/features/home/features/loans/widgets/cambiar_medio_desembolso.dart').contains('Se entregó en partes'), isTrue);
  });

  test('Liquidar sube TODAS las capturas (ej. Yape 500 + 300) y el reporte las muestra todas', () {
    final b = leer('lib/presentation/features/home/features/loans/blocs/loans_bloc/loans_bloc.dart');
    final ini = b.indexOf('_onSaveSettlementLoan(');
    final fin = b.indexOf('_onAddAmountLoan(');
    final tramo = b.substring(ini, fin);
    expect(tramo.contains('savePhotosPayment(event.photos)'), isTrue);
    expect(tramo.contains('urls: urlsImg'), isTrue);
    expect(tramo.contains('savePhotoPayment('), isFalse);
    expect(leer('lib/presentation/features/home/features/reports/widgets/show_details_report_loans.dart').contains('pago.fotos'), isTrue);
  });

  test('Eliminar un registro de otro día se permite con la caja abierta (el servidor reversa en la caja abierta)', () {
    for (final f in [
      'lib/presentation/features/home/features/loans/blocs/loans_bloc/loans_bloc.dart',
      'lib/presentation/features/home/features/reports/bloc/reports_bloc.dart',
    ]) {
      final t = leer(f);
      expect(t.contains('caja?.id == event.idCaja'), isFalse);
      expect(t.contains('No hay una caja abierta en esta sucursal. Abre la caja para poder eliminar.'), isTrue);
    }
  });

  test('Aumento por compra: motivo en Aumento, saldo pendiente con evidencia y contrato con saldo', () {
    final a = leer('lib/presentation/features/home/features/loans/widgets/add_amount_loan_dialog_client.dart');
    expect(a.contains('Por compra del bien'), isTrue);
    expect(a.contains('Aumento normal'), isTrue);
    expect(a.contains('AddAmountLoan('), isTrue); // el aumento normal sigue igual
    final c = leer('lib/presentation/app/utils/compra_por_aumento.dart');
    expect(c.contains('/prestamos/prestamos/compra-por-aumento'), isTrue);
    expect(c.contains('Falta la evidencia'), isTrue);
    expect(c.contains('CompraPendienteCard'), isTrue);
    expect(leer('lib/presentation/features/home/features/loans/widgets/show_info_client_loans.dart').contains('CompraPendienteCard('), isTrue);
    expect(leer('lib/presentation/app/utils/contrato_compra_clausulas.dart').contains('SALDO de S/.'), isTrue);
  });

  test('Compra por aumento: el contrato sale solo para firmar (firma + huella) y se anexa al expediente', () {
    final c = leer('lib/presentation/app/utils/compra_por_aumento.dart');
    expect(c.contains('await abrirContratoCompra(rootCtx'), isTrue);
    final f = leer('lib/presentation/app/utils/compra_firma_page.dart');
    expect(f.contains("'tipo': 'COMPRA'"), isTrue);
    expect(f.contains('capturarHuellaDigital'), isTrue);
    expect(f.contains('obtenerFirmaEmpresa'), isTrue);
    expect(leer('lib/presentation/app/utils/expedientes_view.dart').contains('abrirExpedienteCompleto'), isTrue);
  });

  test('Compra por aumento: pregunta cuánto cobrar de lo anterior (todo, capital u otro) y pide motivo si cobra menos', () {
    final c = leer('lib/presentation/app/utils/compra_por_aumento.dart');
    expect(c.contains('¿Cuánto cobras de lo anterior?'), isTrue);
    expect(c.contains('Solo el capital'), isTrue);
    expect(c.contains("'motivoDescuento'"), isTrue);
    expect(c.contains("'deudaCompensada'"), isTrue);
  });

  test('Lista de préstamos: si la búsqueda no encuentra, dice dónde está (todas las sucursales, anulados, almacén)', () {
    expect(leer('lib/presentation/features/home/features/loans/views/loans_loaded_view.dart').contains('DondeEstaCard'), isTrue);
    expect(leer('lib/presentation/app/utils/donde_esta.dart').contains('/prestamos/prestamos/buscar-en-todo'), isTrue);
  });

  test('Proforma de un bien con código registra la venta (documento PROFORMA), liquida el préstamo y deja la cotización aparte', () {
    final s = leer('lib/presentation/features/home/features/loans/widgets/vender_bien_page.dart');
    expect(s.contains("'PROFORMA'"), isTrue);
    expect(s.contains('Vender y emitir proforma'), isTrue);
    expect(s.contains('Solo ver cotización (no vende)'), isTrue);
  });

  test('La proforma de venta se anexa al expediente del préstamo', () {
    final s = leer('lib/presentation/features/home/features/loans/widgets/vender_bien_page.dart');
    expect(s.contains("'tipo': 'PROFORMA'"), isTrue);
    expect(s.contains('guardarContratoVenta'), isTrue);
  });

  test('Gratificación/CTS: se pueden cambiar los meses a pagar a mano, con motivo', () {
    final s = leer('lib/presentation/app/utils/rrhh_view.dart');
    expect(s.contains('Cambiar meses'), isTrue);
    expect(s.contains("'meses': meses"), isTrue);
  });

  test('La firma permanente sale de los secretos de GitHub (nunca de un archivo del repositorio público)', () {
    final g = leer('android/app/build.gradle');
    expect(g.contains("System.getenv('KS_FILE')"), isTrue);
    expect(g.contains('storePassword \''), isFalse);
    expect(leer('.github/workflows/build-apk.yml').contains('ANDROID_KEYSTORE_BASE64'), isTrue);
  });

  test('Liquidar: nunca se marca LIQUIDADO si el cobro falló', () {
    final bloc = leer('lib/presentation/features/home/features/loans/blocs/loans_bloc/loans_bloc.dart');
    final i = bloc.indexOf('isLiquidacion: true');
    final j = bloc.indexOf('payOffLoan', i);
    final entre = bloc.substring(i, j);
    expect(entre.contains('if (!resultPayment)'), isTrue);
  });

  test('Inventario de fin de año: mes, categoría, estados, nota obligatoria y revisión del dinero', () {
    final v = leer('lib/presentation/app/utils/inventario_view.dart');
    expect(v.contains('/operacion/inventario/resumen'), isTrue);
    expect(v.contains('/operacion/inventario/lista'), isTrue);
    expect(v.contains('/operacion/inventario/marcar'), isTrue);
    expect(v.contains('/operacion/inventario/dinero'), isTrue);
    for (final e in ['FALLA', 'SIN_VALOR', 'SALIO', 'NO_ESTA']) {
      expect(v.contains("'$e'"), isTrue);
    }
    expect(v.contains('obligatorio'), isTrue);
    expect(leer('lib/presentation/features/home/widgets/app_drawer.dart').contains('InventarioPage()'), isTrue);
  });

  test('Contrato sin sello es BORRADOR con marca de agua y avisa que no registra la venta', () {
    final c = leer('lib/presentation/app/utils/contrato_compraventa.dart');
    expect(c.contains('_temaContrato(selloDigital == null'), isTrue);
    expect(c.contains('BORRADOR · SIN VALOR'), isTrue);
    final f = leer('lib/presentation/features/home/features/loans/widgets/contrato_venta_firma_page.dart');
    expect(f.contains('el borrador NO es el contrato'), isTrue);
  });

  test('Venta con contrato firmado en papel: registra la venta y anexa las fotos al expediente', () {
    final v = leer('lib/presentation/features/home/features/loans/widgets/vender_bien_page.dart');
    expect(v.contains('Ya firmó en papel'), isTrue);
    expect(v.contains("'tipo': 'VENTA_PAPEL'"), isTrue);
    expect(v.contains('_pedirFotosPapel'), isTrue);
    expect(leer('lib/presentation/app/utils/contrato_compraventa.dart').contains('crearPdfDeFotos'), isTrue);
  });

  test('Venta ya registrada sin contrato: se puede adjuntar el contrato firmado sin crear otra venta', () {
    final v = leer('lib/presentation/features/home/features/loans/widgets/ventas_de_prestamo_page.dart');
    expect(v.contains('_adjuntarContratoFirmado'), isTrue);
    expect(v.contains("'tipo': 'VENTA_PAPEL'"), isTrue);
    expect(v.contains('registrarVenta'), isFalse);
  });

  test('Reporte de ventas: una venta sin boleta (proforma/contrato) no muestra "null"', () {
    final a = leer('lib/presentation/features/home/features/sales/views/sales_view.dart');
    final b = leer('lib/presentation/features/home/features/historial/view/historial_user_ventas_view.dart');
    expect(a.contains("venta.cod ?? 'Sin boleta'"), isTrue);
    expect(b.contains("venta.cod ?? 'Sin boleta'"), isTrue);
  });

  test('Una venta, varios documentos: proforma y/o contrato privado sobre la misma venta, sin nueva venta', () {
    final v = leer('lib/presentation/features/home/features/loans/widgets/ventas_de_prestamo_page.dart');
    expect(v.contains('_documentosDeVenta'), isTrue);
    expect(v.contains('_emitirProformaDeVenta'), isTrue);
    expect(v.contains('Hacer contrato privado'), isTrue);
    expect(v.contains('registrarVenta'), isFalse);
  });
}
