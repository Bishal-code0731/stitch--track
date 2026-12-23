import '../../../../core/database/enums.dart';
import 'order_entity.dart';

/// Which WhatsApp template "Send update" uses for the order's current stage.
WhatsAppEventType updateEventFor(OrderEntity o) => switch (o.status) {
  OrderStatus.ready => WhatsAppEventType.readyForPickup,
  _ => WhatsAppEventType.custom,
};

/// Which template "Send reminder" uses: trial reminder while a trial is still ahead,
/// pickup once ready, otherwise a generic update.
WhatsAppEventType reminderEventFor(OrderEntity o) {
  const beforeTrial = {
    OrderStatus.booked,
    OrderStatus.cutting,
    OrderStatus.stitching,
    OrderStatus.trial,
  };
  if (o.trialDate != null && beforeTrial.contains(o.status)) {
    return WhatsAppEventType.trialReminder;
  }
  return updateEventFor(o);
}
