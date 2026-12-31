import 'dart:convert';

import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/categorias_orden_view.dart' show crearDioCategorias;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

// ---------------------------------------------------------------------------
// Inventario de fin de año: todo lo que debería estar en el local, ordenado por
// MES de ingreso y por CATEGORÍA. En cada producto se toca "Está" o "No está".
// Solo guarda marcas: no cambia préstamos, ventas ni caja.
// ---------------------------------------------------------------------------

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _l(dynamic v) => v is List ? v.map(_m).toList() : <Map<String, dynamic>>[];
int _n(dynamic v) => (v is num) ? v.toInt() : int.tryParse('$v') ?? 0;

dynamic _cuerpoInv(Response<dynamic> r) {
  final d = r.data is String ? jsonDecode(r.data as String) : r.data;
  if (d is Map) return d['body'];
  throw 'El servidor todavía no tiene esta función (se está actualizando). Espera unos minutos y vuelve a intentar.';
}

String _errInv(Object e) {
  if (e is DioException) {
    final d = e.response?.data;
    if (d is Map && d['message'] != null) return d['message'].toString();
    return 'No hay conexión con el servidor';
  }
  return e.toString();
}

const _estados = <String, List<Object>>{
  'FALLA': ['Está, pero con falla', Colors.orange],
  'SIN_VALOR': ['Botado / ya no vale', Colors.brown],
  'SALIO': ['Salió o lo recogieron y no se registró', Colors.purple],
  'NO_ESTA': ['No está (perdido)', Colors.red],
};
String _txtEstado(String? r) => r == 'ESTA' ? 'Está' : (_estados[r]?[0] as String? ?? '');
Color _colEstado(String? r) => r == 'ESTA' ? Colors.green : (_estados[r]?[1] as Color? ?? Colors.grey.shade400);

Color _colorAvance(int total, int revisados) => revisados >= total && total > 0 ? Colors.green : (revisados == 0 ? Colors.grey : Colors.orange);

class InventarioPage extends StatefulWidget {
  const InventarioPage({super.key});
  @override
  State<InventarioPage> createState() => _InventarioPageState();
}

class _InventarioPageState extends State<InventarioPage> {
  Map<String, dynamic>? _d;
  String? _error;
  late final Dio _dio = crearDioCategorias(context);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  int? _sid() => context.read<Preferences>().token?.sucursal?.id;

  Future<void> _cargar() async {
    try {
      final r = await _dio.get<dynamic>('/operacion/inventario/resumen', queryParameters: {if (_sid() != null) 'sucursalId': _sid()});
      if (mounted) setState(() { _d = _m(_cuerpoInv(r)); _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = _errInv(e));
    }
  }

  Future<void> _abrir(String titulo, {String? mes, String? familia, String? solo}) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => InventarioListaPage(titulo: titulo, mes: mes, familia: familia, solo: solo)));
    _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      appBar: AppBar(title: Text(d == null ? 'Inventario' : 'Inventario ${d['ciclo']}'), actions: [IconButton(onPressed: _cargar, icon: const Icon(Icons.refresh))]),
      body: d == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : RefreshIndicator(
              onRefresh: _cargar,
              child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 30), children: [
                _cabecera(d),
                if (_n(d['revisarEstado']) > 0)
                  Card(
                    color: Colors.orange.shade50,
                    child: ListTile(
                      leading: const Icon(Icons.warning_amber_rounded, color: Colors.deepOrange),
                      title: Text('${d['revisarEstado']} producto(s) figuran liquidados pero siguen en el almacén', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      subtitle: const Text('Míralos primero: o ya salieron, o no se liquidó bien.', style: TextStyle(fontSize: 11)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _abrir('Revisar estado', mes: 'REVISAR'),
                    ),
                  ),
                Card(
                  color: Colors.red.shade50,
                  child: ListTile(
                    leading: const Icon(Icons.price_check, color: Colors.red),
                    title: const Text('Revisión del dinero del año', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                    subtitle: const Text('Liquidados sin pago, pagos y ventas que no entraron a caja', style: TextStyle(fontSize: 11)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const InventarioDineroPage())),
                  ),
                ),
                const Padding(padding: EdgeInsets.fromLTRB(4, 14, 4, 6), child: Text('Elige un mes y luego una categoría', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                if (_l(d['meses']).isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No hay productos para inventariar.', textAlign: TextAlign.center)),
                for (final m in _l(d['meses'])) _mes(m),
                const SizedBox(height: 8),
                OutlinedButton.icon(onPressed: () => _abrir('Productos con problema', solo: 'faltantes'), icon: const Icon(Icons.search_off, color: Colors.red), label: Text('Ver productos con problema (${d['noEsta']})')),
              ]),
            ),
    );
  }

  Widget _cabecera(Map<String, dynamic> d) {
    final p = _n(d['porcentaje']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Revisados ${d['revisados']} de ${d['total']}  ($p%)', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: p / 100, minHeight: 10, borderRadius: BorderRadius.circular(6)),
          const SizedBox(height: 8),
          Row(children: [
            Text('✓ Está: ${d['esta']}', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w700)),
            const SizedBox(width: 14),
            Text('⚠ Problemas: ${d['noEsta']}', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w700)),
            const SizedBox(width: 14),
            Text('Faltan: ${d['pendientes']}', style: const TextStyle(color: Colors.black54, fontWeight: FontWeight.w700)),
          ]),
          if (_n(d['noEsta']) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Con problema: ${d['noEsta']}  (falla ${d['falla']} · botados ${d['sinValor']} · salieron sin registrar ${d['salio']} · perdidos ${d['perdido']})', style: const TextStyle(fontSize: 12, color: Colors.deepOrange, fontWeight: FontWeight.w600)),
            ),
        ]),
      ),
    );
  }

  Widget _mes(Map<String, dynamic> m) {
    final total = _n(m['total']);
    final rev = _n(m['revisados']);
    final color = _colorAvance(total, rev);
    return Card(
      child: ExpansionTile(
        shape: const Border(),
        leading: Icon(rev >= total ? Icons.check_circle : Icons.calendar_month, color: color),
        title: Text('${m['etiqueta']}', style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            Expanded(child: LinearProgressIndicator(value: total == 0 ? 1 : rev / total, color: color, minHeight: 6, borderRadius: BorderRadius.circular(4))),
            const SizedBox(width: 8),
            Text('$rev/$total', style: TextStyle(fontWeight: FontWeight.w700, color: color)),
          ]),
        ),
        children: [
          ListTile(
            dense: true,
            leading: const Icon(Icons.select_all),
            title: Text('Todo ${m['etiqueta']}', style: const TextStyle(fontWeight: FontWeight.w700)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _abrir('${m['etiqueta']}', mes: '${m['mes']}'),
          ),
          for (final f in _l(m['familias']))
            ListTile(
              dense: true,
              leading: Icon(Icons.folder_open, color: _colorAvance(_n(f['total']), _n(f['revisados']))),
              title: Text('${f['familia']}'),
              trailing: Text('${f['revisados']}/${f['total']}', style: TextStyle(fontWeight: FontWeight.w800, color: _colorAvance(_n(f['total']), _n(f['revisados'])))),
              onTap: () => _abrir('${f['familia']} · ${m['etiqueta']}', mes: '${m['mes']}', familia: '${f['familia']}'),
            ),
        ],
      ),
    );
  }
}

class InventarioListaPage extends StatefulWidget {
  const InventarioListaPage({super.key, required this.titulo, this.mes, this.familia, this.solo});
  final String titulo;
  final String? mes;
  final String? familia;
  final String? solo;
  @override
  State<InventarioListaPage> createState() => _InventarioListaPageState();
}

class _InventarioListaPageState extends State<InventarioListaPage> {
  List<Map<String, dynamic>>? _items;
  String? _error;
  bool _soloPendientes = false;
  bool _ocupado = false;
  final _buscar = TextEditingController();
  late final Dio _dio = crearDioCategorias(context);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  int _uid() => context.read<Preferences>().token?.id ?? 0;
  int? _sid() => context.read<Preferences>().token?.sucursal?.id;

  Future<void> _cargar() async {
    try {
      final r = await _dio.get<dynamic>('/operacion/inventario/lista', queryParameters: {
        if (widget.mes != null) 'mes': widget.mes,
        if (widget.familia != null) 'familia': widget.familia,
        if (widget.solo != null) 'solo': widget.solo,
        if (_sid() != null) 'sucursalId': _sid(),
      });
      if (mounted) setState(() { _items = _l(_cuerpoInv(r)); _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = _errInv(e));
    }
  }

  /// Marca de inmediato en pantalla y guarda en el servidor; si falla, vuelve atrás y avisa.
  Future<void> _marcar(List<Map<String, dynamic>> bienes, String resultado, {String? nota}) async {
    if (bienes.isEmpty || _ocupado) return;
    final antes = {for (final b in bienes) b['id']: b['resultado']};
    setState(() {
      _ocupado = true;
      for (final b in bienes) {
        b['resultado'] = resultado == 'QUITAR' ? null : resultado;
      }
    });
    try {
      await _dio.post<dynamic>('/operacion/inventario/marcar', data: {'usuarioId': _uid(), 'bienIds': bienes.map((b) => b['id']).toList(), 'resultado': resultado, if (nota != null) 'nota': nota});
    } catch (e) {
      if (mounted) {
        setState(() { for (final b in bienes) { b['resultado'] = antes[b['id']]; } });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se guardó: ${_errInv(e)}'), backgroundColor: Colors.red.shade700));
      }
    }
    if (mounted) setState(() => _ocupado = false);
  }

  /// Pregunta qué pasó con el producto y dónde está. Todo lo que no es "Está" exige explicarlo.
  Future<void> _otroEstado(Map<String, dynamic> b) async {
    String sel = (_estados.containsKey(b['resultado']) ? b['resultado'] : 'NO_ESTA') as String;
    final nota = TextEditingController(text: '${b['nota'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: Text('${b['descripcion']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('¿Qué pasa con este producto?', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final e in _estados.entries)
                RadioListTile<String>(dense: true, contentPadding: EdgeInsets.zero, value: e.key, groupValue: sel, onChanged: (v) => setD(() => sel = v!), title: Text(e.value[0] as String, style: const TextStyle(fontSize: 13))),
              TextField(controller: nota, maxLines: 2, decoration: const InputDecoration(labelText: '¿Dónde está o qué pasó? (obligatorio)', hintText: 'Ej: en el depósito, no prende, lo recogió el cliente el 12/12', border: OutlineInputBorder())),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => nota.text.trim().length < 3 ? ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Escribe dónde está o qué pasó'))) : Navigator.pop(c, true), child: const Text('Guardar')),
          ],
        ),
      ),
    );
    if (ok == true) {
      b['nota'] = nota.text.trim();
      await _marcar([b], sel, nota: nota.text.trim());
    }
  }

  Future<void> _tocar(Map<String, dynamic> b, String resultado) async {
    // tocar de nuevo la misma marca la quita
    await _marcar([b], b['resultado'] == resultado ? 'QUITAR' : resultado);
  }

  Future<void> _todoEsta() async {
    final pend = (_items ?? []).where((b) => b['resultado'] == null && b['revisarEstado'] != true).toList();
    if (pend.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Están todos?'),
        content: Text('Vas a marcar ${pend.length} producto(s) como "Está". Hazlo solo si ya los viste uno por uno en el local.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sí, están'))],
      ),
    );
    if (ok == true) await _marcar(pend, 'ESTA');
  }

  @override
  Widget build(BuildContext context) {
    final todos = _items;
    final q = _buscar.text.trim().toLowerCase();
    final vis = (todos ?? []).where((b) {
      if (_soloPendientes && b['resultado'] != null) return false;
      if (q.isEmpty) return true;
      final t = '${b['codigo']} ${b['descripcion']} ${b['marca']} ${b['modelo']} ${b['serie']} ${b['placa']} ${b['prestamo']}'.toLowerCase();
      return q.split(RegExp(r'\s+')).every(t.contains);
    }).toList();
    final hechos = (todos ?? []).where((b) => b['resultado'] != null).length;
    return Scaffold(
      appBar: AppBar(title: Text(widget.titulo, style: const TextStyle(fontSize: 16)), actions: [IconButton(onPressed: _cargar, icon: const Icon(Icons.refresh))]),
      body: todos == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                child: Column(children: [
                  Row(children: [
                    Text('Revisados $hechos de ${todos.length}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    const Spacer(),
                    const Text('Solo pendientes'),
                    Switch(value: _soloPendientes, onChanged: (v) => setState(() => _soloPendientes = v)),
                  ]),
                  TextField(controller: _buscar, onChanged: (_) => setState(() {}), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar por código, nombre, serie o placa', isDense: true, border: OutlineInputBorder())),
                ]),
              ),
              Expanded(
                child: vis.isEmpty
                    ? Center(child: Text(todos.isEmpty ? 'No hay productos aquí.' : (_soloPendientes ? '¡Todo revisado en esta lista! 🎉' : 'Nada coincide con la búsqueda.')))
                    : ListView.builder(padding: const EdgeInsets.fromLTRB(10, 4, 10, 90), itemCount: vis.length, itemBuilder: (_, i) => _fila(vis[i])),
              ),
            ]),
      bottomNavigationBar: todos == null || widget.mes == 'REVISAR'
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: FilledButton.icon(onPressed: _ocupado ? null : _todoEsta, icon: const Icon(Icons.done_all), label: const Text('Marcar todos los pendientes como "Está"')),
              ),
            ),
    );
  }

  Widget _fila(Map<String, dynamic> b) {
    final r = b['resultado'];
    final color = _colEstado(r is String ? r : null);
    final detalle = [b['marca'], b['modelo'], if ('${b['serie'] ?? ''}'.isNotEmpty) 'Serie ${b['serie']}', if ('${b['placa'] ?? ''}'.isNotEmpty) 'Placa ${b['placa']}'].where((e) => e != null && '$e'.isNotEmpty).join(' · ');
    final img = '${b['imagen'] ?? ''}';
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: color, width: r == null ? 1 : 2)),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: img.isEmpty
                  ? Container(width: 64, height: 64, color: Colors.grey.shade200, child: const Icon(Icons.inventory_2_outlined))
                  : Image.network('$endPointPrincipal/$img', width: 64, height: 64, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(width: 64, height: 64, color: Colors.grey.shade200, child: const Icon(Icons.broken_image))),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${b['descripcion']}', style: const TextStyle(fontWeight: FontWeight.w800), maxLines: 2, overflow: TextOverflow.ellipsis),
                Text('${b['codigo']}${b['prestamo'] != null ? ' · Préstamo ${b['prestamo']}' : ''}${b['zona'] != null ? ' · ${b['zona']}' : ''}', style: const TextStyle(fontSize: 11, color: Colors.black54)),
                if (detalle.isNotEmpty) Text(detalle, style: const TextStyle(fontSize: 11, color: Colors.black54), maxLines: 2, overflow: TextOverflow.ellipsis),
                if (b['revisarEstado'] == true)
                  Container(margin: const EdgeInsets.only(top: 4), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: Colors.orange.shade100, borderRadius: BorderRadius.circular(6)), child: Text('Figura ${'${b['estadoPrestamo']}'.toLowerCase()}: revisar', style: const TextStyle(fontSize: 11, color: Colors.deepOrange, fontWeight: FontWeight.w700))),
              ]),
            ),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: _boton('✓ Está', r == 'ESTA', Colors.green, () => _tocar(b, 'ESTA'))),
            const SizedBox(width: 8),
            Expanded(child: _boton(r != null && r != 'ESTA' ? '⚠ ${_txtEstado(r is String ? r : null)}' : '⚠ Otro estado', r != null && r != 'ESTA', color, () => _otroEstado(b))),
          ]),
          if (r != null && r != 'ESTA' && '${b['nota'] ?? ''}'.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('📝 ${b['nota']}', style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600))),
        ]),
      ),
    );
  }

  Widget _boton(String t, bool activo, Color c, VoidCallback f) => SizedBox(
        height: 42,
        child: activo
            ? FilledButton(style: FilledButton.styleFrom(backgroundColor: c), onPressed: _ocupado ? null : f, child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)))
            : OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: c, side: BorderSide(color: c)), onPressed: _ocupado ? null : f, child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700))),
      );
}


class InventarioDineroPage extends StatefulWidget {
  const InventarioDineroPage({super.key});
  @override
  State<InventarioDineroPage> createState() => _InventarioDineroPageState();
}

class _InventarioDineroPageState extends State<InventarioDineroPage> {
  Map<String, dynamic>? _d;
  String? _error;
  late final Dio _dio = crearDioCategorias(context);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final sid = context.read<Preferences>().token?.sucursal?.id;
      final r = await _dio.get<dynamic>('/operacion/inventario/dinero', queryParameters: {if (sid != null) 'sucursalId': sid});
      if (mounted) setState(() { _d = _m(_cuerpoInv(r)); _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = _errInv(e));
    }
  }

  String _linea(Map<String, dynamic> f) {
    final partes = <String>[];
    if (f['codigo'] != null) partes.add('Préstamo ${f['codigo']}');
    if (f['prestamo'] != null) partes.add('Préstamo ${f['prestamo']}');
    if (f['documento'] != null) partes.add('${f['documento']} #${f['id']}');
    if (f['fecha'] != null) partes.add('${f['fecha']}');
    if (f['sucursal'] != null) partes.add('${f['sucursal']}');
    final monto = f['falta'] ?? f['total'] ?? f['monto'];
    if (monto != null) partes.add('S/ ${(double.tryParse('$monto') ?? 0).toStringAsFixed(2)}');
    return partes.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      appBar: AppBar(title: const Text('Revisión del dinero'), actions: [IconButton(onPressed: _cargar, icon: const Icon(Icons.refresh))]),
      body: d == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : ListView(padding: const EdgeInsets.all(12), children: [
              Card(
                color: d['todoBien'] == true ? Colors.green.shade50 : Colors.red.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(d['todoBien'] == true ? '✓ Todo cuadra: no encontré cobros ni liquidaciones sin respaldo en ${d['ciclo']}.' : 'Hay cosas por revisar. Abre cada punto y confirma con el expediente y la caja. Esta pantalla solo mira: no cambia nada.', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              for (final b in _l(d['bloques']))
                Card(
                  child: ExpansionTile(
                    shape: const Border(),
                    leading: Icon(_n(b['cantidad']) == 0 ? Icons.check_circle : Icons.warning_amber_rounded, color: _n(b['cantidad']) == 0 ? Colors.green : Colors.red),
                    title: Text('${b['titulo']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                    subtitle: Text(_n(b['cantidad']) == 0 ? 'Sin problemas' : '${b['cantidad']} caso(s)${b['monto'] != null ? ' · S/ ${(double.tryParse('${b['monto']}') ?? 0).toStringAsFixed(2)}' : ''}', style: TextStyle(color: _n(b['cantidad']) == 0 ? Colors.green : Colors.red, fontWeight: FontWeight.w700, fontSize: 12)),
                    children: [
                      Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Align(alignment: Alignment.centerLeft, child: Text('${b['explica']}', style: const TextStyle(fontSize: 12, color: Colors.black54)))),
                      for (final f in _l(b['filas'])) ListTile(dense: true, title: Text(_linea(f), style: const TextStyle(fontSize: 13))),
                      if (_n(b['cantidad']) > _l(b['filas']).length) Padding(padding: const EdgeInsets.all(8), child: Text('… y ${_n(b['cantidad']) - _l(b['filas']).length} más', style: const TextStyle(color: Colors.black54))),
                    ],
                  ),
                ),
            ]),
    );
  }
}
