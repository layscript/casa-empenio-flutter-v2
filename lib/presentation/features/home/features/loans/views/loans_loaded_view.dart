import 'package:casa_empenio_pe/presentation/app/utils/escaner_bien.dart';
import 'package:casa_empenio_pe/presentation/app/utils/donde_esta.dart';
import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/assets/assets.dart';
import 'package:casa_empenio_pe/presentation/app/config/config.dart';
import 'package:casa_empenio_pe/presentation/app/utils/utils.dart';
import 'package:casa_empenio_pe/presentation/app/utils/expediente_page.dart';
import 'package:casa_empenio_pe/presentation/app/widgets/widgets.dart';
import 'package:casa_empenio_pe/presentation/features/auth/auth.dart';
import 'package:casa_empenio_pe/presentation/app/utils/operacion_view.dart' show mostrarVisita, mostrarVisitaPidiendoPrestamo;
import 'package:casa_empenio_pe/presentation/features/home/features/loans/blocs/loans_bloc/loans_bloc.dart';
import 'package:casa_empenio_pe/presentation/features/home/features/loans/feature/loans_step/views/loans_step_view.dart';
import 'package:casa_empenio_pe/presentation/features/home/features/loans/views/loan_client_view.dart';
import 'package:casa_empenio_pe/presentation/features/home/features/loans/widgets/panel_prestamos.dart';
import 'package:casa_empenio_pe/presentation/features/home/features/loans/widgets/widgets.dart';
import 'package:casa_empenio_pe/presentation/features/home/features/products/widgets/registrar_compra_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

class LoansLoadedView extends StatefulWidget {
  const LoansLoadedView({
    super.key,
    required this.loansBloc,
    required this.state,
  });
  final LoansBloc loansBloc;
  final LoansState state;

  @override
  State<LoansLoadedView> createState() => _LoansLoadedViewState();
}

class _LoansLoadedViewState extends State<LoansLoadedView> {
  final _scrollController = ScrollController();
  bool _isLoading = false;
  int _offset = 0;
  String? searchCriterio;
  String? searchCategoria;
  String? searchDocument;
  List<LoansEntity> loans = [];
  CustomerEntity? customer;

  bool? typeSearch;
  final _busquedaCtrl = TextEditingController();
  String? _categoriaSel;
  String _filtroEstado = 'Todos';
  final _panelKey = GlobalKey<PanelPrestamosState>();

  List<LoansEntity> _filtrados() {
    switch (_filtroEstado) {
      case 'Vigentes':
        return loans.where((e) => e.estado == 'VIGENTE').toList();
      case 'Vencidos':
        return loans.where((e) => e.estado == 'VENCIDO').toList();
      case 'Pagados':
        return loans
            .where((e) => e.estado == 'PAGADO' || e.estado == 'LIQUIDADO')
            .toList();
      default:
        return loans;
    }
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _busquedaCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (typeSearch == true) return;

    if (_scrollController.position.pixels ==
        _scrollController.position.maxScrollExtent) {
      if (!_isLoading) {
        setState(() {
          _isLoading = true;
          _offset += 10;
        });
        _loadData();
      }
    }
  }

  void _loadData() async {
    final loansRepository = context.read<LoansRepository>();
    final authPreferences = context.read<Preferences>().token;
    final getLoans = await loansRepository.getLoans(
      criterio: searchCriterio,
      userId: authPreferences?.id ?? 1,
      sucursal: authPreferences?.sucursal?.id ?? 1,
      offset: _offset,
      categoria: searchCategoria,
    );

    getLoans.fold(
      (error) => null,
      (success) {
        if (_offset == 0) {
          loans.clear();
        }

        loans.addAll(success);
      },
    );
    setState(() {
      _isLoading = false;
    });
  }

  void _handleSearchByGeneral(String? criterio, String? categoria) {
    setState(() {
      searchCriterio = criterio;
      searchCategoria = categoria;
      _offset = 0;
      _isLoading = true;

      loans.clear();
    });
    _loadData();
  }

  void _handleSearchByDni(String? dni) async {
    setState(() {
      _offset = 0;
      _isLoading = true;
      searchDocument = dni;
      loans.clear();
    });
    final customerRepository = context.read<CustomerRepository>();
    final authPreferences = context.read<Preferences>().token;
    final getLoans = await customerRepository.getCustomerByDni(
      userId: authPreferences?.id ?? 1,
      sucursal: authPreferences?.sucursal?.id ?? 1,
      dni: dni ?? '',
    );

    getLoans.fold(
      (error) => null,
      (success) {
        customer = success;
        loans.addAll(success.prestamos ?? []);
      },
    );

    _isLoading = false;

    setState(() {});
  }

  /// Un solo campo para todo: 8 o más números = DNI del cliente; cualquier otra
  /// cosa = búsqueda general (nombre, prenda, código de préstamo).
  void _buscarRapido() {
    final t = _busquedaCtrl.text.trim();
    FocusScope.of(context).unfocus();
    if (t.isEmpty && _categoriaSel == null) return;
    final esDni = RegExp(r'^\d{8,12}$').hasMatch(t);
    setState(() {
      typeSearch = esDni;
      customer = null;
      _filtroEstado = 'Todos';
    });
    if (esDni) {
      _handleSearchByDni(t);
    } else {
      _handleSearchByGeneral(t.isEmpty ? null : t, _categoriaSel);
    }
  }

  Future<void> _elegirCategoria() async {
    final cats = widget.state.listCategories ?? [];
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(
                title: Text('Filtrar por categoría',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              ListTile(
                leading: const Icon(Icons.clear_all),
                title: const Text('Todas las categorías'),
                onTap: () => Navigator.pop(ctx, ''),
              ),
              for (final c in ordenarCategorias(cats))
                ListTile(
                  leading: Icon(c.padreId != null
                      ? Icons.subdirectory_arrow_right
                      : Icons.folder_outlined),
                  title: Text(nombreCategoria(c, cats)),
                  onTap: () => Navigator.pop(ctx, c.descripcion),
                ),
            ],
          ),
        ),
      ),
    );
    if (r == null) return;
    setState(() => _categoriaSel = r.isEmpty ? null : r);
    if (_busquedaCtrl.text.trim().isNotEmpty || _categoriaSel != null) {
      _buscarRapido();
    }
  }

  Widget _barraBusqueda() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _busquedaCtrl,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _buscarRapido(),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Buscar: DNI, nombre, prenda o código',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_busquedaCtrl.text.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(_busquedaCtrl.clear),
                          ),
                        botonBuscarConFoto(context, alLeer: (v) {
                          setState(() => _busquedaCtrl.text = v);
                          _buscarRapido();
                        }),
                      ],
                    ),
                    filled: true,
                    fillColor: Colors.grey[100],
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: Colors.grey.shade300),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Filtrar por categoría',
                onPressed: _elegirCategoria,
                icon: Icon(_categoriaSel == null
                    ? Icons.filter_list
                    : Icons.filter_alt),
              ),
              const SizedBox(width: 4),
              IconButton.filled(
                tooltip: 'Buscar',
                onPressed: _buscarRapido,
                icon: const Icon(Icons.search),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '8 números = DNI · otra cosa = nombre, prenda o código',
                  style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                ),
                if (_categoriaSel != null)
                  InputChip(
                    label: Text(_categoriaSel!,
                        style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    onDeleted: () {
                      setState(() => _categoriaSel = null);
                      if (typeSearch != null) _buscarRapido();
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _handleTypeSearch(bool value) {
    setState(() {
      typeSearch = value;
      customer = null;

      loans = [];
      loans.clear();
    });
  }

  bool _esAjena(LoansEntity? p, Authenticated auth) {
    final mia = auth.user?.sucursal?.id;
    return p?.sucursalId != null && mia != null && p!.sucursalId != mia;
  }

  /// Préstamo de otra sucursal: solo se puede ver (no mezcla caja ni movimientos).
  Widget _bloqueAjena(LoansEntity? p, Authenticated auth) {
    final admin = auth.user?.isAdmin == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.orange.shade50,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            'Préstamo de otra sucursal: ${p?.sucursalNombre ?? ''}.\n'
            'Solo para ver. Los pagos y cambios se hacen en esa sucursal, para no mezclar las cajas.'
            '${admin ? '\nComo administrador: menú ☰ → "Trabajar en otra sucursal".' : ''}',
            style: const TextStyle(fontSize: 12, color: Colors.deepOrange),
          ),
        ),
        Row(
          children: [
            IconButton(
              tooltip: 'Ver detalle',
              onPressed: () async {
                await showDialog(
                  barrierDismissible: false,
                  context: context,
                  builder: (_) => BlocProvider.value(
                    value: widget.loansBloc,
                    child: ShowInfoClientLoans(nroPrestamo: p?.codigo),
                  ),
                );
              },
              icon: const Icon(Icons.remove_red_eye_outlined, color: Colors.blue),
            ),
            const Text('Ver detalle', style: TextStyle(fontSize: 12, color: Colors.blue)),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AbsorbPointer(
      absorbing: _isLoading,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Stack(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              height: MediaQuery.of(context).size.height * 0.9,
              padding: const EdgeInsets.only(
                bottom: 120,
              ),
              child: ListView(
                controller: _scrollController,
                children: [
                  const SizedBox(height: 20),
                  const Center(
                    child: Text(
                      'Lista de Préstamos',
                      style: TextStyle(
                        color: AppColors.primaryText,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _barraBusqueda(),
                  const SizedBox(height: 12),
                  if (typeSearch == null)
                    PanelPrestamos(
                      key: _panelKey,
                      onAbrirCliente: (dni) {
                        if (dni.isEmpty) return;
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => BlocProvider.value(
                              value: widget.loansBloc,
                              child: LoanClientView(document: dni),
                            ),
                          ),
                        ).then((_) => _panelKey.currentState?.cargar());
                      },
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                    ),
                    child: Column(
                      children: [
                        if (typeSearch != null)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () => setState(() {
                                typeSearch = null;
                                customer = null;
                                loans = [];
                                _filtroEstado = 'Todos';
                                _busquedaCtrl.clear();
                                _categoriaSel = null;
                              }),
                              icon: const Icon(Icons.dashboard_outlined),
                              label: const Text('Volver al panel'),
                            ),
                          ),
                        const SizedBox(height: 15),
                        if (customer != null && customer?.nombres != null)
                          Row(
                            children: [
                              const Text(
                                'Cliente:',
                                style: TextStyle(
                                  color: AppColors.black,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  customer?.customerFullName ?? '',
                                  maxLines: 1,
                                ),
                              ),
                            ],
                          ),
                        const SizedBox(height: 10),
                        const Divider(),
                      ],
                    ),
                  ),
                  if (loans.isEmpty && !_isLoading && typeSearch == false && (searchCriterio ?? '').trim().isNotEmpty)
                    DondeEstaCard(criterio: searchCriterio!.trim()),
                  if (loans.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          for (final f in const [
                            'Todos',
                            'Vigentes',
                            'Vencidos',
                            'Pagados'
                          ])
                            ChoiceChip(
                              label: Text(f),
                              selected: _filtroEstado == f,
                              onSelected: (_) =>
                                  setState(() => _filtroEstado = f),
                            ),
                        ],
                      ),
                    ),
                  //if (widget.state.customer?.prestamos != null)
                  if (loans.isNotEmpty)
                    ListView.separated(
                      physics: const NeverScrollableScrollPhysics(),
                      separatorBuilder: (context, index) => const SizedBox(
                        height: 10,
                      ),
                      shrinkWrap: true,
                      //itemCount: widget.state.customer!.prestamos!.length + 1,
                      itemCount: _filtrados().length + 1,
                      itemBuilder: (context, index) {
                        final visibles = _filtrados();
                        if (index < visibles.length) {
                          /* final prestamo =
                                widget.state.customer?.prestamos?[index] */

                          final prestamo = visibles[index];

                          final montoFinal = oCcy
                              .format(
                                  double.parse(prestamo?.ganancia ?? '0.00') +
                                      double.parse(prestamo?.monto ?? '0.00'))
                              .toString();

                          final auth =
                              context.read<AuthBloc>().state as Authenticated;
                          return GestureDetector(
                            onTap: () {
                              if (typeSearch == false) {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => BlocProvider.value(
                                      value: widget.loansBloc,
                                      child: LoanClientView(
                                        document: prestamo?.cliente?.dni ?? '',
                                      ),
                                    ),
                                  ),
                                );
                              }
                            },
                            child: Dismissible(
                              key: ValueKey(prestamo),
                              direction: DismissDirection.horizontal,
                              background: Container(
                                color: Colors.green,
                                alignment: Alignment.centerLeft,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20.0),
                                child: const Text(
                                  'Visualizar Visitas',
                                  style: TextStyle(color: Colors.white),
                                ),
                              ),
                              secondaryBackground: Container(
                                color: Colors.red,
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20.0),
                                child: const Text(
                                  'Agregar Visita',
                                  style: TextStyle(color: Colors.white),
                                ),
                              ),
                              confirmDismiss: (direction) async {
                                if (direction == DismissDirection.endToStart) {
                                  await mostrarVisita(context, prestamoCodigo: prestamo?.codigo ?? 0);
                                } else if (direction ==
                                    DismissDirection.startToEnd) {
                                  await showDialog(
                                    barrierDismissible: false,
                                    context: context,
                                    builder: (_) {
                                      return BlocProvider.value(
                                        value: widget.loansBloc,
                                        child: ListAnexosByLoan(
                                          prestamoId: prestamo?.codigo ?? 0,
                                          onPressed: () {},
                                        ),
                                      );
                                    },
                                  );
                                }

                                return false; //
                              },
                              child: Container(
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                decoration: BoxDecoration(
                                  color: prestamo?.estado == 'CANCELADO'
                                      ? Colors.red[50]
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () {
                                        if (typeSearch == false) {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => BlocProvider.value(
                                                value: widget.loansBloc,
                                                child: LoanClientView(
                                                  document:
                                                      prestamo?.cliente?.dni ?? '',
                                                ),
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                      child: ResumenPrestamo(
                                        prestamo: prestamo,
                                        monto: montoFinal,
                                        cliente: customer?.customerFullName,
                                        fecha: prestamo?.fecha != null
                                            ? widget.state.formattedDate(prestamo!.fecha!)
                                            : null,
                                      ),
                                    ),
                                    const Divider(height: 1),
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
                                      child: _esAjena(prestamo, auth)
                                          ? _bloqueAjena(prestamo, auth)
                                          : Wrap(
                                        alignment: WrapAlignment.start,
                                        spacing: 2,
                                        runSpacing: 2,
                                        children: [
                                      //Expediente digital (firma)
                                      SizedBox(
                                        height: 38,
                                        width: 38,
                                        child: IconButton(
                                          padding: EdgeInsets.zero,
                                          tooltip: 'Expediente digital',
                                          onPressed: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => ExpedientePage(
                                                  prestamoCodigo:
                                                      prestamo?.codigo ?? 0,
                                                ),
                                              ),
                                            );
                                          },
                                          icon: const FaIcon(
                                            FontAwesomeIcons.fileSignature,
                                            size: 18,
                                            color: Colors.deepPurple,
                                          ),
                                        ),
                                      ),
                                      //Visualizar
                                      SizedBox(
                                        height: 38,
                                        width: 38,
                                        child: IconButton(
                                          padding: EdgeInsets.zero,
                                          onPressed: () async {
                                            await showDialog(
                                              barrierDismissible: false,
                                              context: context,
                                              builder: (_) {
                                                return BlocProvider.value(
                                                  value: widget.loansBloc,
                                                  child: ShowInfoClientLoans(
                                                    nroPrestamo:
                                                        prestamo.codigo,
                                                  ),
                                                );
                                              },
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.remove_red_eye_outlined,
                                            color: Colors.blue,
                                          ),
                                        ),
                                      ),
                                      //if (auth.user.role?.id != 2)
                                      //if (auth.user?.isAdmin == true)
                                      //Editar
                                      SizedBox(
                                        height: 38,
                                        width: 38,
                                        child: IconButton(
                                          padding: EdgeInsets.zero,
                                          onPressed: () async {
                                            if (prestamo?.cerrado == false) {
                                              // TODAVIA NO ESTÁ CERRADO PUEDO EDITAR
                                              final result =
                                                  await showModalBottomSheet<
                                                      bool?>(
                                                isDismissible: false,
                                                context: context,
                                                builder: (_) {
                                                  return BlocProvider.value(
                                                    value: widget.loansBloc,
                                                    child: Padding(
                                                      padding:
                                                          MediaQuery.of(context)
                                                              .viewInsets,
                                                      child:
                                                          EditLoanBottomSheet(
                                                        idPrestamo:
                                                            prestamo?.codigo ??
                                                                0,
                                                        isNuevo: false,
                                                        isRenew: null,
                                                      ),
                                                    ),
                                                  );
                                                },
                                              );

                                              if (result != null) {
                                                await Future.delayed(
                                                        const Duration(
                                                            milliseconds: 300))
                                                    .then((value) {
                                                  if (typeSearch == true) {
                                                    _handleSearchByDni(
                                                      searchDocument,
                                                    );
                                                  } else {
                                                    _handleSearchByGeneral(
                                                      searchCriterio,
                                                      searchCategoria,
                                                    );
                                                  }
                                                });
                                              }
                                            } else {
                                              final optionBottomSheet =
                                                  await ShowBottomSheetRenewLoan
                                                      .show(
                                                context,
                                              );
                                              if (optionBottomSheet != null &&
                                                  mounted) {
                                                final result =
                                                    await showModalBottomSheet<
                                                        bool?>(
                                                  isDismissible: false,
                                                  isScrollControlled: false,
                                                  context: context,
                                                  builder: (_) {
                                                    return BlocProvider.value(
                                                      value: widget.loansBloc,
                                                      child: Padding(
                                                        padding: MediaQuery.of(
                                                                context)
                                                            .viewInsets,
                                                        child:
                                                            EditLoanBottomSheet(
                                                          idPrestamo: prestamo
                                                                  ?.codigo ??
                                                              0,
                                                          isNuevo: true,
                                                          isRenew:
                                                              optionBottomSheet,
                                                        ),
                                                      ),
                                                    );
                                                  },
                                                );

                                                if (result != null) {
                                                  await Future.delayed(
                                                          const Duration(
                                                              milliseconds:
                                                                  300))
                                                      .then((value) {
                                                    if (typeSearch == true) {
                                                      _handleSearchByDni(
                                                        searchDocument,
                                                      );
                                                    } else {
                                                      _handleSearchByGeneral(
                                                        searchCriterio,
                                                        searchCategoria,
                                                      );
                                                    }
                                                  });
                                                }
                                              }
                                            }
                                          },
                                          icon: Icon(
                                            prestamo?.cerrado == false
                                                ? Icons.edit
                                                : Icons.new_label,
                                            color: prestamo?.cerrado == false
                                                ? Colors.blue
                                                : Colors.purple,
                                          ),
                                        ),
                                      ),
                                      //if (auth.user.role?.id == 2 &&
                                      /*   if (auth.user.isAdmin == true &&
                                                      prestamo?.cerrado == true)
                                                    SizedBox(
                                                      height: 38,
                                                      width: 38,
                                                      child: IconButton(
                                                        padding: EdgeInsets.zero,
                                                        onPressed: () async {
                                                          final optionBottomSheet =
                                                              await ShowBottomSheetRenewLoan
                                                                  .show(
                                                            context,
                                                          );
                                        
                                                          if (optionBottomSheet !=
                                                                  null &&
                                                              mounted) {
                                                            final result =
                                                                await showModalBottomSheet<
                                                                    bool?>(
                                                              isDismissible: false,
                                                              isScrollControlled:
                                                                  false,
                                                              context: context,
                                                              builder: (_) {
                                                                return BlocProvider
                                                                    .value(
                                                                  value: loansBloc,
                                                                  child: Padding(
                                                                    padding: MediaQuery.of(
                                                                            context)
                                                                        .viewInsets,
                                                                    child:
                                                                        EditLoanBottomSheet(
                                                                      idPrestamo:
                                                                          prestamo?.codigo ??
                                                                              0,
                                                                      isNuevo: true,
                                                                      isRenew:
                                                                          optionBottomSheet,
                                                                    ),
                                                                  ),
                                                                );
                                                              },
                                                            );
                                        
                                                            if (result != null) {
                                                              //TODO :: Cargar todo
                                                              await Future.delayed(
                                                                      const Duration(
                                                                          milliseconds:
                                                                              300))
                                                                  .then((value) {
                                                                loansBloc.add(
                                                                  GetLoansByDni(
                                                                    value: state
                                                                        .searchText,
                                                                  ),
                                                                );
                                                              });
                                                            }
                                                          }
                                                        },
                                                        icon: const Icon(
                                                          Icons.new_label,
                                                          color: Colors.yellow,
                                                        ),
                                                      ),
                                                    ),
                                                 */
                                      if (prestamo?.cerrado == false)
                                        // Pagar prestamo
                                        SizedBox(
                                          height: 38,
                                          width: 38,
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            onPressed: () async {
                                              await showDialog<bool>(
                                                barrierDismissible: false,
                                                context: context,
                                                builder: (_) {
                                                  return BlocProvider.value(
                                                    value: widget.loansBloc,
                                                    child:
                                                        PaymentLoanDialogClient(
                                                      nroPrestamo:
                                                          prestamo?.codigo,
                                                    ),
                                                  );
                                                },
                                              );

                                              print('typeee 1: ${typeSearch}');
                                              print(
                                                  'typeee 2: ${searchDocument}');
                                              print(
                                                  'typeee 3: ${searchCriterio}');

                                              if (typeSearch == true) {
                                                _handleSearchByDni(
                                                  searchDocument,
                                                );
                                              } else {
                                                _handleSearchByGeneral(
                                                  searchCriterio,
                                                  searchCategoria,
                                                );
                                              }
                                            },
                                            icon: const Icon(
                                              Icons.payments_outlined,
                                              color: Colors.green,
                                            ),
                                          ),
                                        ),
                                      if (prestamo?.cerrado == false &&
                                          prestamo != null &&
                                          (prestamo.estado == 'VIGENTE' ||
                                              prestamo.estado == 'VENCIDO'))
                                        // Renovar cobrando solo intereses
                                        SizedBox(
                                          height: 38,
                                          width: 38,
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            tooltip: 'Renovar (solo intereses)',
                                            onPressed: () async {
                                              final result =
                                                  await showDialog<bool>(
                                                barrierDismissible: false,
                                                context: context,
                                                builder: (_) =>
                                                    RenewInterestDialog(
                                                        prestamo: prestamo),
                                              );
                                              if (result == true) {
                                                if (typeSearch == true) {
                                                  _handleSearchByDni(
                                                    searchDocument,
                                                  );
                                                } else {
                                                  _handleSearchByGeneral(
                                                    searchCriterio,
                                                    searchCategoria,
                                                  );
                                                }
                                              }
                                            },
                                            icon: const Icon(
                                              Icons.autorenew,
                                              color: Colors.blue,
                                            ),
                                          ),
                                        ),
                                      if (prestamo?.cerrado == false)
                                        // Agregar monto
                                        SizedBox(
                                          height: 38,
                                          width: 38,
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            onPressed: () async {
                                              await showDialog<bool>(
                                                barrierDismissible: false,
                                                context: context,
                                                builder: (_) {
                                                  return BlocProvider.value(
                                                    value: widget.loansBloc,
                                                    child:
                                                        AddAmountLoanDialogClient(
                                                      nroPrestamo:
                                                          prestamo?.codigo,
                                                    ),
                                                  );
                                                },
                                              );

                                              if (typeSearch == true) {
                                                _handleSearchByDni(
                                                  searchDocument,
                                                );
                                              } else {
                                                _handleSearchByGeneral(
                                                  searchCriterio,
                                                  searchCategoria,
                                                );
                                              }
                                            },
                                            icon: Icon(
                                              Icons.add_card,
                                              color: Colors.red[400],
                                            ),
                                          ),
                                        ),
                                      if (prestamo?.cerrado == true &&
                                          prestamo?.estado != 'CANCELADO')
                                        SizedBox(
                                          height: 38,
                                          width: 38,
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            onPressed: () async {
                                              if (prestamo?.boleta == null) {
                                                await showDialog<bool>(
                                                  barrierDismissible: false,
                                                  context: context,
                                                  builder: (_) {
                                                    return BlocProvider.value(
                                                      value: widget.loansBloc,
                                                      child:
                                                          ShowDialogBillingLoan(
                                                        nroPrestamo:
                                                            prestamo.codigo,
                                                        dniCustomer:
                                                            customer?.dni,
                                                      ),
                                                    );
                                                  },
                                                );

                                                if (typeSearch == true) {
                                                  _handleSearchByDni(
                                                    searchDocument,
                                                  );
                                                } else {
                                                  _handleSearchByGeneral(
                                                    searchCriterio,
                                                    searchCategoria,
                                                  );
                                                }
                                              } else {
                                                // Abrir excel - verde
                                                Navigator.push(context,
                                                    MaterialPageRoute(
                                                  builder: (context) {
                                                    return PdfPreviewFacturaPage(
                                                      url: prestamo
                                                              ?.boleta?.pdf ??
                                                          '',
                                                      id: prestamo?.codigo ?? 0,
                                                      tipo: 'prestamo',
                                                      notaCredito:
                                                          prestamo?.notaCredito,
                                                    );
                                                  },
                                                ));
                                              }
                                            },
                                            icon: Icon(
                                              Icons.description,
                                              color: prestamo?.boleta == null
                                                  ? Colors.blue
                                                  : prestamo?.notaCredito
                                                              ?.length ==
                                                          0
                                                      ? Colors.green
                                                      : Colors.red[400],
                                            ),
                                          ),
                                        ),

                                      if (prestamo != null &&
                                          !['LIQUIDADO', 'PAGADO'].contains(prestamo.estado))
                                        SizedBox(
                                          height: 38,
                                          width: 38,
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            tooltip: 'Cómo salió el dinero (efectivo / depósito)',
                                            onPressed: () => mostrarCambioMedioDesembolso(
                                              context,
                                              prestamoCodigo: prestamo.codigo ?? 0,
                                              monto: num.tryParse('${prestamo.monto ?? 0}') ?? 0,
                                            ),
                                            icon: const Icon(
                                              Icons.account_balance,
                                              color: Colors.blueGrey,
                                            ),
                                          ),
                                        ),

                                      if (prestamo?.estado != 'VENCIDO')
                                        SizedBox(
                                          height: 38,
                                          width: 38,
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            onPressed: () async {
                                              final user = context
                                                  .read<Preferences>()
                                                  .token;

                                              final result = await context
                                                  .read<SolicitudRepository>()
                                                  .getSolicitudByIdPrestamo(
                                                    idPrestamo:
                                                        prestamo?.codigo ?? 0,
                                                  );

                                              if (user?.role?.nombre ==
                                                      'Usuario' &&
                                                  result &&
                                                  mounted) {
                                                await showDialog(
                                                  context: context,
                                                  barrierDismissible: false,
                                                  builder: (_) {
                                                    return AlertDialog(
                                                      title: const Text(
                                                        'Solicitar Permiso',
                                                      ),
                                                      content: const Text(
                                                        'No tiene permisos para realizar esta acción. ¿Desea solicitar permiso al administrador?',
                                                        style: TextStyle(
                                                          fontWeight:
                                                              FontWeight.normal,
                                                        ),
                                                      ),
                                                      actions: [
                                                        TextButton(
                                                          onPressed: () {
                                                            widget.loansBloc
                                                                .add(
                                                              CreateSolicitud(
                                                                prestamoId: prestamo
                                                                        ?.codigo
                                                                        .toString() ??
                                                                    '',
                                                                estado:
                                                                    'PENDIENTE',
                                                                usuarioId:
                                                                    user?.id ??
                                                                        0,
                                                              ),
                                                            );
                                                          },
                                                          child: const Text(
                                                            'Si, Enviar',
                                                            style: TextStyle(
                                                              color:
                                                                  Colors.blue,
                                                            ),
                                                          ),
                                                        ),
                                                        TextButton(
                                                          onPressed: () =>
                                                              Navigator.pop(
                                                                  context),
                                                          child: const Text(
                                                            'No, Salir',
                                                            style: TextStyle(
                                                              color: Colors.red,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    );
                                                  },
                                                );
                                              } else if (mounted) {
                                                final result = await showDialog(
                                                  barrierDismissible: false,
                                                  context: context,
                                                  builder: (_) =>
                                                      BlocProvider.value(
                                                    value: widget.loansBloc,
                                                    child: DeleteLoanDialog(
                                                      idLoan:
                                                          prestamo?.codigo ?? 0,
                                                      idCaja:
                                                          prestamo?.caja?.id ??
                                                              0,
                                                    ),
                                                  ),
                                                );

                                                if (result != null) {
                                                  if (typeSearch == true) {
                                                    _handleSearchByDni(
                                                      searchDocument,
                                                    );
                                                  } else {
                                                    _handleSearchByGeneral(
                                                      searchCriterio,
                                                      searchCategoria,
                                                    );
                                                  }
                                                }
                                              }
                                            },
                                            icon: const Icon(
                                              Icons.delete_forever,
                                              color: Colors.red,
                                            ),
                                          ),
                                        ),

                                      if (prestamo?.estado == 'VENTA' && prestamo != null)
                                        SizedBox(
                                          height: 38,
                                          width: 38,
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            tooltip: 'Venta con autorización del cliente',
                                            onPressed: () => Navigator.push(
                                              context,
                                              MaterialPageRoute<void>(
                                                builder: (_) => VentaAutorizadaPage(
                                                    prestamo: prestamo,
                                                    yaEstabaEnVenta: true),
                                              ),
                                            ),
                                            icon: const Icon(
                                              Icons.verified_user,
                                              color: Colors.deepOrange,
                                            ),
                                          ),
                                        ),
                                      if (prestamo?.estado == 'VENTA' && prestamo != null)
                                        SizedBox(
                                          height: 38,
                                          width: 38,
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            tooltip: '¿A quién se vendió?',
                                            onPressed: () => Navigator.push(
                                              context,
                                              MaterialPageRoute<void>(
                                                builder: (_) => VentasDePrestamoPage(
                                                    prestamo: prestamo),
                                              ),
                                            ),
                                            icon: const Icon(
                                              Icons.person_search,
                                              color: Colors.teal,
                                            ),
                                          ),
                                        ),
                                      if (((prestamo?.estado == 'VENCIDO' ||
                                                  prestamo?.estado == 'VIGENTE') &&
                                              prestamo?.cerrado == false) ||
                                              prestamo?.estado == 'VENTA')
                                        SizedBox(
                                          height: 38,
                                          width: 38,
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            onPressed: () async {
                                              if (prestamo != null) {
                                                await abrirVenderBien(
                                                  context,
                                                  prestamo,
                                                  widget.loansBloc,
                                                );
                                              }

                                              if (typeSearch == true) {
                                                _handleSearchByDni(
                                                  searchDocument,
                                                );
                                              } else {
                                                _handleSearchByGeneral(
                                                  searchCriterio,
                                                  searchCategoria,
                                                );
                                              }
                                            },
                                            icon: const Icon(
                                              Icons.sell,
                                              color: Colors.orange,
                                            ),
                                          ),
                                        ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        } else {
                          /* return const Padding(
                              padding: EdgeInsets.all(8.0),
                              child: Center(
                                child: CircularProgressIndicator(),
                              ),
                            ); */
                          return const SizedBox();
                        }
                      },
                    ),

                  if (customer == null && typeSearch == true)
                    Container(
                      padding: const EdgeInsets.all(20),
                      child: const Text(
                        'No hay prestamos registrados',
                      ),
                    ),
                  const SizedBox(height: 15),
                ],
              ),
            ),
            Positioned.fill(
              top: null,
              child: Container(
                height: 100,
                padding: const EdgeInsets.symmetric(
                  horizontal: 26,
                ),
                decoration: BoxDecoration(
                  color: AppColors.white,
                  boxShadow: defaultBoxShadow,
                ),
                child: Center(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: PrimaryButton(
                        onPressed: () async {
                          // Si no hay borrador en este teléfono (ej. se reinstaló la app), se recupera el de la nube
                          try {
                            final prefs = context.read<Preferences>();
                            final uid = prefs.token?.id;
                            if (prefs.getLoansPreferences == null && uid != null) {
                              final nube = await context.read<LoansRepository>().obtenerBorrador(usuarioId: uid);
                              if (nube != null) {
                                nube['imagesClient'] = <String>[];
                                nube['imagesAval'] = <String>[];
                                final gar = nube['warrantyPreferences'];
                                if (gar is List) {
                                  for (final g in gar) {
                                    if (g is Map) g['photoWarranty'] = <String>[];
                                  }
                                }
                                await prefs.setLoansPreferences(LoansPreferencesEntity.fromJson(nube));
                              }
                            }
                          } catch (_) {}
                          if (!context.mounted) return;
                          final result = await Navigator.pushNamed(
                            context,
                            LoansStepView.route,
                          );

                          if (result != null) {
                            _handleSearchByDni(
                              result as String,
                            );
                          }
                        },
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            FaIcon(FontAwesomeIcons.circlePlus),
                            SizedBox(width: 10),
                            Text('Agregar Préstamo'),
                          ],
                        ),
                      ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: SizedBox(
                              height: 48,
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  final repo = context.read<CategoriesRepository>();
                                  final r = await repo.getCategories();
                                  if (!context.mounted) return;
                                  final cats = r.fold((_) => <CategoriesEntity>[], (l) => l);
                                  await Navigator.of(context).push<bool>(
                                    MaterialPageRoute<bool>(builder: (_) => RegistrarCompraPage(categories: cats)),
                                  );
                                },
                                icon: const Icon(Icons.shopping_cart_checkout),
                                label: const Text('Agregar compra'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_isLoading)
              Positioned.fill(
                child: Container(
                  color: AppColors.black.withOpacity(0.15),
                  child: const Center(
                    child: CircularProgressIndicator(),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
