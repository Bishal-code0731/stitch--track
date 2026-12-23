import 'package:flutter/foundation.dart';

import '../../../../core/database/enums.dart';
import 'payment_entity.dart';

/// Request to collect (part of) an order's outstanding balance.
@immutable
class CollectPaymentRequest {
  const CollectPaymentRequest({
    required this.orderId,
    required this.amount,
    required this.mode,
    required this.collectedBy,
  });

  final String orderId;
  final double amount;
  final PaymentMode mode;
  final String collectedBy;
}

/// Outcome of a collection — everything the receipt shows.
@immutable
class CollectPaymentResult {
  const CollectPaymentResult({
    required this.payment,
    required this.orderNo,
    required this.balanceBefore,
    required this.balanceAfter,
  });

  final PaymentEntity payment;
  final String orderNo;
  final double balanceBefore;
  final double balanceAfter;

  bool get cleared => balanceAfter <= 0;
}

/// Why a collection was refused.
enum PaymentRejection {
  orderNotFound,
  orderCancelled,
  nothingDue,
  invalidAmount,
  exceedsBalance,
}

class PaymentRejectedException implements Exception {
  const PaymentRejectedException(this.reason);

  final PaymentRejection reason;

  @override
  String toString() => 'PaymentRejectedException(${reason.name})';
}
