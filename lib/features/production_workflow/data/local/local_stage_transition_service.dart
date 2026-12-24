import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/enums.dart';
import '../../../notifications/data/local/whatsapp_outbox.dart';
import '../../../orders/data/local/local_order_repository.dart'
    show rollUpOrderStatus;
import '../../../orders/data/local/stage_writer.dart';
import '../../../orders/domain/entities/order_exceptions.dart';
import '../../domain/services/stage_transition_service.dart';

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
    await writeItemStage(
      _db,
      item: item,
      to: toStage,
      changedBy: changedBy,
      at: DateTime.now(),
      note: trimmed,
      whatsappTriggered: notifyCustomer,
      uuid: _uuid,
    );

    final siblings = await _db.orderItemDao.getByOrder(order.id);
    final rolled = rollUpOrderStatus(siblings.map((s) => s.stage));
    if (order.status != rolled) {
      await _db.orderDao.insertRow(
        order.copyWith(status: rolled).toCompanion(false),
      );
    }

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
}
