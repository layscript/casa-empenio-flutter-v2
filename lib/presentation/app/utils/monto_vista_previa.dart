import 'package:casa_empenio_pe/presentation/app/utils/monto_utils.dart';
import 'package:flutter/material.dart';

/// Debajo de un campo de dinero: cómo se registrará lo que se escribe, en números y en letras.
/// (El campo debe llevar `inputFormatters: [MontoFormatter()]`.)
class MontoVistaPrevia extends StatelessWidget {
  const MontoVistaPrevia({super.key, required this.controller});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (_, v, __) {
        final t = vistaPreviaMonto(v.text);
        if (t == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.black87)),
        );
      },
    );
  }
}
