import 'package:flutter/foundation.dart';

import '../../../../core/database/enums.dart';

/// One money-in event against an order (advance or balance).
@immutable
class PaymentEntity {
  const PaymentEntity({
    required this.id,
    required this.orderId,
    required this.amount,
    required this.mode,
    required this.type,
    required this.receiptNo,
    required this.collectedBy,
    required this.collectedAt,
  });

  final String id;
  final String orderId;
  final double amount;
  final PaymentMode mode;
  final PaymentType type;
  final String receiptNo;
  final String collectedBy;
  final DateTime collectedAt;
}
