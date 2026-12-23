import 'package:flutter/foundation.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/database/enums.dart';
import '../../../orders/domain/entities/order_entity.dart';

/// Profile header numbers for one customer.
@immutable
class CustomerStats {
  const CustomerStats({
    required this.orderCount,
    required this.totalSpent,
    required this.since,
  });

  /// Non-cancelled orders.
  final int orderCount;

  /// Sum of non-cancelled order totals (VAT incl.).
  final double totalSpent;

  /// When the customer was added.
  final DateTime since;

  bool get isRegular => orderCount >= AppConfig.regularCustomerMinOrders;
}

/// Computes [CustomerStats] from the customer's orders (other customers' rows are ignored).
CustomerStats computeCustomerStats({
  required String customerId,
  required DateTime createdAt,
  required List<OrderEntity> orders,
}) {
  final live = orders.where(
    (o) => o.customerId == customerId && o.status != OrderStatus.cancelled,
  );
  return CustomerStats(
    orderCount: live.length,
    totalSpent: live.fold(0, (sum, o) => sum + o.totalAmount),
    since: createdAt,
  );
}
