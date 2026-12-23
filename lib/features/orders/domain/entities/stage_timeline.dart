import 'package:flutter/foundation.dart';

import '../../../../core/database/enums.dart';

/// One `OrderStatusHistory` row (a garment moving between stages).
@immutable
class StatusChangeEntity {
  const StatusChangeEntity({
    required this.id,
    required this.orderItemId,
    required this.fromStatus,
    required this.toStatus,
    required this.changedBy,
    required this.changedAt,
    required this.whatsappTriggered,
    this.notes,
  });

  final String id;
  final String orderItemId;
  final OrderStatus fromStatus;
  final OrderStatus toStatus;
  final String changedBy;
  final DateTime changedAt;
  final String? notes;
  final bool whatsappTriggered;
}

enum TimelineState { done, current, pending }

/// One row of the vertical stage timeline.
@immutable
class TimelineStep {
  const TimelineStep({required this.stage, required this.state, this.date});

  final OrderStatus stage;
  final TimelineState state;

  /// When the stage was reached (done/current), or its planned date (pending trial/delivery).
  final DateTime? date;
}

/// Production stages in order; cancelled is not a step.
const productionStages = [
  OrderStatus.booked,
  OrderStatus.cutting,
  OrderStatus.stitching,
  OrderStatus.trial,
  OrderStatus.ready,
  OrderStatus.delivered,
];

/// Builds one garment's timeline from its stage, its history rows and the order dates.
/// Stages before the current one are done even without a history row (skipped/unlogged).
List<TimelineStep> buildStageTimeline({
  required OrderStatus currentStage,
  required List<StatusChangeEntity> history,
  required DateTime orderDate,
  DateTime? trialDate,
  required DateTime deliveryDate,
}) {
  // Latest arrival per stage wins (a garment can bounce back after a trial).
  final reached = <OrderStatus, DateTime>{OrderStatus.booked: orderDate};
  for (final h in [
    ...history,
  ]..sort((a, b) => a.changedAt.compareTo(b.changedAt))) {
    reached[h.toStatus] = h.changedAt;
  }
  final cur = currentStage == OrderStatus.cancelled
      ? -1
      : productionStages.indexOf(currentStage);
  return [
    for (var i = 0; i < productionStages.length; i++)
      () {
        final s = productionStages[i];
        final state = i < cur
            ? TimelineState.done
            : i == cur
            ? TimelineState.current
            : TimelineState.pending;
        final planned = s == OrderStatus.trial
            ? trialDate
            : s == OrderStatus.delivered
            ? deliveryDate
            : null;
        return TimelineStep(
          stage: s,
          state: state,
          date: state == TimelineState.pending ? planned : reached[s],
        );
      }(),
  ];
}
