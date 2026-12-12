import 'dart:io';

import 'package:casa_empenio_pe/presentation/app/utils/monto_en_letras.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('El monto siempre sale en letras, sin confundir 20,000 con 20', () {
    expect(montoEnLetras(20), 'SON: VEINTE CON 00/100 SOLES');
    expect(montoEnLetras(20000), 'SON: VEINTE MIL CON 00/100 SOLES');
    expect(montoEnLetras(1000), 'SON: MIL CON 00/100 SOLES');
    expect(montoEnLetras(21000), 'SON: VEINTIUN MIL CON 00/100 SOLES');
    expect(montoEnLetras(1), 'SON: UNO CON 00/100 SOLES');
    expect(montoEnLetras(101), 'SON: CIENTO UNO CON 00/100 SOLES');
    expect(montoEnLetras(1202.45), 'SON: MIL DOSCIENTOS DOS CON 45/100 SOLES');
    expect(montoEnLetras(8727.83), 'SON: OCHO MIL SETECIENTOS VEINTISIETE CON 83/100 SOLES');
    expect(montoEnLetras(1000000), 'SON: UN MILLON CON 00/100 SOLES');
    expect(montoEnLetras(2500000), 'SON: DOS MILLONES QUINIENTOS MIL CON 00/100 SOLES');
    expect(montoEnLetras(21000000), 'SON: VEINTIUN MILLONES CON 00/100 SOLES');
    expect(montoEnLetras(999.999), 'SON: MIL CON 00/100 SOLES');
  });

  test('Las boletas de pago, recibos y contratos incluyen el monto en letras', () {
    expect(File('lib/presentation/app/utils/rrhh_pdf.dart').readAsStringSync().contains('montoEnLetras('), isTrue);
    expect(File('lib/presentation/app/services/create_contracts_product_pdft.dart').readAsStringSync().contains('montoEnLetras('), isTrue);
  });
}
