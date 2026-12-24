import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/entities/completed_job.dart';
import '../../domain/repositories/my_work_repository.dart';

/// Drift-backed [MyWorkRepository]: completed assignments joined to their
/// garment, order and template.
class LocalMyWorkRepository implements MyWorkRepository {
  LocalMyWorkRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<CompletedJob>> getCompletedJobs(String workerId) async {
    final a = _db.orderItemAssignments;
    final i = _db.orderItems;
    final o = _db.orders;
    final g = _db.garmentTemplates;
    final rows =
        await (_db.select(a).join([
                innerJoin(i, i.id.equalsExp(a.orderItemId)),
                innerJoin(o, o.id.equalsExp(i.orderId)),
                innerJoin(g, g.id.equalsExp(i.garmentTemplateId)),
              ])
              ..where(
                a.workerId.equals(workerId) &
                    a.completedAt.isNotNull() &
                    a.stage.isIn(productiveStages.map((s) => s.name)),
              )
              ..orderBy([OrderingTerm.desc(a.completedAt)]))
            .get();
    return [
      for (final r in rows)
        CompletedJob(
          assignmentId: r.readTable(a).id,
          orderItemId: r.readTable(i).id,
          orderNo: r.readTable(o).orderNo,
          garmentEn: r.readTable(g).nameEn,
          garmentNe: r.readTable(g).nameNe,
          stage: r.readTable(a).stage,
          completedAt: r.readTable(a).completedAt!,
        ),
    ];
  }
}
