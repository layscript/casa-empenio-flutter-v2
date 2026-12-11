import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Préstamos en los que ya se cobró lo acordado pero nunca se liquidaron: el bien sigue figurando en el almacén o la tienda.
/// El administrador marca cuáles cerrar; el sobrante queda como perdonado y el bien sale del almacén/tienda.
class PagadosSinLiquidarTab extends StatefulWidget {
  const PagadosSinLiquidarTab({Key? key}) : super(key: key);

  @override
  State<PagadosSinLiquidarTab> createState() => _PagadosSinLiquidarTabState();
}

class _PagadosSinLiquidarTabState extends State<PagadosSinLiquidarTab> {
  late final Dio _dio = _crear();
  List<Map<String, dynamic>> _lista = <Map<String, dynamic>>[];
  final Set<int> _sel = <int>{};
  bool _cargando = true;
  bool _enviando = false;
  String? _error;
  final TextEditingController _numero = TextEditingController();
  Map<String, dynamic>? _revision;
  bool _revisando = false;

  Dio _crear() {
    final dio = crearDio(BaseOptions(
      baseUrl: endPointPrincipal,
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 90),
    ));
    final u = context.read<Preferences>().token;
    if (u != null) {
      dio.options.headers['x-usuario-id'] = u.id.toString();
      dio.options.headers['x-usuario-nombre'] =
          Uri.encodeComponent('${u.nombre ?? ''} ${u.apellido ?? ''}'.trim());
    }
    return dio;
  }

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  String _msg(Object e) {
    if (e is DioException) {
      final d = e.response?.data;
      if (d is Map && d['message'] != null) {
        final m = d['message'];
        return m is List ? m.join(', ') : m.toString();
      }
      return e.message ?? 'Error de conexión';
    }
    return e.toString();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await _dio.get('/prestamos/prestamos/pagados-sin-liquidar');
      final b = r.data is Map ? r.data['body'] : null;
      _lista = <Map<String, dynamic>>[
        if (b is List)
          for (final x in b)
            if (x is Map) Map<String, dynamic>.from(x)
      ];
      _sel.removeWhere((id) => !_lista.any((x) => (x['codigo'] as num).toInt() == id));
    } catch (e) {
      _error = _msg(e);
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _revisar() async {
    final n = int.tryParse(_numero.text.trim());
    if (n == null) return;
    setState(() {
      _revisando = true;
      _revision = null;
    });
    try {
      final r = await _dio.get('/prestamos/prestamos/revisar-sin-liquidar/$n');
      final b = r.data is Map ? r.data['body'] : null;
      if (b is Map) _revision = Map<String, dynamic>.from(b);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_msg(e))));
    }
    if (mounted) setState(() => _revisando = false);
  }

  Future<void> _cerrarRevisado() async {
    final x = _revision;
    if (x == null) return;
    final id = (x['codigo'] as num).toInt();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Cerrar el préstamo N° ${id.toString().padLeft(6, '0')}?'),
        content: Text(
            'Quedará LIQUIDADO: lo que falta cobrar (${_m(x['saldo'])}) queda como perdonado y el bien sale del almacén y de la tienda. No se mueve dinero de caja.\n\nSolo hazlo si ese cliente ya canceló lo acordado.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sí, cerrar')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _enviando = true);
    try {
      await _dio.post('/prestamos/prestamos/cerrar-pagados-sin-liquidar', data: {
        'ids': [id],
        'forzar': true,
        'usuarioId': context.read<Preferences>().token?.id ?? 0,
      });
      _revision = null;
      _numero.clear();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Préstamo cerrado como liquidado')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_msg(e))));
    }
    if (mounted) setState(() => _enviando = false);
    await _cargar();
  }

  Widget _buscador() {
    final x = _revision;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _numero,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
                labelText: 'Buscar préstamo por número (ej. 9202)',
                border: OutlineInputBorder()),
            onSubmitted: (_) => _revisar(),
          ),
          const SizedBox(height: 6),
          ElevatedButton.icon(
            icon: const Icon(Icons.search),
            label: Text(_revisando ? 'Revisando…' : 'Revisar préstamo'),
            onPressed: _revisando ? null : _revisar,
          ),
          if (x != null)
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('N° ${(x['codigo'] as num).toInt().toString().padLeft(6, '0')} · ${x['cliente'] ?? ''}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('${x['estado']} · ${x['bienes'] ?? ''}'),
                    Text('Debía ${_m(x['total'])} · pagó ${_m(x['pagado'])} (${x['nPagos']} pago/s) · falta ${_m(x['saldo'])}'),
                    if (((x['ventasRegistradas'] as num?) ?? 0) > 0) const Text('⚠ Tiene una venta registrada del bien'),
                    if (x['ventaAutorizada'] != null) Text('Venta con autorización: ${x['ventaAutorizada']}'),
                    const SizedBox(height: 6),
                    if (((x['motivos'] as List?) ?? const []).isEmpty)
                      const Text('Cumple todo: debería salir en la lista.', style: TextStyle(color: Colors.green))
                    else
                      for (final m in (x['motivos'] as List)) Text('• $m', style: const TextStyle(color: Colors.deepOrange)),
                    if (x['puedeCerrar'] == true)
                      Align(
                        alignment: Alignment.centerRight,
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.check_circle),
                          label: const Text('Cerrar como liquidado'),
                          onPressed: _enviando ? null : _cerrarRevisado,
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _m(dynamic v) => 'S/ ${((v as num?) ?? 0).toStringAsFixed(2)}';

  Future<void> _cerrar() async {
    final elegidos = _lista.where((x) => _sel.contains((x['codigo'] as num).toInt())).toList();
    if (elegidos.isEmpty) return;
    final sobrante = elegidos.fold<num>(0, (a, x) => a + ((x['saldo'] as num?) ?? 0));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Cerrar ${elegidos.length} préstamo(s)?'),
        content: Text(
            'Se marcan como LIQUIDADOS: lo que falta cobrar (${_m(sobrante)} en total) queda como perdonado y los bienes salen del almacén y de la tienda. No se mueve dinero de caja.\n\nSi alguno tiene una venta registrada o en curso, revisa antes que el bien no se haya vendido a otra persona.\n\nSolo hazlo si ese cliente ya canceló lo acordado.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sí, cerrar')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _enviando = true);
    try {
      await _dio.post('/prestamos/prestamos/cerrar-pagados-sin-liquidar', data: {
        'ids': elegidos.map((x) => (x['codigo'] as num).toInt()).toList(),
        'usuarioId': context.read<Preferences>().token?.id ?? 0,
      });
      _sel.clear();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('${elegidos.length} préstamo(s) cerrado(s)')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_msg(e))));
    }
    if (mounted) setState(() => _enviando = false);
    await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(_error!)));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: double.infinity,
          color: Colors.amber.shade50,
          padding: const EdgeInsets.all(12),
          child: const Text(
              'Préstamos en venta o vencidos que ya tienen pagos cobrados pero no se liquidaron, por eso su bien sigue en el almacén o la tienda. Marca los que ya están cancelados y ciérralos.',
              style: TextStyle(fontSize: 13)),
        ),
        Flexible(fit: FlexFit.loose, child: SingleChildScrollView(child: _buscador())),
        Expanded(
          child: _lista.isEmpty
              ? const Center(child: Text('No hay préstamos pagados sin liquidar'))
              : RefreshIndicator(
                  onRefresh: _cargar,
                  child: ListView.builder(
                    itemCount: _lista.length,
                    itemBuilder: (_, i) {
                      final x = _lista[i];
                      final id = (x['codigo'] as num).toInt();
                      return CheckboxListTile(
                        value: _sel.contains(id),
                        onChanged: (v) => setState(() => v == true ? _sel.add(id) : _sel.remove(id)),
                        title: Text('N° ${id.toString().padLeft(6, '0')} · ${x['cliente'] ?? ''}'),
                        subtitle: Text(
                            '${x['estado']} · ${x['bienes'] ?? ''}\nDebía ${_m(x['total'])} · pagó ${_m(x['pagado'])} · falta ${_m(x['saldo'])}'
                            '${((x['ventasRegistradas'] as num?) ?? 0) > 0 ? '\n⚠ Tiene una venta registrada del bien' : ''}'
                            '${x['ventaAutorizada'] == 'ACTIVA' ? '\n⚠ Tiene una venta con autorización en curso (se anula al cerrar)' : ''}'),
                        isThreeLine: true,
                      );
                    },
                  ),
                ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                icon: const Icon(Icons.check_circle),
                label: Text(_enviando ? 'Cerrando…' : 'Cerrar como liquidados (${_sel.length})'),
                onPressed: _sel.isEmpty || _enviando ? null : _cerrar,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
