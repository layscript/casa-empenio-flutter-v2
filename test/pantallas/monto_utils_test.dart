import 'package:casa_empenio_pe/presentation/app/utils/monto_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('20.000 y 20,000 se leen como veinte mil; 20.00 y 20,00 como veinte', () {
    expect(parseMonto('20.000'), 20000);
    expect(parseMonto('20,000'), 20000);
    expect(parseMonto('20.00'), 20);
    expect(parseMonto('20,00'), 20);
    expect(parseMonto('20'), 20);
    expect(parseMonto('20000'), 20000);
    expect(parseMonto('1.234.567'), 1234567);
    expect(parseMonto('1,234.50'), 1234.5);
    expect(parseMonto('1.234,50'), 1234.5);
    expect(parseMonto('20.000,00'), 20000);
    expect(parseMonto('0.5'), 0.5);
    expect(parseMonto('0,50'), 0.5);
    expect(parseMonto('0.500'), 0.5);
    expect(parseMonto('12.5'), 12.5);
    expect(parseMonto('1234.567'), 1234.56);
    expect(parseMonto(''), isNull);
    expect(parseMonto('abc'), isNull);
  });

  test('Mientras se escribe, el campo corrige solo: 20.000 pasa a 20000', () {
    const f = MontoFormatter();
    TextEditingValue escribe(String antes, String nuevo) =>
        f.formatEditUpdate(TextEditingValue(text: antes), TextEditingValue(text: nuevo));
    expect(escribe('20.00', '20.000').text, '20000');
    expect(escribe('20,00', '20,000').text, '20000');
    expect(escribe('20.0', '20.00').text, '20.00');
    expect(escribe('20', '20,').text, '20.');
    expect(escribe('20', '20,5').text, '20.5');
    expect(escribe('20', '20a').text, '20'); // letras no entran
  });

  test('Vista previa: se muestra cómo se registrará, en números y en letras', () {
    expect(vistaPreviaMonto('20.000'), 'Se registrará: S/ 20,000.00\nVEINTE MIL CON 00/100 SOLES');
    expect(vistaPreviaMonto('20.00'), 'Se registrará: S/ 20.00\nVEINTE CON 00/100 SOLES');
    expect(vistaPreviaMonto(''), isNull);
    expect(vistaPreviaMonto('0'), isNull);
  });
}
