import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/sesion_segura.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

// ---------------------------------------------------------------------------
// Módulo "Tienda Web": la página pública donde se ven los artículos y vehículos
// a la venta. Todo lo que está a la venta con precio y foto se publica solo.
// Desde aquí: encender o apagar la página, elegir qué se ve y cómo, cambiar los
// datos del negocio y ver lo que revisa el sistema. Usa las rutas /web-admin.
// ---------------------------------------------------------------------------

Dio _dioWeb(BuildContext c) {
  final dio = crearDio(BaseOptions(
    baseUrl: endPointPrincipal,
    connectTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(seconds: 90),
  ));
  final u = c.read<Preferences>().token;
  if (u != null) {
    dio.options.headers['x-usuario-id'] = u.id.toString();
    dio.options.headers['x-usuario-nombre'] =
        Uri.encodeComponent('${u.nombre ?? ''} ${u.apellido ?? ''}'.trim());
  }
  return dio;
}

int _uid(BuildContext c) => c.read<Preferences>().token?.id ?? 0;

dynamic _cuerpoWeb(Response<dynamic> r) {
  final data = r.data;
  return data is Map ? data['body'] : null;
}

String _errWeb(Object e) {
  if (e is DioException) {
    final data = e.response?.data;
    if (data is Map && data['message'] != null) {
      final m = data['message'];
      return m is List ? m.join(', ') : m.toString();
    }
    return e.message ?? 'Error de conexión';
  }
  return e.toString();
}

void _aviso(BuildContext c, String t) {
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t)));
}

Future<void> _abrir(String url) async {
  final u = Uri.tryParse(url);
  if (u == null) return;
  await launchUrl(u, mode: LaunchMode.externalApplication);
}

class TiendaWebView extends StatefulWidget {
  const TiendaWebView({Key? key}) : super(key: key);

  @override
  State<TiendaWebView> createState() => _TiendaWebViewState();
}

class _TiendaWebViewState extends State<TiendaWebView> {
  Map<String, dynamic>? _estado;
  String? _error;
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = _estado == null;
      _error = null;
    });
    try {
      final r = await _dioWeb(context)
          .get<dynamic>('/web-admin/estado', queryParameters: {'usuarioId': _uid(context)});
      final b = _cuerpoWeb(r);
      if (!mounted) return;
      setState(() {
        _estado = b is Map ? Map<String, dynamic>.from(b) : null;
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _errWeb(e);
        _cargando = false;
      });
    }
  }

  Future<bool> _guardarConfig(Map<String, dynamic> cambios) async {
    try {
      await _dioWeb(context).put<dynamic>('/web-admin/config', data: {'usuarioId': _uid(context), ...cambios});
      await _cargar();
      return true;
    } catch (e) {
      if (mounted) _aviso(context, _errWeb(e));
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) return const Center(child: CircularProgressIndicator());
    if (_error != null || _estado == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error ?? 'No se pudo cargar la tienda web', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            ElevatedButton(onPressed: _cargar, child: const Text('Reintentar')),
          ]),
        ),
      );
    }
    final e = _estado!;
    return DefaultTabController(
      length: 4,
      child: Column(children: [
        const TabBar(
          isScrollable: true,
          labelColor: Colors.blue,
          unselectedLabelColor: Colors.black54,
          tabs: [Tab(text: 'Resumen'), Tab(text: 'Productos'), Tab(text: 'Ajustes'), Tab(text: 'Revisión')],
        ),
        Expanded(
          child: TabBarView(children: [
            _ResumenTab(estado: e, onGuardar: _guardarConfig, onRecargar: _cargar),
            _ProductosTab(onCambio: _cargar),
            _AjustesTab(estado: e, onGuardar: _guardarConfig, onRecargar: _cargar),
            const _RevisionTab(),
          ]),
        ),
      ]),
    );
  }
}

// ───────────────────────────── RESUMEN ─────────────────────────────

class _ResumenTab extends StatelessWidget {
  const _ResumenTab({required this.estado, required this.onGuardar, required this.onRecargar});
  final Map<String, dynamic> estado;
  final Future<bool> Function(Map<String, dynamic>) onGuardar;
  final Future<void> Function() onRecargar;

  Widget _cifra(String t, dynamic v, Color c) => Expanded(
        child: Container(
          margin: const EdgeInsets.all(3),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: c.withOpacity(0.08), borderRadius: BorderRadius.circular(10)),
          child: Column(children: [
            Text('${v ?? 0}', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: c)),
            Text(t, style: const TextStyle(fontSize: 11), textAlign: TextAlign.center),
          ]),
        ),
      );

  Widget _enlace(BuildContext context, String titulo, String ayuda, String url) {
    return Card(
      child: ListTile(
        title: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text('$ayuda\n$url', style: const TextStyle(fontSize: 12)),
        isThreeLine: true,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            tooltip: 'Copiar',
            icon: const Icon(Icons.copy),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: url));
              if (context.mounted) _aviso(context, 'Enlace copiado');
            },
          ),
          IconButton(tooltip: 'Abrir', icon: const Icon(Icons.open_in_new), onPressed: () => _abrir(url)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = Map<String, dynamic>.from(estado['config'] as Map);
    final c = Map<String, dynamic>.from((estado['cifras'] as Map?) ?? {});
    final en = Map<String, dynamic>.from((estado['enlaces'] as Map?) ?? {});
    final activo = cfg['activo'] == true;
    final rev = estado['ultimaRevision'];
    final pagina = '${en['pagina'] ?? ''}';
    return RefreshIndicator(
      onRefresh: onRecargar,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          color: activo ? Colors.green.shade50 : Colors.orange.shade50,
          child: SwitchListTile(
            title: Text(activo ? 'Página pública ENCENDIDA' : 'Página pública APAGADA',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(activo
                ? 'Cualquiera con el enlace puede ver los artículos. Lo que se vende sale solo.'
                : 'Nadie la ve todavía. Usa la vista previa para revisarla antes de encenderla.'),
            value: activo,
            onChanged: (v) async {
              if (v && '${cfg['whatsapp'] ?? ''}'.isEmpty) {
                final seguir = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Falta el WhatsApp'),
                    content: const Text(
                        'Sin WhatsApp, los clientes no tendrán cómo escribirte desde la página. Ve a Ajustes y ponlo antes de encender. ¿Encender igual?'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No, primero lo pongo')),
                      TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Encender igual')),
                    ],
                  ),
                );
                if (seguir != true) return;
              }
              final ok = await onGuardar({'activo': v});
              if (ok && context.mounted) _aviso(context, v ? 'Página encendida' : 'Página apagada');
            },
          ),
        ),
        const SizedBox(height: 6),
        Row(children: [
          _cifra('A la venta', c['aLaVenta'], Colors.blue),
          _cifra('Publicados', c['publicados'], Colors.green),
          _cifra('Sin publicar', c['sinPublicar'], Colors.orange),
        ]),
        Row(children: [
          _cifra('Con problemas', c['conProblemas'], Colors.red),
          _cifra('Destacados', c['destacados'], Colors.purple),
          _cifra('Visitas a fichas', c['vistas'], Colors.teal),
        ]),
        const SizedBox(height: 10),
        if (rev is Map)
          Card(
            child: ListTile(
              leading: Icon(Icons.fact_check, color: (rev['altos'] ?? 0) > 0 ? Colors.red : Colors.green),
              title: Text((rev['altos'] ?? 0) > 0
                  ? '${rev['altos']} problema(s) graves en la última revisión'
                  : 'La última revisión no encontró problemas graves'),
              subtitle: Text('${rev['medios'] ?? 0} medios · ${rev['bajos'] ?? 0} leves. Mira la pestaña Revisión.'),
            ),
          ),
        const Padding(padding: EdgeInsets.fromLTRB(4, 10, 4, 4), child: Text('Enlaces', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
        _enlace(context, 'Vista previa', 'Funciona aunque la página esté apagada. No la compartas.', '${en['vistaPrevia'] ?? ''}'),
        _enlace(context, 'Página pública', en['enlaceActivo'] == 'propio' ? 'Tu dirección propia' : 'Todavía con la dirección del servidor (se cambia al comprar el dominio)', pagina),
        _enlace(context, 'Catálogo para Facebook / Google', 'Se pega en Facebook (Catálogo) y Google Merchant: se actualiza solo.', '${en['catalogoFacebook'] ?? ''}'),
        _enlace(context, 'Mapa del sitio', 'Para Google Search Console.', '${en['mapaDelSitio'] ?? ''}'),
        const Padding(padding: EdgeInsets.fromLTRB(4, 10, 4, 4), child: Text('Compartir la página', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
        Row(children: [
          Expanded(
            child: ElevatedButton.icon(
              icon: const Icon(Icons.chat),
              label: const Text('WhatsApp'),
              onPressed: activo
                  ? () => _abrir('https://wa.me/?text=${Uri.encodeComponent('Mira lo que tenemos a la venta: $pagina')}')
                  : null,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ElevatedButton.icon(
              icon: const Icon(Icons.facebook),
              label: const Text('Facebook'),
              onPressed: activo ? () => _abrir('https://www.facebook.com/sharer/sharer.php?u=${Uri.encodeComponent(pagina)}') : null,
            ),
          ),
        ]),
        if (!activo)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Se activan cuando enciendas la página.', style: TextStyle(fontSize: 12, color: Colors.black54)),
          ),
        const SizedBox(height: 30),
      ]),
    );
  }
}

// ───────────────────────────── PRODUCTOS ─────────────────────────────

class _ProductosTab extends StatefulWidget {
  const _ProductosTab({required this.onCambio});
  final Future<void> Function() onCambio;

  @override
  State<_ProductosTab> createState() => _ProductosTabState();
}

class _ProductosTabState extends State<_ProductosTab> {
  final _q = TextEditingController();
  String _filtro = '';
  final List<Map<String, dynamic>> _items = [];
  int _total = 0;
  bool _cargando = true;
  String? _error;

  static const _filtros = <String, String>{
    '': 'Todos',
    'PUBLICADOS': 'Publicados',
    'NO_PUBLICADOS': 'No publicados',
    'DESTACADOS': 'Destacados',
    'OCULTOS': 'Ocultos',
    'PROBLEMAS': 'Con problemas',
  };

  @override
  void initState() {
    super.initState();
    _cargar(reiniciar: true);
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _cargar({bool reiniciar = false}) async {
    if (reiniciar) {
      _items.clear();
      _total = 0;
    }
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await _dioWeb(context).get<dynamic>('/web-admin/items', queryParameters: {
        'usuarioId': _uid(context),
        'offset': _items.length,
        'limit': 40,
        if (_q.text.trim().isNotEmpty) 'q': _q.text.trim(),
        if (_filtro.isNotEmpty) 'filtro': _filtro,
      });
      final b = _cuerpoWeb(r);
      if (!mounted) return;
      setState(() {
        if (b is Map) {
          _total = (b['total'] as num?)?.toInt() ?? 0;
          for (final x in (b['items'] as List? ?? [])) {
            _items.add(Map<String, dynamic>.from(x as Map));
          }
        }
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _errWeb(e);
        _cargando = false;
      });
    }
  }

  Future<void> _ajustar(Map<String, dynamic> it, Map<String, dynamic> cambios, String ok) async {
    try {
      await _dioWeb(context).put<dynamic>('/web-admin/items/${it['id']}', data: {'usuarioId': _uid(context), ...cambios});
      if (mounted) _aviso(context, ok);
      await _cargar(reiniciar: true);
      await widget.onCambio();
    } catch (e) {
      if (mounted) _aviso(context, _errWeb(e));
    }
  }

  Future<void> _editar(Map<String, dynamic> it) async {
    final t = TextEditingController(text: '${it['titulo'] ?? ''}');
    final d = TextEditingController(text: '${it['descripcion'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cómo se ve en la página'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: t, maxLength: 120, decoration: InputDecoration(labelText: 'Nombre propio', helperText: 'Vacío = automático (${it['nombre']})')),
            TextField(controller: d, maxLength: 800, maxLines: 4, decoration: const InputDecoration(labelText: 'Descripción propia', helperText: 'Vacío = se arma sola. No pongas datos del cliente.')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
        ],
      ),
    );
    final nuevoT = t.text;
    final nuevoD = d.text;
    t.dispose();
    d.dispose();
    if (ok == true) await _ajustar(it, {'titulo': nuevoT, 'descripcion': nuevoD}, 'Guardado');
  }

  Color _colorNivel(String n) => n == 'ALTO' ? Colors.red : (n == 'MEDIO' ? Colors.orange : Colors.blueGrey);

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: TextField(
          controller: _q,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _cargar(reiniciar: true),
          decoration: InputDecoration(
            hintText: 'Buscar por nombre o código',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(icon: const Icon(Icons.clear), onPressed: () {
              _q.clear();
              _cargar(reiniciar: true);
            }),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            isDense: true,
          ),
        ),
      ),
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          children: _filtros.entries
              .map((f) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                    child: ChoiceChip(
                      label: Text(f.value),
                      selected: _filtro == f.key,
                      onSelected: (_) {
                        _filtro = f.key;
                        _cargar(reiniciar: true);
                      },
                    ),
                  ))
              .toList(),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Align(alignment: Alignment.centerLeft, child: Text('$_total artículo(s)', style: const TextStyle(fontSize: 12, color: Colors.black54))),
      ),
      if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.red))),
      Expanded(
        child: ListView.builder(
          itemCount: _items.length + 1,
          itemBuilder: (ctx, i) {
            if (i == _items.length) {
              if (_cargando) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
              if (_items.length < _total) {
                return Padding(padding: const EdgeInsets.all(12), child: OutlinedButton(onPressed: () => _cargar(), child: const Text('Ver más')));
              }
              return const SizedBox(height: 30);
            }
            final it = _items[i];
            final publicado = it['publicado'] == true;
            final probs = (it['problemas'] as List? ?? []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
            final precio = it['precio'];
            return Card(
              margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: ListTile(
                leading: Icon(it['destacado'] == true ? Icons.star : (publicado ? Icons.public : Icons.public_off),
                    color: it['destacado'] == true ? Colors.amber : (publicado ? Colors.green : Colors.grey)),
                title: Text('${it['nombre']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${it['codigo']} · ${it['categoria']} · ${precio == null ? 'sin precio' : 'S/ $precio'} · ${it['vistas'] ?? 0} vistas',
                      style: const TextStyle(fontSize: 12)),
                  if (!publicado && it['motivoNoPublicado'] != null)
                    Text('No se ve: ${it['motivoNoPublicado']}', style: const TextStyle(fontSize: 12, color: Colors.orange)),
                  for (final p in probs.where((p) => p['nivel'] != 'BAJO').take(2))
                    Text('• ${p['texto']}', style: TextStyle(fontSize: 12, color: _colorNivel('${p['nivel']}'))),
                ]),
                isThreeLine: true,
                trailing: PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'ocultar') _ajustar(it, {'publicar': false}, 'Oculto de la página');
                    if (v == 'mostrar') _ajustar(it, {'publicar': true}, 'Se mostrará si tiene precio y foto');
                    if (v == 'auto') _ajustar(it, {'publicar': null}, 'Vuelve a automático');
                    if (v == 'destacar') _ajustar(it, {'destacado': true}, 'Destacado');
                    if (v == 'quitar') _ajustar(it, {'destacado': false}, 'Ya no es destacado');
                    if (v == 'editar') _editar(it);
                  },
                  itemBuilder: (_) => [
                    if (it['forzado'] != 0) const PopupMenuItem(value: 'ocultar', child: Text('Ocultar de la página')),
                    if (it['forzado'] == 0) const PopupMenuItem(value: 'mostrar', child: Text('Volver a mostrar')),
                    if (it['forzado'] != null) const PopupMenuItem(value: 'auto', child: Text('Dejar en automático')),
                    if (it['destacado'] != true) const PopupMenuItem(value: 'destacar', child: Text('Destacar en la portada')),
                    if (it['destacado'] == true) const PopupMenuItem(value: 'quitar', child: Text('Quitar de destacados')),
                    const PopupMenuItem(value: 'editar', child: Text('Cambiar nombre / descripción')),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

// ───────────────────────────── AJUSTES ─────────────────────────────

class _AjustesTab extends StatefulWidget {
  const _AjustesTab({required this.estado, required this.onGuardar, required this.onRecargar});
  final Map<String, dynamic> estado;
  final Future<bool> Function(Map<String, dynamic>) onGuardar;
  final Future<void> Function() onRecargar;

  @override
  State<_AjustesTab> createState() => _AjustesTabState();
}

class _Campo {
  const _Campo(this.clave, this.etiqueta, this.ayuda, {this.lineas = 1, this.teclado});
  final String clave;
  final String etiqueta;
  final String ayuda;
  final int lineas;
  final TextInputType? teclado;
}

class _AjustesTabState extends State<_AjustesTab> {
  static const _campos = <_Campo>[
    _Campo('nombre', 'Nombre del negocio', 'Sale arriba en la página'),
    _Campo('eslogan', 'Frase principal', 'Ej.: Artefactos y vehículos a la venta'),
    _Campo('whatsapp', 'WhatsApp', 'Con código de país: 51987654321', teclado: TextInputType.phone),
    _Campo('telefono', 'Teléfono (opcional)', 'Para llamadas', teclado: TextInputType.phone),
    _Campo('correo', 'Correo (opcional)', '', teclado: TextInputType.emailAddress),
    _Campo('direccion', 'Dirección', 'Si no eliges sucursales abajo, se muestra esta', lineas: 2),
    _Campo('horario', 'Horario de atención', '', lineas: 2),
    _Campo('mapsUrl', 'Enlace de Google Maps', 'Pega el enlace de "Compartir" de tu ubicación (https://...)'),
    _Campo('sucursalesVisibles', 'Sucursales que se muestran', 'Números separados por coma (ej. 1,3). Vacío = ninguna', teclado: TextInputType.number),
    _Campo('facebookUrl', 'Enlace de Facebook', 'https://facebook.com/...'),
    _Campo('instagramUrl', 'Enlace de Instagram', 'https://instagram.com/...'),
    _Campo('tiktokUrl', 'Enlace de TikTok', 'https://tiktok.com/@...'),
    _Campo('urlBase', 'Dirección propia de la página', 'Cuando tengas dominio: https://www.minegocio.com (sin / al final)'),
    _Campo('colorPrincipal', 'Color principal', 'Ej.: #0B3BB5'),
    _Campo('textoGarantia', 'Mensaje de garantía', 'Escribe solo lo que de verdad ofreces', lineas: 2),
    _Campo('textoPago', 'Formas de pago', '', lineas: 2),
    _Campo('textoEntrega', 'Entrega / recojo', '', lineas: 2),
    _Campo('googleVerificacion', 'Código de Google Search Console', 'Opcional: lo da Google al verificar la página'),
    _Campo('metaPixel', 'Pixel de Facebook (opcional)', 'Solo el número'),
  ];

  static const _interruptores = <String, String>{
    'autoPublicar': 'Publicar solo todo lo que se pone a la venta',
    'exigirPrecio': 'No publicar artículos sin precio',
    'exigirFoto': 'No publicar artículos sin foto',
    'mostrarPrecio': 'Mostrar los precios en la página',
  };

  final Map<String, TextEditingController> _ctl = {};
  final Map<String, bool> _sw = {};
  List<Map<String, dynamic>> _cats = [];
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    final cfg = Map<String, dynamic>.from(widget.estado['config'] as Map);
    for (final c in _campos) {
      _ctl[c.clave] = TextEditingController(text: '${cfg[c.clave] ?? ''}');
    }
    for (final k in _interruptores.keys) {
      _sw[k] = cfg[k] == true;
    }
    _cats = (widget.estado['categorias'] as List? ?? []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
  }

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() => _guardando = true);
    final datos = <String, dynamic>{for (final c in _campos) c.clave: _ctl[c.clave]!.text.trim(), ..._sw};
    final ok = await widget.onGuardar(datos);
    if (mounted) {
      setState(() => _guardando = false);
      if (ok) _aviso(context, 'Ajustes guardados');
    }
  }

  Future<void> _guardarCategorias() async {
    try {
      final lista = <Map<String, dynamic>>[
        for (var i = 0; i < _cats.length; i++) {..._cats[i], 'orden': i + 1}
      ];
      await _dioWeb(context).put<dynamic>('/web-admin/categorias', data: {'usuarioId': _uid(context), 'categorias': lista});
      if (mounted) _aviso(context, 'Categorías guardadas');
      await widget.onRecargar();
    } catch (e) {
      if (mounted) _aviso(context, _errWeb(e));
    }
  }

  Future<void> _renombrar(int i) async {
    final t = TextEditingController(text: '${_cats[i]['nombre']}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nombre de la categoría'),
        content: TextField(controller: t, maxLength: 60),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Aceptar')),
        ],
      ),
    );
    final nuevo = t.text.trim();
    t.dispose();
    if (ok == true && nuevo.isNotEmpty) setState(() => _cats[i]['nombre'] = nuevo);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(12), children: [
      const Text('Datos del negocio y de la página', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      const SizedBox(height: 8),
      for (final c in _campos)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: _ctl[c.clave],
            minLines: 1,
            maxLines: c.lineas,
            keyboardType: c.teclado,
            decoration: InputDecoration(labelText: c.etiqueta, helperText: c.ayuda.isEmpty ? null : c.ayuda, helperMaxLines: 2, border: const OutlineInputBorder(), isDense: true),
          ),
        ),
      for (final e in _interruptores.entries)
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(e.value),
          value: _sw[e.key] ?? false,
          onChanged: (v) => setState(() => _sw[e.key] = v),
        ),
      const SizedBox(height: 8),
      ElevatedButton.icon(
        onPressed: _guardando ? null : _guardar,
        icon: _guardando ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save),
        label: const Text('Guardar ajustes'),
      ),
      const Divider(height: 36),
      const Text('Categorías', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      const Text('Cambia el nombre, el orden o escóndelas. Solo se ven las que tienen artículos.', style: TextStyle(fontSize: 12, color: Colors.black54)),
      const SizedBox(height: 6),
      for (var i = 0; i < _cats.length; i++)
        Card(
          child: ListTile(
            dense: true,
            leading: Text('${_cats[i]['icono'] ?? ''}', style: const TextStyle(fontSize: 22)),
            title: Text('${_cats[i]['nombre']}'),
            onTap: () => _renombrar(i),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                icon: const Icon(Icons.arrow_upward, size: 20),
                onPressed: i == 0
                    ? null
                    : () => setState(() {
                          final x = _cats.removeAt(i);
                          _cats.insert(i - 1, x);
                        }),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_downward, size: 20),
                onPressed: i == _cats.length - 1
                    ? null
                    : () => setState(() {
                          final x = _cats.removeAt(i);
                          _cats.insert(i + 1, x);
                        }),
              ),
              Switch(value: _cats[i]['visible'] != false, onChanged: (v) => setState(() => _cats[i]['visible'] = v)),
            ]),
          ),
        ),
      const SizedBox(height: 6),
      OutlinedButton.icon(onPressed: _guardarCategorias, icon: const Icon(Icons.save_outlined), label: const Text('Guardar categorías')),
      const SizedBox(height: 40),
    ]);
  }
}

// ───────────────────────────── REVISIÓN ─────────────────────────────

class _RevisionTab extends StatefulWidget {
  const _RevisionTab();

  @override
  State<_RevisionTab> createState() => _RevisionTabState();
}

class _RevisionTabState extends State<_RevisionTab> {
  List<Map<String, dynamic>> _problemas = [];
  List<Map<String, dynamic>> _mov = [];
  String? _fecha;
  int _publicados = 0;
  bool _cargando = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar(false);
  }

  Future<void> _cargar(bool ahora) async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final dio = _dioWeb(context);
      final uid = _uid(context);
      final r = await dio.get<dynamic>('/web-admin/revision', queryParameters: {'usuarioId': uid, if (ahora) 'ahora': '1'});
      final m = await dio.get<dynamic>('/web-admin/movimientos', queryParameters: {'usuarioId': uid});
      final b = _cuerpoWeb(r);
      final mb = _cuerpoWeb(m);
      if (!mounted) return;
      setState(() {
        if (b is Map) {
          _problemas = (b['problemas'] as List? ?? []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
          _fecha = b['fecha']?.toString();
          _publicados = (b['publicados'] as num?)?.toInt() ?? 0;
        }
        _mov = (mb is List ? mb : []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _errWeb(e);
        _cargando = false;
      });
    }
  }

  Color _c(String n) => n == 'ALTO' ? Colors.red : (n == 'MEDIO' ? Colors.orange : Colors.blueGrey);

  String _hora(dynamic f) {
    final d = DateTime.tryParse('${f ?? ''}');
    if (d == null) return '';
    final l = d.toUtc().subtract(const Duration(hours: 5));
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(l.day)}/${dos(l.month)} ${dos(l.hour)}:${dos(l.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () => _cargar(false),
      child: ListView(padding: const EdgeInsets.all(12), children: [
        const Text('El sistema revisa la página cada hora y te avisa al celular si hay algo grave.', style: TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 8),
        ElevatedButton.icon(onPressed: _cargando ? null : () => _cargar(true), icon: const Icon(Icons.refresh), label: const Text('Revisar ahora')),
        if (_fecha != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Revisado: ${_hora(_fecha)} · $_publicados publicados', style: const TextStyle(fontSize: 12))),
        if (_cargando) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        if (!_cargando && _error == null && _problemas.isEmpty)
          const Card(child: ListTile(leading: Icon(Icons.check_circle, color: Colors.green), title: Text('Todo en orden'), subtitle: Text('No hay problemas que atender'))),
        for (final p in _problemas)
          Card(
            child: ListTile(
              dense: true,
              leading: Icon(p['nivel'] == 'ALTO' ? Icons.error : (p['nivel'] == 'MEDIO' ? Icons.warning_amber : Icons.info_outline), color: _c('${p['nivel']}')),
              title: Text('${p['texto']}'),
            ),
          ),
        const SizedBox(height: 14),
        const Text('Lo último que se publicó o se retiró', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 4),
        if (_mov.isEmpty) const Text('Todavía no hay movimientos. Aparecen cuando la página está encendida.', style: TextStyle(fontSize: 12, color: Colors.black54)),
        for (final m in _mov)
          ListTile(
            dense: true,
            leading: Icon(m['hasta'] == null ? Icons.add_circle : Icons.remove_circle, color: m['hasta'] == null ? Colors.green : Colors.grey),
            title: Text('${m['nombre'] ?? 'Artículo ${m['bienId']}'}'),
            subtitle: Text(m['hasta'] == null ? 'Publicado ${_hora(m['desde'])}' : 'Retirado ${_hora(m['hasta'])} — ${m['motivo'] ?? ''}'),
          ),
        const SizedBox(height: 30),
      ]),
    );
  }
}
