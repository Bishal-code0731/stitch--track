import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../../../../core/config/app_config.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/enums.dart';
import '../../../notifications/data/local/whatsapp_outbox.dart';
import '../../../orders/data/local/local_order_repository.dart'
    show rollUpOrderStatus;
import '../../../orders/data/local/stage_writer.dart';
import '../../../orders/domain/entities/measurement_utils.dart';
import '../../../orders/domain/entities/order_exceptions.dart';
import '../../domain/services/stage_transition_service.dart';
import 'assignment_tracker.dart';

/// Drift-backed [StageTransitionService].
class LocalStageTransitionService implements StageTransitionService {
  LocalStageTransitionService(this._db, {Uuid? uuid})
    : _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Uuid _uuid;

  /// Loads the garment and its order, and checks the move is a legal step.
  Future<(OrderItem, Order)> _load(String orderItemId, OrderStatus to) async {
    final item = await _db.orderItemDao.getById(orderItemId);
    if (item == null) throw OrderNotFoundException(orderItemId);
    final order = await _db.orderDao.getById(item.orderId);
    if (order == null) throw OrderNotFoundException(item.orderId);
    if (!isAllowedStageTransition(item.stage, to)) {
      throw InvalidStageTransitionException(
        '${item.barcode}: ${item.stage.name} → ${to.name} is not allowed.',
      );
    }
    return (item, order);
  }

  Future<RenderedMessage> _render(Order order, OrderStatus to, String lang) =>
      renderWhatsApp(
        _db,
        event: stageChangeEvent(to),
        orderNo: order.orderNo,
        customerId: order.customerId,
        lang: lang,
        extra: {
          'date': messageDate(
            to == OrderStatus.trial
                ? order.trialDate ?? order.deliveryDate
                : order.deliveryDate,
          ),
          'stage': customerStageWording(to, lang),
        },
      );

  @override
  Future<StageChangePreview> preview({
    required String orderItemId,
    required OrderStatus toStage,
  }) async {
    final (item, order) = await _load(orderItemId, toStage);
    final customer = await _db.customerDao.getById(order.customerId);
    final template = await _db.garmentTemplateDao.getById(
      item.garmentTemplateId,
    );
    return StageChangePreview(
      orderItemId: item.id,
      orderNo: order.orderNo,
      garmentEn: template?.nameEn ?? item.garmentTemplateId,
      garmentNe: template?.nameNe ?? item.garmentTemplateId,
      customerName: customer?.name ?? '',
      customerPhone: customer?.phonePrimary ?? '',
      from: item.stage,
      to: toStage,
      messageEn: (await _render(order, toStage, 'en')).body,
      messageNe: (await _render(order, toStage, 'ne')).body,
    );
  }

  /// Re-derives the order's status from all its garments.
  Future<void> _rollUp(Order order) async {
    final siblings = await _db.orderItemDao.getByOrder(order.id);
    final rolled = rollUpOrderStatus(siblings.map((s) => s.stage));
    if (order.status != rolled) {
      await _db.orderDao.insertRow(
        order.copyWith(status: rolled).toCompanion(false),
      );
    }
  }

  @override
  Future<StageChangeResult> changeStage({
    required String orderItemId,
    required OrderStatus toStage,
    required String changedBy,
    String? note,
    bool notifyCustomer = false,
    String lang = 'en',
  }) => _db.transaction(() async {
    // Re-checked inside the transaction so a stale preview can't skip a stage.
    final (item, order) = await _load(orderItemId, toStage);
    final trimmed = (note?.trim().isEmpty ?? true) ? null : note!.trim();
    final now = DateTime.now();
    await writeItemStage(
      _db,
      item: item,
      to: toStage,
      changedBy: changedBy,
      at: now,
      note: trimmed,
      whatsappTriggered: notifyCustomer,
      uuid: _uuid,
    );
    await trackAssignments(
      _db,
      item: item,
      from: item.stage,
      to: toStage,
      changedBy: changedBy,
      at: now,
      uuid: _uuid,
    );

    await _rollUp(order);

    if (notifyCustomer) {
      await queueWhatsApp(
        _db,
        orderId: order.id,
        event: stageChangeEvent(toStage),
        message: await _render(order, toStage, lang),
        uuid: _uuid,
      );
    }
    return StageChangeResult(
      from: item.stage,
      to: toStage,
      notified: notifyCustomer,
    );
  });

  @override
  Future<StageChangeResult> recordTrialOutcome({
    required String orderItemId,
    required TrialOutcome outcome,
    required String changedBy,
    Map<String, double>? measurements,
    String? notes,
    DateTime? newTrialDate,
    DateTime? deliveryDate,
    bool notifyCustomer = true,
    String lang = 'en',
  }) {
    final alter = outcome == TrialOutcome.needsAlteration;
    if (alter && newTrialDate == null) {
      throw ArgumentError.notNull('newTrialDate');
    }
    final to = trialOutcomeStage(outcome);
    return _db.transaction(() async {
      final item = await _db.orderItemDao.getById(orderItemId);
      if (item == null) throw OrderNotFoundException(orderItemId);
      var order = await _db.orderDao.getById(item.orderId);
      if (order == null) throw OrderNotFoundException(item.orderId);
      // Only a garment at its fitting has an outcome.
      if (item.stage != OrderStatus.trial) {
        throw InvalidStageTransitionException(
          '${item.barcode}: trial outcome needs Trial, not ${item.stage.name}.',
        );
      }
      final now = DateTime.now();

      // Corrected measurements: only write (and audit) a real change.
      var current = item;
      if (measurements != null) {
        final before = parseMeasurementValues(item.measurementsJson);
        final after = {...before, ...measurements};
        final changed = after.entries.any((e) => before[e.key] != e.value);
        if (changed) {
          current = item.copyWith(
            measurementsJson: encodeMeasurements(
              after,
              parseMeasurementUnit(item.measurementsJson),
            ),
          );
          await _db.orderItemDao.insertRow(current.toCompanion(false));
          await _db.auditLogDao.insertRow(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              userId: changedBy,
              action: 'order_item.update_measurements',
              entityType: 'order_item',
              entityId: item.id,
              branchId: Value(order.branchId),
              deviceId: AppConfig.localDeviceId,
              timestamp: now,
            ),
          );
        }
      }

      // The new fitting (alteration) or a revised delivery date (fit OK).
      final dated = alter
          ? order.copyWith(trialDate: Value(newTrialDate))
          : deliveryDate == null
          ? order
          : order.copyWith(deliveryDate: deliveryDate);
      if (dated != order) {
        await _db.orderDao.insertRow(dated.toCompanion(false));
        order = dated;
      }

      final trimmed = (notes?.trim().isEmpty ?? true) ? null : notes!.trim();
      await writeItemStage(
        _db,
        item: current,
        to: to,
        changedBy: changedBy,
        at: now,
        note: trimmed,
        whatsappTriggered: notifyCustomer,
        uuid: _uuid,
      );
      await trackAssignments(
        _db,
        item: current,
        from: OrderStatus.trial,
        to: to,
        changedBy: changedBy,
        at: now,
        uuid: _uuid,
      );
      await _rollUp(order);

      if (notifyCustomer) {
        // Alteration → remind about the new trial; fit OK → ready for pickup.
        final event = alter
            ? WhatsAppEventType.trialReminder
            : WhatsAppEventType.readyForPickup;
        await queueWhatsApp(
          _db,
          orderId: order.id,
          event: event,
          message: await renderWhatsApp(
            _db,
            event: event,
            orderNo: order.orderNo,
            customerId: order.customerId,
            lang: lang,
            extra: {
              'date': messageDate(alter ? newTrialDate! : order.deliveryDate),
              'stage': customerStageWording(
                alter ? OrderStatus.trial : to,
                lang,
              ),
            },
          ),
          uuid: _uuid,
        );
      }
      return StageChangeResult(
        from: OrderStatus.trial,
        to: to,
        notified: notifyCustomer,
      );
    });
  }
}
