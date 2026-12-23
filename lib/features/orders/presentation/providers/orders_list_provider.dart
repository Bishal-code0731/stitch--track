import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/enums.dart';
import '../../../../core/providers/active_branch_provider.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../branches/domain/entities/branch_entity.dart';
import '../../../branches/presentation/providers/branch_providers.dart';
import '../../../customers/presentation/providers/customer_providers.dart';
import '../../domain/entities/order_entity.dart';
import '../../domain/entities/order_requests.dart';
import '../../domain/entities/order_sort.dart';
import 'order_providers.dart';

/// Due-date window chips in the filter sheet.
enum DueRange { all, today, week, month }

/// The orders-list screen's filter/sort/search state.
@immutable
class OrdersListState {
  const OrdersListState({
    this.query = '',
    this.branchId,
    this.status,
    this.dueRange = DueRange.all,
    this.overdueOnly = false,
    this.sort = OrderSort.dueSoonest,
  });

  final String query;

  /// Explicit branch chosen in the filter sheet; null = follow `activeBranchProvider`.
  final String? branchId;
  final OrderStatus? status;
  final DueRange dueRange;
  final bool overdueOnly;
  final OrderSort sort;

  /// Filters counted on the "Filters" chip badge (search and sort excluded).
  int get activeFilterCount =>
      (branchId != null ? 1 : 0) +
      (status != null ? 1 : 0) +
      (dueRange != DueRange.all ? 1 : 0) +
      (overdueOnly ? 1 : 0);

  OrdersListState copyWith({
    String? query,
    String? Function()? branchId,
    OrderStatus? Function()? status,
    DueRange? dueRange,
    bool? overdueOnly,
    OrderSort? sort,
  }) => OrdersListState(
    query: query ?? this.query,
    branchId: branchId != null ? branchId() : this.branchId,
    status: status != null ? status() : this.status,
    dueRange: dueRange ?? this.dueRange,
    overdueOnly: overdueOnly ?? this.overdueOnly,
    sort: sort ?? this.sort,
  );
}

class OrdersListController extends Notifier<OrdersListState> {
  @override
  OrdersListState build() => const OrdersListState();

  void setQuery(String q) => state = state.copyWith(query: q);
  void setSort(OrderSort s) => state = state.copyWith(sort: s);
  void setOverdueOnly(bool v) => state = state.copyWith(overdueOnly: v);
  void clearBranch() => state = state.copyWith(branchId: () => null);
  void clearStatus() => state = state.copyWith(status: () => null);
  void clearDueRange() => state = state.copyWith(dueRange: DueRange.all);

  /// Applies the filter sheet's draft in one go.
  void applyFilters({
    required String? branchId,
    required OrderStatus? status,
    required DueRange dueRange,
    required bool overdueOnly,
  }) => state = state.copyWith(
    branchId: () => branchId,
    status: () => status,
    dueRange: dueRange,
    overdueOnly: overdueOnly,
  );

  void clearAll() => state = const OrdersListState();
}

final ordersListControllerProvider =
    NotifierProvider<OrdersListController, OrdersListState>(
      OrdersListController.new,
    );

/// Builds the repository filter for a list state as of [today] (pure, unit-tested).
OrderFilter orderFilterFor(OrdersListState s, DateTime today) {
  final day = DateTime(today.year, today.month, today.day);
  DateTime? from;
  DateTime? to;
  switch (s.dueRange) {
    case DueRange.all:
      break;
    case DueRange.today:
      from = day;
      to = day.add(const Duration(hours: 23, minutes: 59, seconds: 59));
    case DueRange.week:
      from = day;
      to = day.add(const Duration(days: 7, hours: 23, minutes: 59));
    case DueRange.month:
      from = day.subtract(const Duration(days: 31));
      to = day.add(const Duration(days: 31, hours: 23, minutes: 59));
  }
  return OrderFilter(
    status: s.status,
    search: s.query,
    dueFrom: from,
    dueTo: to,
    overdueAsOf: s.overdueOnly ? today : null,
  );
}

/// One row of the orders list, with everything the card shows.
@immutable
class OrderListRow {
  const OrderListRow({
    required this.order,
    required this.customerName,
    required this.itemCount,
    this.branch,
  });

  final OrderEntity order;
  final String customerName;
  final int itemCount;
  final BranchEntity? branch;
}

/// Filtered + sorted rows for the current list state, scoped to the effective branch.
final ordersListProvider = FutureProvider.autoDispose<List<OrderListRow>>((
  ref,
) async {
  final s = ref.watch(ordersListControllerProvider);
  // Explicit filter → session's active branch → a non-admin's own branch (never all branches).
  final user = ref.watch(authSessionProvider).value;
  final branchId =
      s.branchId ??
      ref.watch(activeBranchProvider) ??
      (user != null && !user.isAdmin ? user.branchIds.firstOrNull : null);
  final now = DateTime.now();
  final orders = await ref
      .watch(orderRepositoryProvider)
      .getOrders(branchId: branchId, filter: orderFilterFor(s, now));
  final counts = await ref.watch(orderItemRepositoryProvider).countByOrder();
  final branches = {
    for (final b in await ref.watch(branchesProvider.future)) b.id: b,
  };
  final customers = ref.watch(customerRepositoryProvider);
  final names = <String, String>{};
  for (final id in orders.map((o) => o.customerId).toSet()) {
    names[id] = (await customers.getById(id))?.name ?? '';
  }
  return [
    for (final o in sortOrders(orders, s.sort, now))
      OrderListRow(
        order: o,
        customerName: names[o.customerId] ?? '',
        itemCount: counts[o.id] ?? 0,
        branch: branches[o.branchId],
      ),
  ];
});
