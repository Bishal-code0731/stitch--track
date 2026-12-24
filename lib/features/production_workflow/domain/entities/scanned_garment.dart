import 'package:flutter/foundation.dart';

import '../../../../core/database/enums.dart';

/// What the scan preview shows for a garment found by its barcode.
@immutable
class ScannedGarment {
  const ScannedGarment({
    required this.orderItemId,
    required this.orderId,
    required this.orderNo,
    required this.barcode,
    required this.garmentEn,
    required this.garmentNe,
    required this.customerName,
    required this.customerPhone,
    required this.stage,
  });

  final String orderItemId;
  final String orderId;
  final String orderNo;
  final String barcode;
  final String garmentEn;
  final String garmentNe;
  final String customerName;
  final String customerPhone;
  final OrderStatus stage;

  String garment(String lang) => lang == 'ne' ? garmentNe : garmentEn;

  /// Where a scan can move it next (null: nothing left for production).
  OrderStatus? get nextStage => nextProductionStage(stage);
}

/// The production step after [stage]; Ready → Delivered is the counter's
/// dispatch, so production stops at Ready.
OrderStatus? nextProductionStage(OrderStatus stage) => switch (stage) {
  OrderStatus.booked => OrderStatus.cutting,
  OrderStatus.cutting => OrderStatus.stitching,
  OrderStatus.stitching => OrderStatus.trial,
  OrderStatus.trial => OrderStatus.ready,
  OrderStatus.ready || OrderStatus.delivered || OrderStatus.cancelled => null,
};

/// Scanner output and typed codes are matched the same way: trimmed, upper-case.
String normalizeBarcode(String raw) => raw.trim().toUpperCase();
