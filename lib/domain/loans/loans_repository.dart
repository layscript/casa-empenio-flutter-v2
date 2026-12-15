import 'dart:typed_data';

import 'package:casa_empenio_pe/domain/domain.dart';
import 'package:dartz/dartz.dart';

abstract class LoansRepository {
  /// Borrador del préstamo que se está registrando (guardado en el servidor)
  Future<void> guardarBorrador({required int usuarioId, required Map<String, dynamic> datos});
  Future<Map<String, dynamic>?> obtenerBorrador({required int usuarioId});
  Future<void> borrarBorrador({required int usuarioId});
  Future<Either<String, int>> getLastCode();
  Future<Either<String, LoansEntity>> getLoan({
    required int id,
    required int? userId,
  });
  Future<Either<String, List<LoansEntity>>> getLoans({
    required String? criterio,
    required int? userId,
    required int sucursal,
    String? categoria,
    int offset = 0,
  });

  Future<Either<String, ContratoEntity>> saveLoan({
    required int plazoDias,
    required double interes,
    required DateTime fechaPago,
    required double monto,
    required String observaciones,
    required CustomerEntity cliente,
    required CustomerEntity? aval,
    required List<Map<String, dynamic>> bienes,
    required String usuarioId,
    required bool renew,
    required int? cajaId,
    required int? sucursalId,
    int? parentLoanId,
  });

  Future<Either<String, bool>> updateLoan({
    required int plazoDias,
    required double interes,
    required DateTime fechaPago,
    required double monto,
    required String observaciones,
    required CustomerEntity cliente,
    required CustomerEntity? aval,
    required List<Map<String, dynamic>> bienes,
    required String usuarioId,
    required int idLoan,
    required int? cajaId,
    required int? sucursalId,
  });

  Future<bool> updateStatusLoan({
    required int idLoan,
    required String value,
  });
  Future<Either<String, bool>> deleteLoan({
    required int idLoan,
    required String userId,
  });

  Future<bool> anularLoan({
    required int idLoan,
    required String userId,
  });

  Future<Either<String, ReportsPaymentEntity>> getPayments({
    required int id,
  });

  Future<Either<String, bool>> deletePayment({
    required int id,
    required int userId,
    String motivo = '',
  });

  /// Resumen del periodo (prestado, cobrado por medio, renovaciones, serie diaria).
  Future<Either<String, Map<String, dynamic>>> getResumenPeriodo({
    required DateTime inicio,
    required DateTime fin,
    required int sucursalId,
  });

  /// Panel de control: cartera, vencidos, por vencer, cobrado y prestado hoy.
  Future<Either<String, Map<String, dynamic>>> getPanel({
    required int sucursalId,
  });

  Future<bool> savePayment({
    required int codigo,
    required double monto,
    required String userId,
    required String url,
    List<String>? urls,
    required bool? efectivo,
    required int? cajaId,
    bool isLiquidacion,
    String? medioPago,
    String? banco,
  });

  /// Pagar y renovar con este dinero: el capital pendiente pasa a un préstamo nuevo (sin mover caja). Devuelve el código nuevo o null.
  Future<String?> renewCapital({required int prestamoId, required String userId, bool perdonarInteres = false});

  /// Deja la renovación en espera (el cliente pagará más): el capital se renueva solo al cumplirse el plazo (cierre de caja o vencimiento).
  Future<bool> esperarRenovacion({required int prestamoId, required String userId, bool perdonarInteres = false});

  /// Renovación en espera del préstamo (minutosRestantes, capitalPendiente...) o null si no hay.
  Future<Map<String, dynamic>?> estadoEsperaRenovacion(int prestamoId);

  /// Mora/interés que se puede perdonar antes de cobrar (interesPendiente, moraUnDia, perdonadoTotal...) o null.
  Future<Map<String, dynamic>?> estadoMora(int prestamoId);

  /// Perdona mora antes de cobrar (baja el interés pendiente; queda en Auditoría). Devuelve true si se hizo.
  Future<bool> cambiarMedioDesembolso({required int prestamoId, required String userId, String medioPago = 'EFECTIVO', String? banco, List<Map<String, dynamic>>? partes});
  Future<bool> perdonarMora({required int prestamoId, required String userId, required double monto, required String motivo});

  /// Deshace el último perdón de mora.
  Future<bool> revertirPerdonMora({required int prestamoId, required String userId});

  Future<bool> cancelarEsperaRenovacion({required int prestamoId, required String userId});

  /// Renueva ya el capital de una renovación en espera. Devuelve el código del préstamo nuevo o null.
  Future<String?> renovarEsperaAhora({required int prestamoId, required String userId});

  Future<bool> payOffLoan({
    required int id,
    required int idPrestamo,
    required String userId,
  });

  Future<bool> addAmountLoan({
    required int codigo,
    required double monto,
    required String observaciones,
    required String userId,
    required String url,
    String? medioPago,
    String? banco,
  });

  Future<Uint8List> createInvoicePdf({required String url});
  Future<void> createSalesNote({required String id});
  Future<void> createLoanNote({required String id});
  Future<bool> createInvoceLoans({
    required String dni,
    required String fullName,
    required String? direccion,
    required int idPrestamo,
    required String userId,
    String? fecha,
  });

  Future<Either<String, String>> createImagePagos({
    required String path,
  });

  Future<Either<String, String>> createImageAumentos({
    required String path,
  });
}
