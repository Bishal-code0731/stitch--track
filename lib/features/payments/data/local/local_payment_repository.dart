import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/enums.dart';
import '../../domain/entities/collect_payment.dart';
import '../../domain/entities/payment_entity.dart';
import '../../domain/repositories/payment_repository.dart';
import 'receipt_numbers.dart';

/// Drift-backed [PaymentRepository].
class LocalPaymentRepository implements PaymentRepository {
  LocalPaymentRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  @override
  Future<List<PaymentEntity>> getByOrder(String orderId) async {
    final rows = await _db.paymentDao.getByOrder(orderId)
      ..sort((a, b) => a.collectedAt.compareTo(b.collectedAt));
    return rows.map(toPaymentEntity).toList();
  }

  @override
  Future<CollectPaymentResult> collectBalance(
    CollectPaymentRequest request,
  ) async {
    // Work in paisa so 0.1 + 0.2 style drift can't leave a phantom balance.
    int paisa(double v) => (v * 100).round();
    return _db.transaction(() async {
      final order = await _db.orderDao.getById(request.orderId);
      if (order == null) {
        throw const PaymentRejectedException(PaymentRejection.orderNotFound);
      }
      if (order.status == OrderStatus.cancelled) {
        throw const PaymentRejectedException(PaymentRejection.orderCancelled);
      }
      final due = paisa(order.balanceDue);
      final amount = paisa(request.amount);
      if (due <= 0) {
        throw const PaymentRejectedException(PaymentRejection.nothingDue);
      }
      if (amount <= 0) {
        throw const PaymentRejectedException(PaymentRejection.invalidAmount);
      }
      if (amount > due) {
        throw const PaymentRejectedException(PaymentRejection.exceedsBalance);
      }

      final now = DateTime.now();
      final row = PaymentsCompanion.insert(
        id: _uuid.v4(),
        orderId: order.id,
        amount: amount / 100,
        mode: request.mode,
        type: PaymentType.balance,
        receiptNo: await nextReceiptNo(_db),
        collectedBy: request.collectedBy,
        collectedAt: now,
      );
      await _db.paymentDao.insertRow(row);
      final after = (due - amount) / 100;
      await _db.orderDao.insertRow(
        order.copyWith(balanceDue: after).toCompanion(false),
      );
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _uuid.v4(),
          userId: request.collectedBy,
          action: 'payment.collect',
          entityType: 'order',
          entityId: order.id,
          branchId: Value(order.branchId),
          deviceId: AppConfig.localDeviceId,
          timestamp: now,
        ),
      );
      final saved = (await _db.paymentDao.getById(row.id.value))!;
      return CollectPaymentResult(
        payment: toPaymentEntity(saved),
        orderNo: order.orderNo,
        balanceBefore: due / 100,
        balanceAfter: after,
      );
    });
  }
}

PaymentEntity toPaymentEntity(Payment r) => PaymentEntity(
  id: r.id,
  orderId: r.orderId,
  amount: r.amount,
  mode: r.mode,
  type: r.type,
  receiptNo: r.receiptNo,
  collectedBy: r.collectedBy,
  collectedAt: r.collectedAt,
);
