import 'package:flutter/foundation.dart';

import '../../../../core/database/enums.dart';

/// Kind of audit-trail row (drives icon + colour on the Activity tab).
enum ActivityKind { create, stage, edit, payment, branchMove, cancel, other }

/// One audit-trail row, merged from AuditLog, OrderStatusHistory and Payments.
@immutable
class ActivityEntry {
  const ActivityEntry({
    required this.kind,
    required this.action,
    required this.actorName,
    required this.actorRole,
    required this.at,
    this.orderItemId,
    this.toStage,
    this.branchId,
    this.amount,
    this.paymentMode,
    this.paymentType,
    this.note,
  });

  final ActivityKind kind;

  /// Raw audit action (e.g. `order.create`) — shown as-is for unknown kinds.
  final String action;
  final String actorName;

  /// Role name of the actor (`Admin`, `Counter`, `Production Worker`), empty if unknown.
  final String actorRole;
  final DateTime at;
  final String? orderItemId;
  final OrderStatus? toStage;
  final String? branchId;
  final double? amount;
  final PaymentMode? paymentMode;
  final PaymentType? paymentType;

  /// Free-text note recorded with the event (e.g. the cancellation audit note).
  final String? note;
}

/// One WhatsApp/SMS message logged for the order.
@immutable
class OrderMessage {
  const OrderMessage({
    required this.id,
    required this.channel,
    required this.triggerType,
    required this.body,
    required this.status,
    this.sentAt,
  });

  final String id;
  final MessageChannel channel;
  final String triggerType;
  final String body;
  final MessageStatus status;

  /// Null while still queued.
  final DateTime? sentAt;
}

/// Everything the Admin Activity tab shows (both lists newest first).
@immutable
class OrderActivity {
  const OrderActivity({required this.entries, required this.messages});

  final List<ActivityEntry> entries;
  final List<OrderMessage> messages;
}
