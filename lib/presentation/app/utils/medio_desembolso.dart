/// Cómo sale el dinero del préstamo que se está registrando (efectivo, depósito, Yape, Plin u otro).
/// Se elige en el paso 2 del nuevo préstamo y se envía al guardarlo; después vuelve a efectivo.
class MedioDesembolso {
  static String medio = 'EFECTIVO';
  static String? banco;
  static bool completo = true;
  /// Captura (Yape/Plin/depósito) elegida antes de guardar; se sube cuando el préstamo ya tiene código.
  static String? capturaPath;

  static bool get faltaCaptura => completo && medio != 'EFECTIVO' && capturaPath == null;

  static void reiniciar() {
    medio = 'EFECTIVO';
    banco = null;
    completo = true;
    capturaPath = null;
  }
}
