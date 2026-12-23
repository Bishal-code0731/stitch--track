import '../../../../core/database/enums.dart';
import 'order_entity.dart';

/// Orders-list sort options (mockup sort sheet).
enum OrderSort { dueSoonest, newest, mostOverdue }

/// Whole days past the delivery date as of [today]; 0 when not late or already finished.
int daysOverdue(OrderEntity o, DateTime today) {
  if (o.status == OrderStatus.delivered || o.status == OrderStatus.cancelled) {
    return 0;
  }
  final due = DateTime(
    o.deliveryDate.year,
    o.deliveryDate.month,
    o.deliveryDate.day,
  );
  final day = DateTime(today.year, today.month, today.day);
  final d = day.difference(due).inDays;
  return d > 0 ? d : 0;
}

/// Returns a sorted copy; ties keep newest-first.
List<OrderEntity> sortOrders(
  List<OrderEntity> orders,
  OrderSort sort,
  DateTime today,
) {
  final list = [...orders]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  switch (sort) {
    case OrderSort.newest:
      break;
    case OrderSort.dueSoonest:
      list.sort((a, b) => a.deliveryDate.compareTo(b.deliveryDate));
    case OrderSort.mostOverdue:
      list.sort(
        (a, b) => daysOverdue(b, today).compareTo(daysOverdue(a, today)),
      );
  }
  return list;
}
