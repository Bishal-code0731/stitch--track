import 'package:flutter/foundation.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/database/enums.dart';

/// Production stages a worker's queue can show.
const Set<OrderStatus> workerQueueStages = {
  OrderStatus.cutting,
  OrderStatus.stitching,
  OrderStatus.trial,
};

/// One garment in a worker's queue: an open assignment joined with its item, order and customer.
@immutable
class WorkerJob {
  const WorkerJob({
    required this.assignmentId,
    required this.orderItemId,
    required this.orderId,
    required this.orderNo,
    required this.garmentEn,
    required this.garmentNe,
    required this.customerName,
    required this.stage,
    required this.barcode,
    required this.dueDate,
  });

  final String assignmentId;
  final String orderItemId;
  final String orderId;
  final String orderNo;
  final String garmentEn;
  final String garmentNe;
  final String customerName;

  /// Where the garment is now (cutting / stitching / trial).
  final OrderStatus stage;
  final String barcode;

  /// The order's delivery date.
  final DateTime dueDate;

  String garment(String lang) => lang == 'ne' ? garmentNe : garmentEn;

  /// Whole days from [today] to the due date (negative once past due).
  int daysLeft(DateTime today) {
    final due = DateTime(dueDate.year, dueDate.month, dueDate.day);
    final day = DateTime(today.year, today.month, today.day);
    return due.difference(day).inDays;
  }

  bool isOverdue(DateTime today) => daysLeft(today) < 0;

  /// Due within [AppConfig.workerPriorityDueDays] but not yet overdue.
  bool isPriority(DateTime today) {
    final d = daysLeft(today);
    return d >= 0 && d <= AppConfig.workerPriorityDueDays;
  }
}

/// Queue order: earliest due first (so overdue, then due-soon, lead); ties by order no.
List<WorkerJob> sortWorkerQueue(Iterable<WorkerJob> jobs) =>
    jobs.toList()..sort((a, b) {
      final byDue = a.dueDate.compareTo(b.dueDate);
      return byDue != 0 ? byDue : a.orderNo.compareTo(b.orderNo);
    });
