import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/enums.dart';
import '../../../orders/domain/entities/measurement_utils.dart';
import '../../domain/entities/job_card.dart';
import '../../domain/repositories/job_card_repository.dart';

/// Drift-backed [JobCardRepository].
class LocalJobCardRepository implements JobCardRepository {
  LocalJobCardRepository(this._db, {Uuid? uuid, DateTime Function()? clock})
    : _uuid = uuid ?? const Uuid(),
      _now = clock ?? DateTime.now;

  final AppDatabase _db;
  final Uuid _uuid;
  final DateTime Function() _now;

  @override
  Future<JobCard?> getJobCard(String orderItemId) async {
    final item = await _db.orderItemDao.getById(orderItemId);
    if (item == null) return null;
    final order = await _db.orderDao.getById(item.orderId);
    if (order == null) return null;
    final customer = await _db.customerDao.getById(order.customerId);
    final template = await _db.garmentTemplateDao.getById(
      item.garmentTemplateId,
    );

    // Template order first, then anything extra that was measured.
    final values = parseMeasurementValues(item.measurementsJson);
    final ordered = <String, double>{
      for (final f in parseTemplateFields(template?.fieldsJson ?? '[]'))
        if (values.containsKey(f)) f: values[f]!,
      ...values,
    };

    final users = {for (final u in await _db.userDao.getAll()) u.id: u.name};
    final notes = [
      for (final n in await _db.garmentNoteDao.getByOrderItem(item.id))
        GarmentNoteEntity(
          id: n.id,
          kind: n.kind,
          issueType: n.issueType,
          body: n.body,
          authorName: users[n.authorId] ?? '',
          createdAt: n.createdAt,
          resolvedAt: n.resolvedAt,
        ),
    ];

    return JobCard(
      orderItemId: item.id,
      orderId: order.id,
      orderNo: order.orderNo,
      barcode: item.barcode,
      garmentEn: template?.nameEn ?? item.garmentTemplateId,
      garmentNe: template?.nameNe ?? item.garmentTemplateId,
      customerName: customer?.name ?? '',
      stage: item.stage,
      quantity: item.quantity,
      unit: parseMeasurementUnit(item.measurementsJson),
      measurements: ordered,
      instructions: splitInstructions(item.notes),
      fabric: (item.fabricDetails?.trim().isEmpty ?? true)
          ? null
          : item.fabricDetails!.trim(),
      notes: notes,
      dueDate: order.deliveryDate,
      trialDate: order.trialDate,
    );
  }

  @override
  Future<void> addNote({
    required String orderItemId,
    required String authorId,
    required String body,
  }) async {
    final text = body.trim();
    if (text.isEmpty) return;
    await _insert(orderItemId, authorId, GarmentNoteKind.note, body: text);
  }

  @override
  Future<void> reportIssue({
    required String orderItemId,
    required String authorId,
    required GarmentIssueType type,
    String? body,
  }) => _insert(
    orderItemId,
    authorId,
    GarmentNoteKind.issue,
    type: type,
    body: (body?.trim().isEmpty ?? true) ? null : body!.trim(),
  );

  /// Writes the note and an audit row in one transaction.
  Future<void> _insert(
    String orderItemId,
    String authorId,
    GarmentNoteKind kind, {
    GarmentIssueType? type,
    String? body,
  }) async {
    final item = await _db.orderItemDao.getById(orderItemId);
    if (item == null) return;
    final order = await _db.orderDao.getById(item.orderId);
    final at = _now();
    await _db.transaction(() async {
      await _db.garmentNoteDao.insertRow(
        GarmentNotesCompanion.insert(
          id: _uuid.v4(),
          orderItemId: orderItemId,
          authorId: authorId,
          kind: kind,
          issueType: Value(type),
          body: Value(body),
          createdAt: at,
        ),
      );
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _uuid.v4(),
          userId: authorId,
          action: kind == GarmentNoteKind.issue
              ? 'item.issue.${type!.name}'
              : 'item.note',
          entityType: 'order_item',
          entityId: orderItemId,
          branchId: Value(order?.branchId),
          deviceId: AppConfig.localDeviceId,
          timestamp: at,
        ),
      );
    });
  }
}
