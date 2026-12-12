/// El monto siempre en letras: "SON: VEINTE MIL CON 00/100 SOLES".
/// Evita confundir 20,000 con 20. Se usa en boletas de pago, recibos y contratos.
const _unidades = [
  '', 'UNO', 'DOS', 'TRES', 'CUATRO', 'CINCO', 'SEIS', 'SIETE', 'OCHO', 'NUEVE',
  'DIEZ', 'ONCE', 'DOCE', 'TRECE', 'CATORCE', 'QUINCE', 'DIECISEIS', 'DIECISIETE',
  'DIECIOCHO', 'DIECINUEVE', 'VEINTE', 'VEINTIUNO', 'VEINTIDOS', 'VEINTITRES',
  'VEINTICUATRO', 'VEINTICINCO', 'VEINTISEIS', 'VEINTISIETE', 'VEINTIOCHO', 'VEINTINUEVE'
];
const _decenas = ['', '', '', 'TREINTA', 'CUARENTA', 'CINCUENTA', 'SESENTA', 'SETENTA', 'OCHENTA', 'NOVENTA'];
const _centenas = [
  '', 'CIENTO', 'DOSCIENTOS', 'TRESCIENTOS', 'CUATROCIENTOS', 'QUINIENTOS',
  'SEISCIENTOS', 'SETECIENTOS', 'OCHOCIENTOS', 'NOVECIENTOS'
];

String _hasta999(int n, bool apocope) {
  if (n == 0) return '';
  if (n == 100) return 'CIEN';
  final c = n ~/ 100;
  final r = n % 100;
  final partes = <String>[];
  if (c > 0) partes.add(_centenas[c]);
  if (r > 0) {
    if (r < 30) {
      var t = _unidades[r];
      if (apocope && r == 1) t = 'UN';
      if (apocope && r == 21) t = 'VEINTIUN';
      partes.add(t);
    } else {
      final d = r ~/ 10;
      final u = r % 10;
      partes.add(u == 0 ? _decenas[d] : '${_decenas[d]} Y ${apocope && u == 1 ? 'UN' : _unidades[u]}');
    }
  }
  return partes.join(' ');
}

String enteroEnLetras(int n) {
  if (n == 0) return 'CERO';
  final millones = n ~/ 1000000;
  final miles = (n % 1000000) ~/ 1000;
  final resto = n % 1000;
  final partes = <String>[];
  if (millones > 0) {
    if (millones == 1) {
      partes.add('UN MILLON');
    } else {
      var m = enteroEnLetras(millones);
      if (m.endsWith('VEINTIUNO')) {
        m = '${m.substring(0, m.length - 1)}';
      } else if (m.endsWith('UNO')) {
        m = m.substring(0, m.length - 1);
      }
      partes.add('$m MILLONES');
    }
  }
  if (miles > 0) partes.add(miles == 1 ? 'MIL' : '${_hasta999(miles, true)} MIL');
  if (resto > 0) partes.add(_hasta999(resto, false));
  return partes.join(' ');
}

String montoEnLetras(num monto) {
  final total = (monto * 100).round();
  if (total < 0) return 'SON: CERO CON 00/100 SOLES';
  final entero = total ~/ 100;
  final cent = total % 100;
  return 'SON: ${enteroEnLetras(entero)} CON ${cent.toString().padLeft(2, '0')}/100 SOLES';
}
