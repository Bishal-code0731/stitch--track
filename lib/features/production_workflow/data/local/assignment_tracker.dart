import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/enums.dart';
import '../../domain/entities/worker_job.dart';

/// Keeps `OrderItemAssignment`s in step with a garment moving [from] → [to]
/// (called by the stage-transition service inside its transaction):
/// - the open assignment(s) for [from] are completed at [at]; finished
///   cutting/stitching nobody was assigned is credited to [changedBy];
/// - if nothing else is open on the garment and [to] is a queue stage, the
///   same worker carries it on, so the job stays in their queue until the
///   counter reassigns it.
Future<void> trackAssignments(
  AppDatabase db, {
  required OrderItem item,
  required OrderStatus from,
  required OrderStatus to,
  required String changedBy,
  required DateTime at,
  Uuid uuid = const Uuid(),
}) async {
  final a = db.orderItemAssignments;
  final open =
      await (db.select(a)..where(
            (r) => r.orderItemId.equals(item.id) & r.completedAt.isNull(),
          ))
          .get();
  final finishing = open.where((r) => r.stage == from).toList();

  for (final r in finishing) {
    await db.into(a).insertOnConflictUpdate(r.copyWith(completedAt: Value(at)));
  }
  if (finishing.isEmpty &&
      (from == OrderStatus.cutting || from == OrderStatus.stitching)) {
    await db
        .into(a)
        .insert(
          OrderItemAssignmentsCompanion.insert(
            id: uuid.v4(),
            orderItemId: item.id,
            workerId: changedBy,
            stage: from,
            completedAt: Value(at),
          ),
        );
  }

  final stillOpen = open.length - finishing.length;
  if (stillOpen == 0 && workerQueueStages.contains(to)) {
    await db
        .into(a)
        .insert(
          OrderItemAssignmentsCompanion.insert(
            id: uuid.v4(),
            orderItemId: item.id,
            workerId: finishing.isEmpty ? changedBy : finishing.first.workerId,
            stage: to,
            startedAt: Value(at),
          ),
        );
  }
}
