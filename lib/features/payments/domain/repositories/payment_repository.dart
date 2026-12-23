import '../entities/payment_entity.dart';

abstract interface class PaymentRepository {
  /// Payments for an order, oldest first.
  Future<List<PaymentEntity>> getByOrder(String orderId);
}
