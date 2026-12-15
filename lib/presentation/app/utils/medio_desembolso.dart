import 'package:casa_empenio_pe/presentation/app/utils/monto_utils.dart';

/// Una parte de la entrega del préstamo (ej.: S/ 1,000 en efectivo, S/ 500 por Yape).
class ParteEntrega {
  ParteEntrega({this.medio = 'EFECTIVO', this.montoTxt = ''});
  String medio;
  String montoTxt;
  String? banco;
  String? capturaPath;

  double get monto => parseMonto(montoTxt) ?? 0;
  Map<String, dynamic> toJson() => {'medioPago': medio, 'monto': monto, if (banco != null) 'banco': banco};
}

/// Cómo sale el dinero del préstamo que se está registrando (efectivo, depósito, Yape, Plin u otro),
/// o en partes (ej.: 1,000 efectivo + 500 Yape). Se elige al crear el préstamo (nuevo o copia de uno anterior)
/// y se envía al guardarlo; después vuelve a efectivo.
class MedioDesembolso {
  static String medio = 'EFECTIVO';
  static String? banco;
  static bool completo = true;
  /// Captura (Yape/Plin/depósito) elegida antes de guardar; se sube cuando el préstamo ya tiene código.
  static String? capturaPath;
  /// Entrega en partes; null = una sola forma (medio).
  static List<ParteEntrega>? partes;

  static bool get faltaCaptura => partes != null
      ? partes!.any((p) => p.medio != 'EFECTIVO' && p.capturaPath == null)
      : completo && medio != 'EFECTIVO' && capturaPath == null;

  /// Mensaje si las partes no están bien (suma distinta al monto, sin monto, sin banco); null si todo está bien.
  static String? errorPartes(double total) {
    final ps = partes;
    if (ps == null) return null;
    if (ps.length < 2) return 'Agrega al menos 2 partes en la entrega o desactiva "Entregar en partes"';
    for (final p in ps) {
      if (p.monto <= 0) return 'Cada parte de la entrega debe tener su monto';
      if (p.medio == 'DEPOSITO' && (p.banco ?? '').trim().isEmpty) return 'Falta el banco de la parte por depósito';
    }
    final suma = ps.fold<double>(0, (a, p) => a + p.monto);
    if ((suma - total).abs() > 0.005) {
      return 'Las partes de la entrega suman ${textoMonto(suma)} y el préstamo es de ${textoMonto(total)}. Deben sumar lo mismo';
    }
    return null;
  }

  static void reiniciar() {
    medio = 'EFECTIVO';
    banco = null;
    completo = true;
    capturaPath = null;
    partes = null;
  }
}
