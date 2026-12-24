import 'package:flutter/foundation.dart';

import '../../../../core/database/enums.dart';

/// The lifecycle's forward step from [from] (Booked → … → Ready → Delivered);
/// null once delivered or cancelled. Cancelling is order-level, not a step.
OrderStatus? lifecycleNextStage(OrderStatus from) => switch (from) {
  OrderStatus.booked => OrderStatus.cutting,
  OrderStatus.cutting => OrderStatus.stitching,
  OrderStatus.stitching => OrderStatus.trial,
  OrderStatus.trial => OrderStatus.ready,
  OrderStatus.ready => OrderStatus.delivered,
  OrderStatus.delivered || OrderStatus.cancelled => null,
};

/// Whether the transition service accepts moving a garment [from] → [to].
bool isAllowedStageTransition(OrderStatus from, OrderStatus to) =>
    lifecycleNextStage(from) == to;

/// Which WhatsApp template a move to [to] uses.
WhatsAppEventType stageChangeEvent(OrderStatus to) => switch (to) {
  OrderStatus.trial => WhatsAppEventType.trialReminder,
  OrderStatus.ready => WhatsAppEventType.readyForPickup,
  _ => WhatsAppEventType.custom,
};

/// Everything the Confirm Stage Change sheet shows before the move.
@immutable
class StageChangePreview {
  const StageChangePreview({
    required this.orderItemId,
    required this.orderNo,
    required this.garmentEn,
    required this.garmentNe,
    required this.customerName,
    required this.customerPhone,
    required this.from,
    required this.to,
    required this.messageEn,
    required this.messageNe,
  });

  final String orderItemId;
  final String orderNo;
  final String garmentEn;
  final String garmentNe;
  final String customerName;
  final String customerPhone;
  final OrderStatus from;
  final OrderStatus to;

  /// The customer message, rendered from the relevant template in each language.
  final String messageEn;
  final String messageNe;

  String garment(String lang) => lang == 'ne' ? garmentNe : garmentEn;
  String message(String lang) => lang == 'ne' ? messageNe : messageEn;

  /// No phone, no WhatsApp.
  bool get canNotify => customerPhone.isNotEmpty;

  /// Customers hear about trial and pickup by default; internal moves stay quiet.
  bool get notifyByDefault =>
      canNotify && (to == OrderStatus.trial || to == OrderStatus.ready);
}

@immutable
class StageChangeResult {
  const StageChangeResult({
    required this.from,
    required this.to,
    required this.notified,
  });

  final OrderStatus from;
  final OrderStatus to;

  /// A WhatsApp message was queued for the customer.
  final bool notified;
}

/// The single path that moves a garment through its lifecycle — scan, Job
/// Card and dispatch all call this, so history and customer messages can't
/// be skipped on one of them.
abstract interface class StageTransitionService {
  /// Throws `OrderNotFoundException` / `InvalidStageTransitionException`.
  Future<StageChangePreview> preview({
    required String orderItemId,
    required OrderStatus toStage,
  });

  /// Writes the history row and new stage, rolls up the order status, and
  /// queues a WhatsApp message in [lang] when [notifyCustomer] is set.
  Future<StageChangeResult> changeStage({
    required String orderItemId,
    required OrderStatus toStage,
    required String changedBy,
    String? note,
    bool notifyCustomer = false,
    String lang = 'en',
  });
}
