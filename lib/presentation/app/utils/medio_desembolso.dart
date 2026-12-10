/// Cómo sale el dinero del préstamo que se está registrando (efectivo, depósito, Yape, Plin u otro).
/// Se elige en el paso 2 del nuevo préstamo y se envía al guardarlo; después vuelve a efectivo.
class MedioDesembolso {
  static String medio = 'EFECTIVO';
  static String? banco;
  static bool completo = true;

  static void reiniciar() {
    medio = 'EFECTIVO';
    banco = null;
    completo = true;
  }
}
