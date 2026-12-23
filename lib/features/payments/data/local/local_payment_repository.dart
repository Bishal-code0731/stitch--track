import '../../../../core/database/app_database.dart';
import '../../domain/entities/payment_entity.dart';
import '../../domain/repositories/payment_repository.dart';

/// Drift-backed [PaymentRepository].
class LocalPaymentRepository implements PaymentRepository {
  LocalPaymentRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<PaymentEntity>> getByOrder(String orderId) async {
    final rows = await _db.paymentDao.getByOrder(orderId)
      ..sort((a, b) => a.collectedAt.compareTo(b.collectedAt));
    return rows.map(toPaymentEntity).toList();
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
