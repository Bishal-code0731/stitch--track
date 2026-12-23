import '../entities/collect_payment.dart';
import '../entities/payment_entity.dart';

abstract interface class PaymentRepository {
  /// Payments for an order, oldest first.
  Future<List<PaymentEntity>> getByOrder(String orderId);

  /// Records a balance payment, lowers the order's `balanceDue`, issues the next
  /// receipt number and audits it. Throws [PaymentRejectedException].
  Future<CollectPaymentResult> collectBalance(CollectPaymentRequest request);
}
