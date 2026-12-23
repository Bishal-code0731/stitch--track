import '../../../../core/database/enums.dart';

/// Whether a garment at [stage] can be edited (measurements, dates).
///
/// Counter keeps the SRS FR-ORD-013 lock (only before Stitching). Admin may edit
/// at any stage except once the garment is Delivered or Cancelled.
bool canEditAtStage(OrderStatus stage, {required bool isAdmin}) {
  if (stage == OrderStatus.delivered || stage == OrderStatus.cancelled) {
    return false;
  }
  if (isAdmin) return true;
  return stage == OrderStatus.booked || stage == OrderStatus.cutting;
}
