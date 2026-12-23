import '../../../../core/database/enums.dart';
import '../entities/order_activity.dart';
import '../entities/order_entity.dart';
import '../entities/order_requests.dart';
import '../entities/stage_timeline.dart';

/// The order lifecycle's data gateway.
abstract interface class OrderRepository {
  Future<List<OrderEntity>> getOrders({String? branchId, OrderFilter filter});

  /// A single order with its line items, or null if not found.
  Future<OrderWithItems?> getOrderById(String id);

  Future<OrderWithItems> createOrder(NewOrderRequest request);

  /// Edits an existing order's discount/dates/notes, recomputing VAT/total and balance.
  Future<OrderWithItems> updateOrder(UpdateOrderRequest request);

  Future<OrderWithItems> cancelOrder({
    required String orderId,
    required CancelledReason reason,
    required String cancelledBy,
    String? note,
    bool refundAdvance = false,
  });

  Future<OrderWithItems> updateItemStage({
    required String orderItemId,
    required OrderStatus toStage,
    required String changedBy,
    String? note,
    bool whatsappTriggered = false,
  });

  /// Moves an order to another branch (Admin) and audits it.
  Future<OrderWithItems> reassignBranch({
    required String orderId,
    required String branchId,
    required String changedBy,
  });

  /// Every stage change of every garment in the order, oldest first.
  Future<List<StatusChangeEntity>> getStatusHistory(String orderId);

  /// Replaces one garment's measurements (Order Detail "Edit") and audits it.
  Future<OrderWithItems> updateItemMeasurements({
    required String orderItemId,
    required String measurementsJson,
    required String changedBy,
  });

  /// Audit trail + message history for the Admin Activity tab.
  Future<OrderActivity> getActivity(String orderId);

  /// Queues a WhatsApp message to the order's customer for [event].
  Future<void> sendCustomerUpdate({
    required String orderId,
    required WhatsAppEventType event,
    required String sentBy,
  });

  /// The customer's latest measurements per garment type (newest first),
  /// taken from non-cancelled order history.
  Future<List<SavedMeasurement>> savedMeasurementsFor(String customerId);

  Future<LastMeasurements?> lastMeasurementsFor({
    required String customerId,
    required String templateId,
  });
}

class LastMeasurements {
  const LastMeasurements({required this.values, required this.orderDate});
  final Map<String, double> values;
  final DateTime orderDate;
}

/// Latest recorded measurements of one garment type for a customer.
class SavedMeasurement {
  const SavedMeasurement({
    required this.templateId,
    required this.values,
    required this.unit,
    required this.orderDate,
  });
  final String templateId;
  final Map<String, double> values;
  final GarmentUnit unit;
  final DateTime orderDate;
}
