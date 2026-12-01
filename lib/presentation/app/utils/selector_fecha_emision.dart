import 'package:flutter/material.dart';

/// Fecha de Lima (UTC-5) restando [dias], como AAAA-MM-DD.
String fechaIsoLima(int dias) {
  final d = DateTime.now().toUtc().subtract(Duration(hours: 5, days: dias));
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Fecha que se envía al servidor: nada si es hoy (el servidor usa la hora real).
String? fechaEmisionParaEnviar(int dias) => dias == 0 ? null : fechaIsoLima(dias);

String _diaMes(int dias) {
  final p = fechaIsoLima(dias).split('-');
  return '${p[2]}/${p[1]}';
}

/// Hoy / Ayer / Anteayer: SUNAT permite emitir con fecha de hasta 2 días antes.
class SelectorFechaEmision extends StatelessWidget {
  const SelectorFechaEmision({super.key, required this.dias, required this.onChanged, this.compacto = false});
  final int dias;
  final ValueChanged<int> onChanged;
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final etiquetas = const ['Hoy', 'Ayer', 'Anteayer'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      const Text('Fecha de la boleta', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
      Wrap(spacing: 6, children: [
        for (int i = 0; i < 3; i++)
          ChoiceChip(
            visualDensity: VisualDensity.compact,
            label: Text(compacto ? etiquetas[i] : '${etiquetas[i]} · ${_diaMes(i)}', style: const TextStyle(fontSize: 12)),
            selected: dias == i,
            onSelected: (_) => onChanged(i),
          ),
      ]),
      if (dias > 0)
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Text('La boleta saldrá con esa fecha.', style: TextStyle(fontSize: 11, color: Colors.black54)),
        ),
    ]);
  }
}
