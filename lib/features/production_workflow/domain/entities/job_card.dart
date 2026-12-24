import 'package:flutter/foundation.dart';

import '../../../../core/database/enums.dart';

/// A worker's note or issue report on one garment, newest first on the card.
@immutable
class GarmentNoteEntity {
  const GarmentNoteEntity({
    required this.id,
    required this.kind,
    required this.authorName,
    required this.createdAt,
    this.issueType,
    this.body,
    this.resolvedAt,
  });

  final String id;
  final GarmentNoteKind kind;
  final GarmentIssueType? issueType;
  final String? body;
  final String authorName;
  final DateTime createdAt;
  final DateTime? resolvedAt;

  bool get isOpenIssue => kind == GarmentNoteKind.issue && resolvedAt == null;
}

/// Everything the Job Card shows for one garment.
@immutable
class JobCard {
  const JobCard({
    required this.orderItemId,
    required this.orderId,
    required this.orderNo,
    required this.barcode,
    required this.garmentEn,
    required this.garmentNe,
    required this.customerName,
    required this.stage,
    required this.quantity,
    required this.unit,
    required this.measurements,
    required this.instructions,
    required this.notes,
    required this.dueDate,
    this.trialDate,
    this.fabric,
  });

  final String orderItemId;
  final String orderId;
  final String orderNo;
  final String barcode;
  final String garmentEn;
  final String garmentNe;
  final String customerName;
  final OrderStatus stage;
  final int quantity;
  final GarmentUnit unit;

  /// Field id → value, in the garment template's field order.
  final Map<String, double> measurements;

  /// The counter's special instructions, one per line of `OrderItem.notes`.
  final List<String> instructions;
  final String? fabric;
  final List<GarmentNoteEntity> notes;
  final DateTime dueDate;

  /// The order's fitting date, if one is booked.
  final DateTime? trialDate;

  String garment(String lang) => lang == 'ne' ? garmentNe : garmentEn;
}

/// Splits `OrderItem.notes` into instruction lines (blank lines dropped).
List<String> splitInstructions(String? notes) => [
  for (final line in (notes ?? '').split('\n'))
    if (line.trim().isNotEmpty) line.trim(),
];
