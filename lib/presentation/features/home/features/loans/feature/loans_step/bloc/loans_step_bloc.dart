import 'package:casa_empenio_pe/presentation/app/utils/medio_desembolso.dart';
import 'dart:async';

import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:casa_empenio_pe/presentation/app/utils/utils.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

part 'loans_step_event.dart';
part 'loans_step_state.dart';

class LoansStepBloc extends Bloc<LoansStepEvent, LoansStepState> {
  LoansStepBloc({
    required CajaRepository cajaRepository,
    required LoansRepository loansRepository,
    required InterestsRepository interestsRepository,
    required CategoriesRepository categoriesRepository,
    required Preferences preferences,
    required CustomerRepository customerRepository,
  })  : _cajaRepository = cajaRepository,
        _loansRepository = loansRepository,
        _interestsRepository = interestsRepository,
        _preferences = preferences,
        _categoriesRepository = categoriesRepository,
        _customerRepository = customerRepository,
        super(const LoansStepState()) {
    // NEWWWW

    on<SaveFirstStepOne>(_onSaveFirstStepOne);
    on<SaveSecondStepOne>(_onSaveSecondStepOne);
    on<SaveThirdStepOne>(_onSaveThirdStepOne);

    //
    on<GetLastCodeLoans>(_onGetLastCodeLoans);

    on<ChangeIndexLoans>(_onChangeIndexLoans);
    //
    on<ChangeHasClientAval>(_onChangeHasClientAval);

    on<ChangeDocumentClient>(_onChangeDocumentClient);
    on<ChangeFullNamesClient>(_onChangeFullNamesClient);
    on<ChangeDniPhotosClient>((e, emit) => emit(state.copyWith(dniFrente: e.frente, dniReverso: e.reverso)));
    on<ChangeFullLastNamesClient>(_onChangeFullLastNamesClient);
    on<ChangePhoneClient>(_onChangePhoneClient);
    on<ChangeEmailClient>(_onChangeEmailClient);
    on<ChangeHomeClient>(_onChangeHomeClient);
    on<ChangePhotosClient>(_onChangePhotosClient);

    on<ChangeDocumentAval>(_onChangeDocumentAval);
    on<ChangeFullNamesAval>(_onChangeFullNamesAval);
    on<ChangeFullLastNamesAval>(_onChangeFullLastNamesAval);
    on<ChangePhoneAval>(_onChangePhoneAval);
    on<ChangeEmailAval>(_onChangeEmailAval);
    on<ChangeHomeAval>(_onChangeHomeAval);
    on<ChangePhotosAval>(_onChangePhotosAval);
    //
    on<ChangeCodeLoans>(_onChangeCodeLoans);
    on<ChangeStartDate>(_onChangeStartDate);
    on<ChangeAmount>(_onChangeAmount);
    on<ChangeDeadLines>(_onChangeDeadLines);
    on<ChangeInterestRate>(_onChangeInterestRate);
    on<ChangePaymentRate>(_onChangePaymentRate);
    on<ChangeObservations>(_onChangeObservations);
    //
    on<ChangeDescription>(_onChangeDescription);
    on<ChangeCategoryWarranty>(_onChangeCategoryWarranty);
    on<ChangePlacaWarranty>(_onChangePlacaWarranty);
    on<ChangeMotorWarranty>((e, emit) => emit(state.copyWith(motor: e.value, idWarranty: state.idWarranty)));
    on<ChangeCarroceriaWarranty>((e, emit) => emit(state.copyWith(carroceria: e.value, idWarranty: state.idWarranty)));
    on<ChangeBrand>(_onChangeBrand);
    on<ChangeModel>(_onChangeModel);
    on<ChangeColor>(_onChangeColor);
    on<ChangeStatus>(_onChangeStatus);
    on<ChangeSerie>(_onChangeSerie);
    on<ChangeWarrantyObservations>(_onChangeWarrantyObservations);
    on<ChangePrice>(_onChangePrice);
    on<AddListWarranty>(_onAddListWarranty);
    on<EditListWarranty>(_onEditListWarranty);
    on<DeleteListWarranty>(_onDeleteListWarranty);
    on<ChangeStatusAddListWarranty>(_onChangeStatusAddListWarranty);
    on<ChangeStatusEditListWarranty>(_onChangeStatusEditListWarranty);
    on<UploadImagesWarranty>(_onUploadImagesWarranty);
    on<SaveAllLoan>(_onSaveAllLoan);

    on<SaveTempDataLoans>(_onSaveTempDataLoans);
  }

  final CajaRepository _cajaRepository;
  final LoansRepository _loansRepository;
  final InterestsRepository _interestsRepository;
  final CategoriesRepository _categoriesRepository;
  final Preferences _preferences;
  final CustomerRepository _customerRepository;

  void _onSaveTempDataLoans(
    SaveTempDataLoans event,
    Emitter<LoansStepState> emit,
  ) {
    final localState =
        _preferences.getLoansPreferences ?? LoansPreferencesEntity.init();
    final newState = localState.copyWith(
      documentClient: state.documentClient,
      fullNamesClient: state.fullNamesClient,
      phoneClient: state.phoneClient,
      fullLastNamesClient: state.fullLastNamesClient,
      emailClient: state.emailClient,
      domicilioClient: state.homeClient,
      imagesClient: state.photosClient,
      isAval: state.isAval,
      documentAval: state.documentAval,
      fullNamesAval: state.fullNamesAval,
      phoneAval: state.phoneAval,
      fullLastNamesAval: state.fullLastNamesAval,
      emailAval: state.emailAval,
      domicilioAval: state.homeAval,
      imagesAval: state.photosAval,
      codeLoans: state.codeLoans,
      startDateTime: state.startDate,
      amount: state.amount,
      deadline: state.deadlines,
      interest: state.interestRate,
      endDateTime: state.paymentDate,
      observations: state.observations,
      totalProfit: state.totalProfit,
      totalToPay: state.totalToPay,
    );
    _preferences.setLoansPreferences(newState);
    _respaldar();
  }

  void _onChangeIndexLoans(
    ChangeIndexLoans event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(index: event.index));
  }

  Future<void> _onChangeDocumentClient(
    ChangeDocumentClient event,
    Emitter<LoansStepState> emit,
  ) async {
    // Actualizar el valor del documento primero
    emit(state.copyWith(documentClient: event.value, homeClient: event.domicilio.isNotEmpty ? event.domicilio : null));
    
    // Si el campo está vacío, limpiar todos los campos
    if (event.value.isEmpty) {
      emit(
        state.copyWith(
          fullNamesClient: '',
          fullLastNamesClient: '',
          homeClient: '',
        ),
      );
      return;
    }
    
    // Solo buscar datos cuando el DNI tenga 8 dígitos
    if (event.value.length == 8) {
      // Indicar que estamos cargando datos
      emit(state.copyWith(
        loansStepStatus: LoansStepStatus.loading,
      ));
      
      try {
        final getCustomerByDni = await _customerRepository.getCustomerSunatByDni(
          dni: event.value,
        );

        getCustomerByDni.fold(
          (error) {
            // En caso de error, emitir un estado de error
            print('Error al buscar cliente por DNI: $error');
            emit(state.copyWith(
              loansStepStatus: LoansStepStatus.error,
              message: 'No se encontraron datos para este DNI',
            ));
          },
          (customer) {
            // Verificar si tenemos datos válidos
            if (customer.nombre != null || customer.apellidoPaterno != null) {
              final customerName = customer.nombre ?? '';
              final customerLastName =
                  '${customer.apellidoPaterno ?? ''} ${customer.apellidoMaterno ?? ''}';
              final oficial = customer.domicilio?.direccion ?? '';
              final customerDomicilio = oficial.trim().isNotEmpty ? oficial : event.domicilio;

              print('Datos encontrados: $customerName, $customerLastName, $customerDomicilio');
              
              // Actualizar los campos con los datos del cliente
              emit(
                state.copyWith(
                  loansStepStatus: LoansStepStatus.loaded,
                  fullNamesClient: customerName,
                  fullLastNamesClient: customerLastName,
                  homeClient: customerDomicilio,
                ),
              );
            } else {
              // No hay datos válidos
              print('No se encontraron datos válidos para este DNI');
              emit(state.copyWith(
                loansStepStatus: LoansStepStatus.error,
                message: 'No se encontraron datos para este DNI',
              ));
            }
          },
        );
      } catch (e) {
        print('Excepción al buscar cliente: $e');
        emit(state.copyWith(
          loansStepStatus: LoansStepStatus.error,
          message: 'Error al buscar datos del cliente',
        ));
      }
    }
  }

  void _onChangeFullNamesClient(
    ChangeFullNamesClient event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(fullNamesClient: event.value));
  }

  void _onChangeFullLastNamesClient(
    ChangeFullLastNamesClient event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(fullLastNamesClient: event.value));
  }

  void _onChangePhoneClient(
    ChangePhoneClient event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(phoneClient: event.value));
  }

  void _onChangeEmailClient(
    ChangeEmailClient event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(emailClient: event.value));
  }

  void _onChangeHomeClient(
    ChangeHomeClient event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(homeClient: event.value));
  }

  void _onChangePhotosClient(
      ChangePhotosClient event, Emitter<LoansStepState> emit) {
    emit(
      state.copyWith(
        photosClient: event.photosClient,
      ),
    );
  }

  // one step - aval

  void _onChangePhotosAval(
      ChangePhotosAval event, Emitter<LoansStepState> emit) {
    emit(
      state.copyWith(
        photosAval: event.photosAval,
      ),
    );
  }

  void _onChangeDocumentAval(
    ChangeDocumentAval event,
    Emitter<LoansStepState> emit,
  ) async {
    if (event.value.isEmpty) {
      emit(
        state.copyWith(
          documentAval: '',
          fullNamesAval: '',
          fullLastNamesAval: '',
          homeAval: '',
        ),
      );
      return;
    }
    if (event.value.length == 8) {
      final getCustomerByDni = await _customerRepository.getCustomerSunatByDni(
        dni: event.value,
      );

      getCustomerByDni.fold(
        (error) {
          emit(
            state.copyWith(
              documentAval: event.value,
            ),
          );
        },
        (customer) {
          final customerDni = customer.dni ?? '';
          final customerName = customer.nombre ?? '';
          final customerLastName =
              '${customer.apellidoPaterno} ${customer.apellidoMaterno}';
          final customerDomicilio = customer.domicilio?.direccion ?? '';

          emit(
            state.copyWith(
              documentAval: customerDni,
              fullNamesAval: customerName,
              fullLastNamesAval: customerLastName,
              homeAval: customerDomicilio,
            ),
          );
        },
      );
    }
  }

  void _onChangeFullNamesAval(
    ChangeFullNamesAval event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(fullNamesAval: event.value));
  }

  void _onChangeFullLastNamesAval(
    ChangeFullLastNamesAval event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(fullLastNamesAval: event.value));
  }

  void _onChangePhoneAval(
    ChangePhoneAval event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(phoneAval: event.value));
  }

  void _onChangeEmailAval(
    ChangeEmailAval event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(emailAval: event.value));
  }

  void _onChangeHomeAval(
    ChangeHomeAval event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(homeAval: event.value));
  }

//
  void _onChangeCodeLoans(
    ChangeCodeLoans event,
    Emitter<LoansStepState> emit,
  ) {
    //emit(state.copyWith(codeLoans: event.value));
  }

  void _onChangeStartDate(
    ChangeStartDate event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(startDate: event.value));
  }

  void _onChangeAmount(
    ChangeAmount event,
    Emitter<LoansStepState> emit,
  ) {
    final interest =
        state.interestRate ?? _preferences.getLoansPreferences?.interest;
    if (interest != null && event.value.isNotEmpty) {
      final monto = double.tryParse(event.value);
      final porcentaje = double.tryParse(interest.intereses);
      final interes = (monto! * porcentaje!) / 100;
      final total = monto + interes;
      final oCcy = NumberFormat("#,##0.00", "en_US");

      emit(
        state.copyWith(
          amount: event.value,
          totalToPay: oCcy.format(total),
          totalProfit: oCcy.format(interes),
        ),
      );
    } else {
      emit(
        state.copyWith(
          amount: event.value,
        ),
      );
    }
  }

  void _onChangeDeadLines(
    ChangeDeadLines event,
    Emitter<LoansStepState> emit,
  ) {
    final now = DateTime.now();
    final datePay = now.add(
      Duration(
        days: int.parse(event.value == '' ? '0' : event.value) - 1,
      ),
    );

    final datePayFormatt = DateFormat('dd/MM/yyyy').format(
      datePay,
    );

    emit(
      state.copyWith(
        paymentDateWithoutFormatt: datePay,
        paymentDate: datePayFormatt,
        deadlines: event.value,
      ),
    );
  }

  void _onChangeInterestRate(
    ChangeInterestRate event,
    Emitter<LoansStepState> emit,
  ) {
    final monto = double.tryParse(state.amount ?? '0.00');
    final porcentaje = double.tryParse(event.value?.intereses ?? '0.00');
    if (monto != null && porcentaje != null) {
      final interes = (monto * porcentaje) / 100;
      final total = monto + interes;

      final oCcy = NumberFormat("#,##0.00", "en_US");
      emit(
        state.copyWith(
          interestRate: event.value,
          totalToPay: oCcy.format(total),
          totalProfit: oCcy.format(interes),
        ),
      );
    }
  }

  void _onChangePaymentRate(
    ChangePaymentRate event,
    Emitter<LoansStepState> emit,
  ) {
    //emit(state.copyWith(paymentDate: event.value));
  }

  void _onChangeObservations(
    ChangeObservations event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(observations: event.value));
  }

  void _onChangeDescription(
    ChangeDescription event,
    Emitter<LoansStepState> emit,
  ) {
    emit(
      state.copyWith(
        description: event.value,
        idWarranty: state.idWarranty,
      ),
    );
  }

  void _onChangeCategoryWarranty(
      ChangeCategoryWarranty event, Emitter<LoansStepState> emit) {
    emit(
      state.copyWith(
        categories: event.value,
        idWarranty: state.idWarranty,
      ),
    );
  }

  void _onChangePlacaWarranty(
      ChangePlacaWarranty event, Emitter<LoansStepState> emit) {
    emit(
      state.copyWith(
        placa: event.value,
        idWarranty: state.idWarranty,
      ),
    );
  }

  void _onChangeBrand(
    ChangeBrand event,
    Emitter<LoansStepState> emit,
  ) {
    emit(
      state.copyWith(
        brand: event.value,
        idWarranty: state.idWarranty,
      ),
    );
  }

  void _onChangeModel(
    ChangeModel event,
    Emitter<LoansStepState> emit,
  ) {
    emit(
      state.copyWith(
        idWarranty: state.idWarranty,
        model: event.value,
      ),
    );
  }

  void _onChangeColor(
    ChangeColor event,
    Emitter<LoansStepState> emit,
  ) {
    emit(
      state.copyWith(
        color: event.value,
        idWarranty: state.idWarranty,
      ),
    );
  }

  void _onChangeStatus(
    ChangeStatus event,
    Emitter<LoansStepState> emit,
  ) {
    emit(
      state.copyWith(
        idWarranty: state.idWarranty,
        status: event.value,
      ),
    );
  }

  void _onChangeSerie(
    ChangeSerie event,
    Emitter<LoansStepState> emit,
  ) {
    emit(
      state.copyWith(
        serie: event.value,
        idWarranty: state.idWarranty,
      ),
    );
  }

  void _onChangeWarrantyObservations(
    ChangeWarrantyObservations event,
    Emitter<LoansStepState> emit,
  ) {
    emit(
      state.copyWith(
        warrantyObservations: event.value,
        idWarranty: state.idWarranty,
      ),
    );
  }

  void _onChangePrice(
    ChangePrice event,
    Emitter<LoansStepState> emit,
  ) {
    emit(
      state.copyWith(
        price: event.value,
        idWarranty: state.idWarranty,
      ),
    );
  }

  void _onAddListWarranty(
    AddListWarranty event,
    Emitter<LoansStepState> emit,
  ) async {
    List<WarrantyState>? newList;
    final value = WarrantyState(
      id: generateIDFromDateTime(),
      category: state.categories,
      placa: state.placa,
      motor: state.motor,
      carroceria: state.carroceria,
      description: state.description,
      brand: state.brand,
      model: state.model,
      color: state.color,
      status: state.status,
      serie: state.serie,
      warrantyObservations: state.warrantyObservations,
      price: state.price,
      photoWarranty: state.photoWarranty,
    );
    if (state.listWarranty != null) {
      newList = [...state.listWarranty!, value];
    } else {
      newList = [value];
    }

    final localState =
        _preferences.getLoansPreferences ?? LoansPreferencesEntity.init();
    final newStateLocal = localState.copyWith(
      warrantyPreferences: newList,
    );
    await _preferences.setLoansPreferences(newStateLocal);
    _respaldar();

    emit(
      state.copyWith(
        listWarranty: newList,
        addListWarranty: false,
        idWarranty: null,
      ),
    );
  }

  Future<void> _onEditListWarranty(
    EditListWarranty event,
    Emitter<LoansStepState> emit,
  ) async {
    final updateWarranty = WarrantyState(
      id: state.idWarranty,
      category: state.categories,
      placa: state.placa,
      motor: state.motor,
      carroceria: state.carroceria,
      description: state.description,
      brand: state.brand,
      model: state.model,
      color: state.color,
      status: state.status,
      serie: state.serie,
      warrantyObservations: state.warrantyObservations,
      price: state.price,
      photoWarranty: state.photoWarranty,
    );

    final listWarrantyLocal =
        _preferences.getLoansPreferences?.warrantyPreferences;

    final localState =
        _preferences.getLoansPreferences ?? LoansPreferencesEntity.init();

    List<WarrantyState> updatedList;
    int index;
    if (listWarrantyLocal != null) {
      updatedList = List<WarrantyState>.from(listWarrantyLocal);
      index = updatedList.indexWhere((e) => e.id == updateWarranty.id);
    } else {
      updatedList = List<WarrantyState>.from(state.listWarranty!);
      index = updatedList.indexWhere((e) => e.id == updateWarranty.id);
    }

    if (index != -1) {
      updatedList[index] = updateWarranty;
      final response = await _preferences.setLoansPreferences(
        localState.copyWith(warrantyPreferences: updatedList),
      );

      _respaldar();
      if (response) {
        emit(
          state.copyWith(
            listWarranty: updatedList,
            idWarranty: null,
            addListWarranty: false,
          ),
        );
      }
    }
  }

  /// Copia el borrador a la nube (servidor) para no perderlo aunque se desinstale la app
  void _respaldar() {
    final uid = _preferences.token?.id;
    final local = _preferences.getLoansPreferences;
    if (uid == null || local == null) return;
    _loansRepository.guardarBorrador(usuarioId: uid, datos: local.toJson());
  }

  /// Borra el borrador de la nube (se llama al guardar bien o al eliminar el borrador)
  void borrarBorradorRemoto() {
    final uid = _preferences.token?.id;
    if (uid == null) return;
    _loansRepository.borrarBorrador(usuarioId: uid);
  }

  void _onDeleteListWarranty(
    DeleteListWarranty event,
    Emitter<LoansStepState> emit,
  ) async {
    final deleteWarranty = event.value;

    final listWarrantyLocal =
        _preferences.getLoansPreferences?.warrantyPreferences;

    List<WarrantyState>? newList;

    if (listWarrantyLocal != null) {
      newList =
          listWarrantyLocal.where((e) => e.id != deleteWarranty.id).toList();
    } else {
      newList =
          state.listWarranty?.where((e) => e.id != deleteWarranty.id).toList();
    }

    final response = await _preferences.setLoansPreferences(
      event.localState.copyWith(warrantyPreferences: newList),
    );

    _respaldar();
    if (response) {
      emit(
        state.copyWith(
          listWarranty: newList,
          addListWarranty: newList != null && newList.isEmpty,
          model: '',
          serie: '',
          brand: '',
          price: '',
          warrantyObservations: '',
          color: '',
          status: null,
          idWarranty: null,
          photoWarranty: null,
        ),
      );
    }
  }

  void _onChangeStatusAddListWarranty(
    ChangeStatusAddListWarranty event,
    Emitter<LoansStepState> emit,
  ) {
    emit(
      const LoansStepState().copyWith(
        loansStepStatus: state.loansStepStatus,
        message: state.message,
        index: state.index,
        isAval: state.isAval,
        documentClient: state.documentClient,
        fullNamesClient: state.fullNamesClient,
        fullLastNamesClient: state.fullLastNamesClient,
        emailClient: state.emailClient,
        homeClient: state.homeClient,
        phoneClient: state.phoneClient,
        photosClient: state.photosClient,
        documentAval: state.documentAval,
        fullNamesAval: state.fullNamesAval,
        fullLastNamesAval: state.fullLastNamesAval,
        emailAval: state.emailAval,
        homeAval: state.homeAval,
        phoneAval: state.phoneAval,
        photosAval: state.photosAval,
        amount: state.amount,
        codeLoans: state.codeLoans,
        deadlines: state.deadlines,
        listInterests: state.listInterests,
        interestRate: state.interestRate,
        observations: state.observations,
        paymentDate: state.paymentDate,
        paymentDateWithoutFormatt: state.paymentDateWithoutFormatt,
        startDate: state.startDate,
        listWarranty: state.listWarranty,
        addListWarranty: event.value,
        idWarranty: state.idWarranty,
        totalToPay: state.totalToPay,
        totalProfit: state.totalProfit,
        listCategories: state.listCategories,
      ),
    );
  }

  void _onChangeStatusEditListWarranty(
    ChangeStatusEditListWarranty event,
    Emitter<LoansStepState> emit,
  ) {
    final listWarrantyLocal =
        _preferences.getLoansPreferences?.warrantyPreferences;
    WarrantyState filterData;
    if (listWarrantyLocal != null) {
      filterData = listWarrantyLocal.firstWhere(
        (e) => e.id == event.id,
      );
    } else {
      filterData = state.listWarranty!.firstWhere(
        (e) => e.id == event.id,
      );
    }

    emit(
      state.copyWith(
        addListWarranty: event.value,
        description: filterData.description,
        placa: filterData.placa,
        motor: filterData.motor,
        carroceria: filterData.carroceria,
        categories: filterData.category,
        idWarranty: event.id,
        brand: filterData.brand,
        model: filterData.model,
        color: filterData.color,
        status: filterData.status,
        serie: filterData.serie,
        warrantyObservations: filterData.warrantyObservations,
        price: filterData.price,
        photoWarranty: filterData.photoWarranty,
      ),
    );
  }

  void _onChangeHasClientAval(
    ChangeHasClientAval event,
    Emitter<LoansStepState> emit,
  ) {
    if (event.value == false) {
      emit(
        state.copyWith(
          isAval: event.value,
          homeAval: '',
          emailAval: '',
          phoneAval: '',
          documentAval: '',
          fullNamesAval: '',
          fullLastNamesAval: '',
        ),
      );
    } else {
      emit(state.copyWith(isAval: event.value));
    }
  }

  Future<void> _onGetLastCodeLoans(
    GetLastCodeLoans event,
    Emitter<LoansStepState> emit,
  ) async {
    emit(state.copyWith(loansStepStatus: LoansStepStatus.loading));
    final result = await Future.wait([
      _loansRepository.getLastCode(),
      _interestsRepository.getInterest(),
      _categoriesRepository.getCategories(),
      _cajaRepository.getCajaOfTheDay(
        sucursalId: _preferences.token?.sucursal?.id ?? 1,
      ),
    ]);

    final formattedDate = _onGetToday();
    final resultLastCode = result[0] as Either<String, int>;
    final resultListInterest =
        result[1] as Either<String, List<InterestsEntity>>;

    final resultListCategories =
        result[2] as Either<String, List<CategoriesEntity>>;

    final resultCajaOfTheDay = result[3] as Either<String, CajaEntity?>;

    resultLastCode.fold(
      (error) => emit(
        state.copyWith(
          loansStepStatus: LoansStepStatus.error,
          message: error,
        ),
      ),
      (lastCode) => emit(
        state.copyWith(
          loansStepStatus: LoansStepStatus.loaded,
          codeLoans: (lastCode + 1).toString().padLeft(6, '0'),
          startDate: formattedDate,
        ),
      ),
    );

    resultListInterest.fold(
      (error) => emit(
        state.copyWith(
          loansStepStatus: LoansStepStatus.error,
          message: error,
        ),
      ),
      (listInteres) => emit(
        state.copyWith(
          loansStepStatus: LoansStepStatus.loaded,
          listInterests: listInteres,
          startDate: formattedDate,
        ),
      ),
    );

    resultListCategories.fold(
      (error) => emit(
        state.copyWith(
          loansStepStatus: LoansStepStatus.error,
          message: error,
        ),
      ),
      (listCategories) => emit(
        state.copyWith(
          loansStepStatus: LoansStepStatus.loaded,
          listCategories: listCategories,
          startDate: formattedDate,
        ),
      ),
    );

    resultCajaOfTheDay.fold(
      (error) => emit(
        state.copyWith(
          loansStepStatus: LoansStepStatus.error,
          message: error,
        ),
      ),
      (caja) {
        emit(
          state.copyWith(
            loansStepStatus: LoansStepStatus.loaded,
            cajaId: caja?.id,
            startDate: formattedDate,
          ),
        );
      },
    );
  }

  String _onGetToday() {
    final now = DateTime.now();
    final formattedDate = DateFormat('dd/MM/yyyy').format(now);
    return formattedDate;
  }

  Future<void> _onUploadImagesWarranty(
    UploadImagesWarranty event,
    Emitter<LoansStepState> emit,
  ) async {
    emit(
      state.copyWith(
        photoWarranty: event.value,
        idWarranty: state.idWarranty,
      ),
    );
  }

  Future<void> _onSaveAllLoan(
    SaveAllLoan event,
    Emitter<LoansStepState> emit,
  ) async {
    try {
      emit(state.copyWith(loansStepStatusSaved: LoansStepStatus.loading));

      List<Map<String, Object?>> garantiasData;

      final loansLocalState = _preferences.getLoansPreferences;

      if (loansLocalState?.warrantyPreferences != null) {
        garantiasData = loansLocalState!.warrantyPreferences!.map((e) {
          List<String?> imagenes = [];

          for (int i = 0; i < 3; i++) {
            if (e.photoWarranty != null &&
                e.photoWarranty!.isNotEmpty &&
                i < e.photoWarranty!.length) {
              imagenes.add(e.photoWarranty![i].path);
            } else {
              imagenes.add(null);
            }
          }

          return {
            'descripcion': e.description,
            'marca': e.brand,
            'modelo': e.model,
            'placa': e.placa,
            'motor': e.motor,
            'carroceria': e.carroceria,
            'categoria': e.category?.descripcion ?? '',
            'color': e.color,
            'serie': e.serie,
            'valorizacion': (double.tryParse((e.price ?? '').replaceAll(',', '.')) ?? 0),
            'observaciones': e.warrantyObservations,
            'estado': e.status,
            'imagen': imagenes[0],
            'imagen2': imagenes[1],
            'imagen3': imagenes[2],
          };
        }).toList();
      } else {
        garantiasData = (state.listWarranty ?? []).map((e) {
          List<String?> imagenes = [];

          for (int i = 0; i < 3; i++) {
            if (e.photoWarranty != null &&
                e.photoWarranty!.isNotEmpty &&
                i < e.photoWarranty!.length) {
              imagenes.add(e.photoWarranty![i].path);
            } else {
              imagenes.add(null);
            }
          }

          return {
            'descripcion': e.description,
            'marca': e.brand,
            'modelo': e.model,
            'placa': e.placa,
            'motor': e.motor,
            'carroceria': e.carroceria,
            'categoria': e.category?.descripcion ?? '',
            'color': e.color,
            'serie': e.serie,
            'valorizacion': (double.tryParse((e.price ?? '').replaceAll(',', '.')) ?? 0),
            'observaciones': e.warrantyObservations,
            'estado': e.status,
            'imagen': imagenes[0],
            'imagen2': imagenes[1],
            'imagen3': imagenes[2],
          };
        }).toList();
      }

      // Validaciones con mensaje claro (antes un dato faltante daba un error genérico)
      String? faltante;
      final plazoTxt = (loansLocalState?.deadline?.isNotEmpty ?? false) ? loansLocalState!.deadline : state.deadlines;
      final interesTxt = loansLocalState?.interest?.intereses ?? state.interestRate?.intereses;
      final montoTxt = (loansLocalState?.amount?.isNotEmpty ?? false) ? loansLocalState!.amount : state.amount;
      if (montoTxt == null || double.tryParse(montoTxt.replaceAll(',', '.')) == null) {
        faltante = 'Falta el monto del préstamo';
      } else if (plazoTxt == null || int.tryParse(plazoTxt) == null) {
        faltante = 'Falta el plazo en días';
      } else if (interesTxt == null || double.tryParse(interesTxt.replaceAll(',', '.')) == null) {
        faltante = 'Falta elegir el interés';
      } else if (garantiasData.isEmpty) {
        faltante = 'Falta agregar al menos una prenda en garantía';
      } else if ((loansLocalState?.documentClient ?? state.documentClient) == null ||
          (loansLocalState?.documentClient ?? state.documentClient)!.trim().isEmpty) {
        faltante = 'Falta el DNI del cliente';
      } else if (MedioDesembolso.errorPartes(double.tryParse(montoTxt.replaceAll(',', '.')) ?? 0) != null) {
        faltante = MedioDesembolso.errorPartes(double.tryParse(montoTxt.replaceAll(',', '.')) ?? 0);
      } else if (MedioDesembolso.faltaCaptura) {
        faltante = MedioDesembolso.partes != null
            ? 'Falta adjuntar la captura de cada parte que no es en efectivo (evidencia de cómo se entregó el préstamo)'
            : 'Falta adjuntar la captura del ${MedioDesembolso.medio == 'DEPOSITO' ? 'depósito' : MedioDesembolso.medio == 'YAPE' ? 'Yape' : 'pago'} (evidencia de cómo se entregó el préstamo)';
      }
      if (faltante != null) {
        emit(state.copyWith(loansStepStatusSaved: LoansStepStatus.error, message: faltante));
        return;
      }

      final now = DateTime.now();
      DateTime? loansLocalDatePay;

      if (loansLocalState?.deadline != null && loansLocalState!.deadline!.isNotEmpty) {
        loansLocalDatePay = now.add(
          Duration(days: (int.tryParse(loansLocalState.deadline!) ?? 0) - 1),
        );
      }

      final getCaja = await _cajaRepository.getCajaOfTheDay(
        sucursalId: _preferences.token?.sucursal?.id ?? 1,
      );
      int? cajaId;
      getCaja.fold(
        (error) => cajaId = null,
        (caja) => cajaId = caja?.id,
      );

      // Fotos: se usa lo que el usuario tiene en pantalla; si no hay, el borrador
      // guardado. (Antes se exigía que existieran las dos cosas y la foto del
      // cliente se perdía sin avisar.)
      final fotosCliente = _elegirFotos(
        state.photosClient,
        loansLocalState?.imagesClient,
      );
      final fotosAval = _elegirFotos(
        state.photosAval,
        loansLocalState?.imagesAval,
      );

      _respaldar();
      if (!MedioDesembolso.completo) {
        MedioDesembolso.medio = 'EFECTIVO';
        MedioDesembolso.banco = null;
        MedioDesembolso.completo = true;
      }
      final result = await _loansRepository.saveLoan(
        cajaId: cajaId ?? state.cajaId,
        renew: false,
        plazoDias: int.parse(plazoTxt!),
        interes: double.parse(interesTxt!.replaceAll(',', '.')),
        fechaPago: loansLocalDatePay ?? state.paymentDateWithoutFormatt ?? now.add(Duration(days: int.parse(plazoTxt!) - 1)),
        monto: double.parse(montoTxt!.replaceAll(',', '.')),
        observaciones:
            loansLocalState?.observations ?? state.observations ?? '',
        cliente: CustomerEntity(
          dni: loansLocalState?.documentClient ?? state.documentClient,
          nombres: loansLocalState?.fullNamesClient ?? state.fullNamesClient,
          apellidos:
              loansLocalState?.fullLastNamesClient ?? state.fullLastNamesClient,
          domicilio: loansLocalState?.domicilioClient ?? state.homeClient,
          email: loansLocalState?.emailClient ?? state.emailClient,
          celular: loansLocalState?.phoneClient ?? state.phoneClient,
          prestamos: null,
          prestamosAval: null,
          pagos: null,
          ventas: null,
          updatedAt: '',
          createdAt: '',
          imagenUno: _rutaFoto(fotosCliente, 0),
          imagenDos: _rutaFoto(fotosCliente, 1),
          dniFrente: state.dniFrente?.path,
          dniReverso: state.dniReverso?.path,
        ),
        aval: loansLocalState?.isAval == true || state.isAval == true
            ? CustomerEntity(
                dni: loansLocalState?.documentAval ?? state.documentAval,
                nombres: loansLocalState?.fullNamesAval ?? state.fullNamesAval,
                apellidos: loansLocalState?.fullLastNamesAval ??
                    state.fullLastNamesAval,
                domicilio: loansLocalState?.domicilioAval ?? state.homeAval,
                email: loansLocalState?.emailAval ?? state.emailAval,
                celular: loansLocalState?.phoneAval ?? state.phoneAval,
                prestamos: null,
                prestamosAval: null,
                pagos: null,
                ventas: null,
                updatedAt: '',
                createdAt: '',
                imagenUno: _rutaFoto(fotosAval, 0),
                imagenDos: _rutaFoto(fotosAval, 1),
              )
            : null,
        bienes: garantiasData,
        usuarioId: event.userId,
        sucursalId: _preferences.token?.sucursal?.id ?? 1,
      );

      result.fold(
        (error) => emit(
          state.copyWith(
            loansStepStatusSaved: LoansStepStatus.error,
            message: error,
          ),
        ),
        (success) => emit(
          state.copyWith(
            loansStepStatusSaved: LoansStepStatus.success,
            message: '',
            documentClient:
                loansLocalState?.documentClient ?? state.documentClient,
          ),
        ),
      );
    } catch (e, stackTrace) {
      final detalle = e.toString().replaceAll('\n', ' ');
      emit(
        state.copyWith(
          loansStepStatusSaved: LoansStepStatus.error,
          message:
              'No se pudo guardar el préstamo. Revisa monto, plazo, interés y prenda. (${detalle.length > 90 ? detalle.substring(0, 90) : detalle})',
        ),
      );
    }
  }

  List<XFile> _elegirFotos(List<XFile>? enPantalla, List<XFile>? borrador) {
    if (enPantalla != null && enPantalla.isNotEmpty) return enPantalla;
    return borrador ?? <XFile>[];
  }

  String? _rutaFoto(List<XFile> fotos, int i) =>
      i < fotos.length ? fotos[i].path : null;

  void _onSaveFirstStepOne(
    SaveFirstStepOne event,
    Emitter<LoansStepState> emit,
  ) {
    emit(state.copyWith(index: 1));
  }

  void _onSaveSecondStepOne(
    SaveSecondStepOne event,
    Emitter<LoansStepState> emit,
  ) {
    emit(
      state.copyWith(
        index: event.index,
      ),
    );
  }

  void _onSaveThirdStepOne(
    SaveThirdStepOne event,
    Emitter<LoansStepState> emit,
  ) {
    emit(
      state.copyWith(
        index: event.index,
        description: event.value.description,
        categories: event.value.category,
        placa: event.value.placa,
        motor: event.value.motor,
        carroceria: event.value.carroceria,
        brand: event.value.brand,
        model: event.value.model,
        color: event.value.color,
        status: event.value.status,
        serie: event.value.serie,
        warrantyObservations: event.value.warrantyObservations,
        price: event.value.price,
        photoWarranty: event.value.photoWarranty,
      ),
    );
  }
}
