import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../customers/presentation/providers/customer_profile_provider.dart';
import '../../domain/entities/order_activity.dart';
import '../../domain/entities/stage_timeline.dart';
import 'order_bundle_provider.dart';
import 'order_providers.dart';
import 'orders_list_provider.dart';

/// Per-order stage history (all garments), oldest first.
final orderHistoryProvider = FutureProvider.autoDispose
    .family<List<StatusChangeEntity>, String>(
      (ref, orderId) =>
          ref.watch(orderRepositoryProvider).getStatusHistory(orderId),
    );

/// Audit trail + messages for the Admin Activity tab.
final orderActivityProvider = FutureProvider.autoDispose
    .family<OrderActivity, String>(
      (ref, orderId) => ref.watch(orderRepositoryProvider).getActivity(orderId),
    );

/// Drops every cached view of one order after it changes (detail, timeline,
/// activity, the orders list, and the customer's profile when known).
void invalidateOrder(WidgetRef ref, String orderId, {String? customerId}) {
  ref
    ..invalidate(orderBundleProvider(orderId))
    ..invalidate(orderHistoryProvider(orderId))
    ..invalidate(orderActivityProvider(orderId))
    ..invalidate(ordersListProvider);
  if (customerId != null) ref.invalidate(customerProfileProvider(customerId));
}
