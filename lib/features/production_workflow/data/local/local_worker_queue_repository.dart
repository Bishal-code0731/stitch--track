import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/enums.dart';
import '../../domain/entities/worker_job.dart';
import '../../domain/repositories/worker_queue_repository.dart';

/// Drift-backed [WorkerQueueRepository].
class LocalWorkerQueueRepository implements WorkerQueueRepository {
  LocalWorkerQueueRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<WorkerJob>> getQueue(String workerId) async {
    final a = _db.orderItemAssignments;
    final i = _db.orderItems;
    final o = _db.orders;
    final c = _db.customers;
    final g = _db.garmentTemplates;
    final rows =
        await (_db.select(a).join([
              innerJoin(i, i.id.equalsExp(a.orderItemId)),
              innerJoin(o, o.id.equalsExp(i.orderId)),
              innerJoin(c, c.id.equalsExp(o.customerId)),
              innerJoin(g, g.id.equalsExp(i.garmentTemplateId)),
            ])..where(
              a.workerId.equals(workerId) &
                  a.completedAt.isNull() &
                  o.status.equalsValue(OrderStatus.cancelled).not(),
            ))
            .get();

    final jobs = <String, WorkerJob>{};
    for (final r in rows) {
      final item = r.readTable(i);
      final assignment = r.readTable(a);
      // The garment's live stage wins; an item still Booked shows as the stage it's assigned for.
      final stage = workerQueueStages.contains(item.stage)
          ? item.stage
          : item.stage == OrderStatus.booked &&
                workerQueueStages.contains(assignment.stage)
          ? assignment.stage
          : null;
      if (stage == null) continue; // Ready / Delivered / Cancelled: done here.
      final order = r.readTable(o);
      final template = r.readTable(g);
      // One card per garment even if it holds two open assignments.
      jobs.putIfAbsent(
        item.id,
        () => WorkerJob(
          assignmentId: assignment.id,
          orderItemId: item.id,
          orderId: order.id,
          orderNo: order.orderNo,
          garmentEn: template.nameEn,
          garmentNe: template.nameNe,
          customerName: r.readTable(c).name,
          stage: stage,
          barcode: item.barcode,
          dueDate: order.deliveryDate,
        ),
      );
    }
    return sortWorkerQueue(jobs.values);
  }
}
