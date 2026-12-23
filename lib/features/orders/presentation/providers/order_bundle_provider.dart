import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../branches/domain/entities/branch_entity.dart';
import '../../../branches/presentation/providers/branch_providers.dart';
import '../../../customers/domain/entities/customer_entity.dart';
import '../../../customers/presentation/providers/customer_providers.dart';
import '../../../payments/domain/entities/payment_entity.dart';
import '../../../payments/presentation/providers/payment_providers.dart';
import '../../../settings/domain/entities/shop_profile_entity.dart';
import '../../../settings/presentation/providers/shop_profile_providers.dart';
import '../../domain/entities/garment_template_entity.dart';
import '../../domain/entities/order_entity.dart';
import 'order_providers.dart';

/// Everything a document/detail screen needs about one order, resolved in one go.
@immutable
class OrderBundle {
  const OrderBundle({
    required this.order,
    required this.items,
    required this.templates,
    required this.payments,
    this.customer,
    this.branch,
    this.shop,
  });

  final OrderEntity order;
  final List<OrderItemEntity> items;
  final Map<String, GarmentTemplateEntity> templates;
  final List<PaymentEntity> payments;
  final CustomerEntity? customer;
  final BranchEntity? branch;
  final ShopProfileEntity? shop;

  /// Garment name for an item in [lang], falling back to the template id.
  String garmentName(OrderItemEntity item, String lang) =>
      templates[item.garmentTemplateId]?.name(lang) ?? item.garmentTemplateId;

  /// `INV-1042` for order `#TS-1042`.
  String get invoiceNo =>
      'INV-${order.orderNo.replaceAll(RegExp(r'[^0-9]'), '')}';
}

/// Loads an [OrderBundle] by order id (null when the order doesn't exist).
final orderBundleProvider = FutureProvider.autoDispose
    .family<OrderBundle?, String>((ref, orderId) async {
      final withItems = await ref
          .watch(orderRepositoryProvider)
          .getOrderById(orderId);
      if (withItems == null) return null;
      final order = withItems.order;
      final templates = await ref
          .watch(garmentTemplateRepositoryProvider)
          .getAll();
      return OrderBundle(
        order: order,
        items: withItems.items,
        templates: {for (final t in templates) t.id: t},
        payments: await ref
            .watch(paymentRepositoryProvider)
            .getByOrder(orderId),
        customer: await ref
            .watch(customerRepositoryProvider)
            .getById(order.customerId),
        branch: await ref
            .watch(branchRepositoryProvider)
            .getById(order.branchId),
        shop: await ref.watch(shopProfileProvider.future),
      );
    });
