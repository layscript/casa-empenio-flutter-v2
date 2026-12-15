import 'package:casa_empenio_pe/presentation/app/utils/medio_desembolso.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(MedioDesembolso.reiniciar);

  test('1,000 efectivo + 500 Yape para un préstamo de 1,500 está bien', () {
    MedioDesembolso.partes = [ParteEntrega(medio: 'EFECTIVO', montoTxt: '1000'), ParteEntrega(medio: 'YAPE', montoTxt: '500')];
    expect(MedioDesembolso.errorPartes(1500), isNull);
  });

  test('si no suman, avisa cuánto suman', () {
    MedioDesembolso.partes = [ParteEntrega(medio: 'EFECTIVO', montoTxt: '1000'), ParteEntrega(medio: 'YAPE', montoTxt: '400')];
    expect(MedioDesembolso.errorPartes(1500), contains('Deben sumar lo mismo'));
  });

  test('depósito sin banco, parte en cero o una sola parte se rechazan', () {
    MedioDesembolso.partes = [ParteEntrega(medio: 'EFECTIVO', montoTxt: '1000'), ParteEntrega(medio: 'DEPOSITO', montoTxt: '500')];
    expect(MedioDesembolso.errorPartes(1500), contains('banco'));
    MedioDesembolso.partes = [ParteEntrega(medio: 'EFECTIVO', montoTxt: '1500'), ParteEntrega(medio: 'YAPE', montoTxt: '')];
    expect(MedioDesembolso.errorPartes(1500), contains('monto'));
    MedioDesembolso.partes = [ParteEntrega(medio: 'EFECTIVO', montoTxt: '1500')];
    expect(MedioDesembolso.errorPartes(1500), contains('al menos 2 partes'));
  });

  test('la captura es obligatoria en cada parte que no es efectivo', () {
    MedioDesembolso.partes = [ParteEntrega(medio: 'EFECTIVO', montoTxt: '1000'), ParteEntrega(medio: 'YAPE', montoTxt: '500')];
    expect(MedioDesembolso.faltaCaptura, isTrue);
    MedioDesembolso.partes![1].capturaPath = '/tmp/x.jpg';
    expect(MedioDesembolso.faltaCaptura, isFalse);
  });

  test('con montos escritos a la peruana (1.000 = mil)', () {
    MedioDesembolso.partes = [ParteEntrega(medio: 'EFECTIVO', montoTxt: '1.000'), ParteEntrega(medio: 'YAPE', montoTxt: '500')];
    expect(MedioDesembolso.errorPartes(1500), isNull);
  });
}
