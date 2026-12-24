import 'dart:convert';

import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

/// Cuando la lista de préstamos no muestra nada, busca el texto en TODO (todas las sucursales, préstamos
/// anulados y bienes sin préstamo como compras o almacén) y dice dónde está cada coincidencia.
class DondeEstaCard extends StatefulWidget {
  const DondeEstaCard({super.key, required this.criterio});
  final String criterio;

  @override
  State<DondeEstaCard> createState() => _DondeEstaCardState();
}

class _DondeEstaCardState extends State<DondeEstaCard> {
  late Future<List<Map<String, dynamic>>> _futuro;

  @override
  void initState() {
    super.initState();
    _futuro = _buscar();
  }

  @override
  void didUpdateWidget(covariant DondeEstaCard old) {
    super.didUpdateWidget(old);
    if (old.criterio != widget.criterio) _futuro = _buscar();
  }

  Future<List<Map<String, dynamic>>> _buscar() async {
    final dio = crearDio(BaseOptions(
      baseUrl: endPointPrincipal,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 60),
      validateStatus: (_) => true,
    ));
    final r = await dio.post<String>('/prestamos/prestamos/buscar-en-todo', data: {'criterio': widget.criterio});
    final map = json.decode(r.data ?? '{}') as Map<String, dynamic>;
    if (r.statusCode != 201 && r.statusCode != 200) {
      throw Exception(map['message'] ?? 'No se pudo buscar');
    }
    final body = map['body'];
    final lista = body is List && body.isNotEmpty && body[0] is List ? body[0] : body;
    return (lista as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _futuro,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text('No se pudo buscar: ${snap.error}', style: const TextStyle(color: Colors.red)),
          );
        }
        final filas = snap.data ?? [];
        if (filas.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Text('No hay nada parecido en todo el sistema (todas las sucursales, anulados y almacén).', textAlign: TextAlign.center),
          );
        }
        return Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.amber.shade50, border: Border.all(color: Colors.amber.shade700), borderRadius: BorderRadius.circular(10)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('No salió en la lista, pero esto está en el sistema:', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              for (final f in filas)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${f['bien'] ?? ''}${(f['placa'] ?? '').toString().isNotEmpty ? ' · Placa ${f['placa']}' : ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('${f['donde'] ?? ''}'),
                      if ((f['cliente'] ?? '').toString().isNotEmpty) Text('Cliente: ${f['cliente']}'),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
