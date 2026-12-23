import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../orders/domain/entities/garment_template_entity.dart';
import '../../../orders/domain/entities/order_entity.dart';
import '../../../orders/domain/entities/order_requests.dart';
import '../../../orders/domain/repositories/order_repository.dart';
import '../../../orders/presentation/providers/order_providers.dart';
import '../../domain/entities/customer_entity.dart';
import '../../domain/entities/customer_stats.dart';
import 'customer_providers.dart';

/// Everything the Customer Profile screen shows.
@immutable
class CustomerProfile {
  const CustomerProfile({
    required this.customer,
    required this.stats,
    required this.orders,
    required this.measurements,
    required this.templates,
  });

  final CustomerEntity customer;
  final CustomerStats stats;

  /// All the customer's orders (cancelled included), newest first.
  final List<OrderWithItems> orders;
  final List<SavedMeasurement> measurements;
  final Map<String, GarmentTemplateEntity> templates;

  String garmentName(String templateId, String lang) =>
      templates[templateId]?.name(lang) ?? templateId;
}

/// Loads a [CustomerProfile] (null when the customer doesn't exist).
/// Orders are not branch-scoped: a customer's history spans every branch.
final customerProfileProvider = FutureProvider.autoDispose
    .family<CustomerProfile?, String>((ref, customerId) async {
      final customer = await ref
          .watch(customerRepositoryProvider)
          .getById(customerId);
      if (customer == null) return null;
      final repo = ref.watch(orderRepositoryProvider);
      final orders = await repo.getOrders(
        filter: OrderFilter(customerId: customerId),
      );
      final withItems = <OrderWithItems>[
        for (final o in [
          ...orders,
        ]..sort((a, b) => b.orderDate.compareTo(a.orderDate)))
          (await repo.getOrderById(o.id))!,
      ];
      final templates = await ref
          .watch(garmentTemplateRepositoryProvider)
          .getAll();
      return CustomerProfile(
        customer: customer,
        stats: computeCustomerStats(
          customerId: customerId,
          createdAt: customer.createdAt,
          orders: orders,
        ),
        orders: withItems,
        measurements: await repo.savedMeasurementsFor(customerId),
        templates: {for (final t in templates) t.id: t},
      );
    });
