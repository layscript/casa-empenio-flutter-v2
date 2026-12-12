import 'package:casa_empenio_pe/presentation/app/utils/monto_en_letras.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Lee un monto escrito a la peruana sin equivocarse:
///   "20.000" y "20,000" → 20000      "20.00" y "20,00" → 20
///   "1,234.50" y "1.234,50" → 1234.5  "20" → 20       "0.5" y "0,50" → 0.5
/// Con punto o coma, tres dígitos después de un solo separador son miles (la plata no lleva 3 decimales).
/// Devuelve el texto normalizado (solo dígitos y un punto decimal), o null si no se entiende.
String? normalizarMonto(String texto) {
  final t = texto.replaceAll(RegExp(r'\s'), '');
  if (t.isEmpty) return '';
  if (!RegExp(r'^[\d.,]+$').hasMatch(t)) return null;
  // Miles con decimales: 1.234,50  /  1,234.50  /  20.000,00
  final conDecimal = RegExp(r'^(\d{1,3})((?:[.,]\d{3})+)[.,](\d{1,2})$').firstMatch(t);
  if (conDecimal != null) {
    final miles = conDecimal.group(2)!.replaceAll(RegExp(r'[.,]'), '');
    return '${conDecimal.group(1)}$miles.${conDecimal.group(3)}';
  }
  // Solo miles: 20.000  /  20,000  /  1.234.567  (la parte entera no puede empezar con 0)
  final soloMiles = RegExp(r'^([1-9]\d{0,2})((?:[.,]\d{3})+)$').firstMatch(t);
  if (soloMiles != null) {
    return '${soloMiles.group(1)}${soloMiles.group(2)!.replaceAll(RegExp(r'[.,]'), '')}';
  }
  // Un solo separador decimal: 20.5 / 20,50 / 20. / 20,
  final dec = RegExp(r'^(\d*)[.,](\d{0,2})$').firstMatch(t);
  if (dec != null) return '${dec.group(1)!.isEmpty ? '0' : dec.group(1)}.${dec.group(2)}';
  if (RegExp(r'^\d+$').hasMatch(t)) return t;
  // Más de 2 decimales (20.1234): se corta a 2
  final largo = RegExp(r'^(\d+)[.,](\d{3,})$').firstMatch(t);
  if (largo != null) return '${largo.group(1)}.${largo.group(2)!.substring(0, 2)}';
  return null;
}

/// Valor numérico de lo escrito (null si está vacío o no se entiende).
double? parseMonto(String? texto) {
  final n = normalizarMonto(texto ?? '');
  if (n == null || n.isEmpty) return null;
  return double.tryParse(n.endsWith('.') ? n.substring(0, n.length - 1) : n);
}

/// "S/ 20,000.00"
String textoMonto(num v) => 'S/ ${NumberFormat('#,##0.00', 'en_US').format(v)}';

/// Mientras se escribe: "20.000" pasa solo a "20000", "20,5" a "20.5". Así lo que se ve es lo que se registra.
class MontoFormatter extends TextInputFormatter {
  const MontoFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue anterior, TextEditingValue nuevo) {
    final n = normalizarMonto(nuevo.text);
    if (n == null) return anterior; // letras u otros signos: no se aceptan
    if (n == nuevo.text) return nuevo;
    return TextEditingValue(text: n, selection: TextSelection.collapsed(offset: n.length));
  }
}

/// Lo que se va a registrar, en números y en letras, para mostrarlo bajo el campo mientras se escribe.
String? vistaPreviaMonto(String? texto) {
  final v = parseMonto(texto);
  if (v == null || v <= 0) return null;
  return 'Se registrará: ${textoMonto(v)}\n${montoEnLetras(v).replaceFirst('SON: ', '')}';
}
