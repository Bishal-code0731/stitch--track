import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/enums.dart';

/// The one place that writes `OrderItem.stage`: a history row plus the new
/// stage. Callers (the stage-transition service, order cancellation) decide
/// whether the move is allowed and run it inside their transaction.
Future<void> writeItemStage(
  AppDatabase db, {
  required OrderItem item,
  required OrderStatus to,
  required String changedBy,
  required DateTime at,
  String? note,
  bool whatsappTriggered = false,
  Uuid uuid = const Uuid(),
}) async {
  await db.orderStatusHistoryDao.insertRow(
    OrderStatusHistoriesCompanion.insert(
      id: uuid.v4(),
      orderItemId: item.id,
      fromStatus: item.stage,
      toStatus: to,
      changedBy: changedBy,
      changedAt: at,
      notes: Value(note),
      whatsappTriggered: whatsappTriggered,
    ),
  );
  await db.orderItemDao.insertRow(item.copyWith(stage: to).toCompanion(false));
}
