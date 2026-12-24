import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/enums.dart';
import '../../domain/entities/edit_rights.dart';
import '../../domain/entities/order_activity.dart';
import '../../domain/entities/order_entity.dart';
import '../../domain/entities/measurement_utils.dart';
import '../../domain/entities/order_exceptions.dart';
import '../../domain/entities/order_pricing.dart';
import '../../domain/entities/order_requests.dart';
import '../../domain/entities/stage_timeline.dart';
import '../../domain/repositories/order_repository.dart';
import '../../../notifications/domain/message_template.dart';
import '../../../payments/data/local/receipt_numbers.dart';
import '../../../payments/domain/entities/net_paid.dart';
import 'order_mappers.dart';

/// Drift-backed [OrderRepository] — the only implementation before Phase 09.
class LocalOrderRepository implements OrderRepository {
  LocalOrderRepository(this._db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Uuid _uuid;

  @override
  Future<List<OrderEntity>> getOrders({
    String? branchId,
    OrderFilter filter = const OrderFilter(),
  }) async {
    final rows = branchId == null
        ? await _db.orderDao.getAll()
        : await _db.orderDao.getByBranch(branchId);

    // Garment-type filtering needs the items; only look them up if asked.
    Set<String>? orderIdsWithGarment;
    if (filter.garmentTemplateId != null) {
      final items = await _db.orderItemDao.getAll();
      orderIdsWithGarment = items
          .where((i) => i.garmentTemplateId == filter.garmentTemplateId)
          .map((i) => i.orderId)
          .toSet();
    }

    final search = filter.search?.trim().toLowerCase();
    // Customer names, only needed for free-text search.
    final names = <String, String>{};
    if (search != null && search.isNotEmpty) {
      for (final c in await _db.customerDao.getAll()) {
        names[c.id] = c.name.toLowerCase();
      }
    }
    final overdueDay = filter.overdueAsOf == null
        ? null
        : DateTime(
            filter.overdueAsOf!.year,
            filter.overdueAsOf!.month,
            filter.overdueAsOf!.day,
          );
    final matched = rows.where((o) {
      if (!filter.includeCancelled && o.status == OrderStatus.cancelled) {
        return false;
      }
      if (filter.status != null && o.status != filter.status) return false;
      if (filter.customerId != null && o.customerId != filter.customerId) {
        return false;
      }
      if (orderIdsWithGarment != null && !orderIdsWithGarment.contains(o.id)) {
        return false;
      }
      if (filter.dueFrom != null && o.deliveryDate.isBefore(filter.dueFrom!)) {
        return false;
      }
      if (filter.dueTo != null && o.deliveryDate.isAfter(filter.dueTo!)) {
        return false;
      }
      if (search != null &&
          search.isNotEmpty &&
          !o.orderNo.toLowerCase().contains(search) &&
          !(names[o.customerId]?.contains(search) ?? false)) {
        return false;
      }
      if (overdueDay != null &&
          (o.status == OrderStatus.delivered ||
              o.status == OrderStatus.cancelled ||
              !o.deliveryDate.isBefore(overdueDay))) {
        return false;
      }
      return true;
    }).toList();

    // Newest first.
    matched.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return matched.map((r) => r.toEntity()).toList();
  }

  @override
  Future<OrderWithItems?> getOrderById(String id) async {
    final order = await _db.orderDao.getById(id);
    if (order == null) return null;
    final items = await _db.orderItemDao.getByOrder(id);
    return OrderWithItems(
      order: order.toEntity(),
      items: items.map((i) => i.toEntity()).toList(),
    );
  }

  @override
  Future<OrderWithItems> createOrder(NewOrderRequest request) async {
    if (request.items.isEmpty) throw const EmptyOrderException();

    final vatRate = request.vatRate ?? AppConfig.defaultVatRate;
    final subtotal = orderSubtotal(
      request.items.map((i) => (price: i.price, quantity: i.quantity)),
    );
    final pricing = OrderPricing.compute(
      subtotal: subtotal,
      discount: request.discount,
      vatRate: vatRate,
    );
    final balance = pricing.balanceAfter(request.advanceAmount);

    return _db.transaction(() async {
      final orderNo = await _nextOrderNo();
      final orderNoCore = _digitsOf(orderNo);
      final orderId = _uuid.v4();

      await _db.orderDao.insertRow(
        OrdersCompanion.insert(
          id: orderId,
          orderNo: orderNo,
          customerId: request.customerId,
          branchId: request.branchId,
          orderDate: request.orderDate,
          trialDate: Value(request.trialDate),
          deliveryDate: request.deliveryDate,
          status: OrderStatus.booked,
          subtotal: pricing.subtotal,
          discount: pricing.discount,
          taxAmount: pricing.vatAmount,
          totalAmount: pricing.total,
          advancePaid: request.advanceAmount,
          balanceDue: balance,
          notes: Value(request.notes),
          createdBy: request.createdBy,
          createdAt: request.orderDate,
        ),
      );

      for (var i = 0; i < request.items.length; i++) {
        final item = request.items[i];
        await _db.orderItemDao.insertRow(
          OrderItemsCompanion.insert(
            id: _uuid.v4(),
            orderId: orderId,
            garmentTemplateId: item.garmentTemplateId,
            quantity: item.quantity,
            measurementsJson: item.measurementsJson,
            barcode: '$orderNoCore${(i + 1).toString().padLeft(2, '0')}',
            stage: OrderStatus.booked,
            fabricDetails: Value(item.fabricDetails),
            price: item.price,
            notes: Value(item.notes),
          ),
        );
      }

      if (request.advanceAmount > 0) {
        await _db.paymentDao.insertRow(
          PaymentsCompanion.insert(
            id: _uuid.v4(),
            orderId: orderId,
            amount: request.advanceAmount,
            mode: request.advanceMode ?? PaymentMode.cash,
            type: PaymentType.advance,
            receiptNo: await nextReceiptNo(_db),
            collectedBy: request.createdBy,
            collectedAt: request.orderDate,
          ),
        );
      }

      // Pending WhatsApp confirmation — the real send happens in Phase 09.
      if (request.sendWhatsApp) {
        await _queueConfirmation(orderId, orderNo, request.customerId);
      }

      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _uuid.v4(),
          userId: request.createdBy,
          action: 'order.create',
          entityType: 'order',
          entityId: orderId,
          branchId: Value(request.branchId),
          deviceId: AppConfig.localDeviceId,
          timestamp: request.orderDate,
        ),
      );

      final created = await getOrderById(orderId);
      return created!;
    });
  }

  /// Writes a `scheduled` WhatsApp row rendered from the active order-confirmed template.
  Future<void> _queueConfirmation(
    String orderId,
    String orderNo,
    String customerId,
  ) => _queueMessage(
    orderId: orderId,
    orderNo: orderNo,
    customerId: customerId,
    event: WhatsAppEventType.orderConfirmed,
  );

  /// Stage wording used inside customer messages (template bodies are English).
  static const _stageForCustomer = {
    OrderStatus.booked: 'booked',
    OrderStatus.cutting: 'in cutting',
    OrderStatus.stitching: 'being stitched',
    OrderStatus.trial: 'ready for trial',
    OrderStatus.ready: 'ready for pickup',
    OrderStatus.delivered: 'delivered',
    OrderStatus.cancelled: 'cancelled',
  };

  /// Default bodies when no active template exists for an event.
  static const _fallbackBodies = {
    WhatsAppEventType.orderConfirmed: 'Your order {order_no} is confirmed.',
    WhatsAppEventType.trialReminder:
        'Reminder: trial for order {order_no} on {date}.',
    WhatsAppEventType.readyForPickup: 'Your order {order_no} is ready.',
    WhatsAppEventType.custom:
        'Hi {customer_name}, an update on your order {order_no}: {stage}. — {shop_name}',
  };

  /// Renders the active template for [event] and writes a `scheduled` WhatsApp row.
  Future<void> _queueMessage({
    required String orderId,
    required String orderNo,
    required String customerId,
    required WhatsAppEventType event,
    Map<String, String> extra = const {},
  }) async {
    final templates = await _db.whatsAppTemplateDao.getAll();
    final template = templates
        .where((t) => t.isActive && t.eventType == event)
        .firstOrNull;
    final customer = await _db.customerDao.getById(customerId);
    final shop = (await _db.shopProfileDao.getAll()).firstOrNull;
    final body =
        renderMessageTemplate(template?.bodyEn ?? _fallbackBodies[event]!, {
          'customer_name': customer?.name ?? '',
          'order_no': orderNo,
          'shop_name': shop?.shopName ?? '',
          ...extra,
        });
    await _db.notificationDao.insertRow(
      NotificationsCompanion.insert(
        id: _uuid.v4(),
        orderId: orderId,
        channel: MessageChannel.whatsapp,
        triggerType: event.name,
        templateId: Value(template?.id),
        body: body,
        status: MessageStatus.scheduled,
        retryCount: 0,
      ),
    );
  }

  @override
  Future<List<StatusChangeEntity>> getStatusHistory(String orderId) async {
    final items = await _db.orderItemDao.getByOrder(orderId);
    final rows = [
      for (final i in items)
        ...await _db.orderStatusHistoryDao.getByOrderItem(i.id),
    ]..sort((a, b) => a.changedAt.compareTo(b.changedAt));
    return [
      for (final h in rows)
        StatusChangeEntity(
          id: h.id,
          orderItemId: h.orderItemId,
          fromStatus: h.fromStatus,
          toStatus: h.toStatus,
          changedBy: h.changedBy,
          changedAt: h.changedAt,
          notes: h.notes,
          whatsappTriggered: h.whatsappTriggered,
        ),
    ];
  }

  @override
  Future<OrderWithItems> updateItemMeasurements({
    required String orderItemId,
    required String measurementsJson,
    required String changedBy,
  }) async {
    final item = await _db.orderItemDao.getById(orderItemId);
    if (item == null) throw OrderNotFoundException(orderItemId);
    final order = await _db.orderDao.getById(item.orderId);
    return _db.transaction(() async {
      await _db.orderItemDao.insertRow(
        item.copyWith(measurementsJson: measurementsJson).toCompanion(false),
      );
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _uuid.v4(),
          userId: changedBy,
          action: 'order_item.update_measurements',
          entityType: 'order_item',
          entityId: orderItemId,
          branchId: Value(order?.branchId),
          deviceId: AppConfig.localDeviceId,
          timestamp: DateTime.now(),
        ),
      );
      return (await getOrderById(item.orderId))!;
    });
  }

  /// Audit action → activity kind. Stage moves come from status history instead.
  static ActivityKind _kindOf(String action) => switch (action) {
    'order.create' || 'create' => ActivityKind.create,
    'order.reassign_branch' => ActivityKind.branchMove,
    'order.cancel' => ActivityKind.cancel,
    'order.update' || 'order_item.update_measurements' => ActivityKind.edit,
    _ => ActivityKind.other,
  };

  @override
  Future<OrderActivity> getActivity(String orderId) async {
    final items = await _db.orderItemDao.getByOrder(orderId);
    final itemIds = {for (final i in items) i.id};
    final users = {for (final u in await _db.userDao.getAll()) u.id: u};
    final roles = {for (final r in await _db.roleDao.getAll()) r.id: r.name};
    String nameOf(String id) => users[id]?.name ?? id;
    String roleOf(String id) => roles[users[id]?.roleId] ?? '';

    final history = await getStatusHistory(orderId);
    // Cancelling writes one history row per garment; the order.cancel audit row
    // stands for all of them and carries their shared note.
    final cancelNote = history
        .where((h) => h.toStatus == OrderStatus.cancelled && h.notes != null)
        .map((h) => h.notes)
        .firstOrNull;

    final entries = <ActivityEntry>[
      // Audit rows for the order or its garments. Stage and payment audits are
      // skipped: status history / Payments below carry the same event with detail.
      for (final a in await _db.auditLogDao.getAll())
        if ((a.entityId == orderId || itemIds.contains(a.entityId)) &&
            a.action != 'advance_stage' &&
            a.action != 'payment.collect')
          ActivityEntry(
            kind: _kindOf(a.action),
            action: a.action,
            actorName: nameOf(a.userId),
            actorRole: roleOf(a.userId),
            at: a.timestamp,
            orderItemId: itemIds.contains(a.entityId) ? a.entityId : null,
            branchId: a.branchId,
            note: a.action == 'order.cancel' ? cancelNote : null,
          ),
      for (final h in history)
        if (h.toStatus != OrderStatus.cancelled)
          ActivityEntry(
            kind: ActivityKind.stage,
            action: 'stage',
            actorName: nameOf(h.changedBy),
            actorRole: roleOf(h.changedBy),
            at: h.changedAt,
            orderItemId: h.orderItemId,
            toStage: h.toStatus,
          ),
      for (final p in await _db.paymentDao.getByOrder(orderId))
        ActivityEntry(
          kind: ActivityKind.payment,
          action: 'payment',
          actorName: nameOf(p.collectedBy),
          actorRole: roleOf(p.collectedBy),
          at: p.collectedAt,
          amount: p.amount,
          paymentMode: p.mode,
          paymentType: p.type,
        ),
    ]..sort((a, b) => b.at.compareTo(a.at));

    final messages =
        [
          for (final n in await _db.notificationDao.getByOrder(orderId))
            OrderMessage(
              id: n.id,
              channel: n.channel,
              triggerType: n.triggerType,
              body: n.body,
              status: n.status,
              sentAt: n.sentAt,
            ),
        ]..sort((a, b) {
          // Queued (no sentAt) first, then newest sent.
          if (a.sentAt == null) return b.sentAt == null ? 0 : -1;
          if (b.sentAt == null) return 1;
          return b.sentAt!.compareTo(a.sentAt!);
        });
    return OrderActivity(entries: entries, messages: messages);
  }

  @override
  Future<void> sendCustomerUpdate({
    required String orderId,
    required WhatsAppEventType event,
    required String sentBy,
  }) async {
    final order = await _db.orderDao.getById(orderId);
    if (order == null) throw OrderNotFoundException(orderId);
    final date = order.trialDate ?? order.deliveryDate;
    await _queueMessage(
      orderId: orderId,
      orderNo: order.orderNo,
      customerId: order.customerId,
      event: event,
      extra: {
        'date':
            '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
        'stage': _stageForCustomer[order.status]!,
      },
    );
  }

  @override
  Future<OrderWithItems> updateOrder(UpdateOrderRequest request) async {
    final order = await _db.orderDao.getById(request.orderId);
    if (order == null) throw OrderNotFoundException(request.orderId);
    if (order.status == OrderStatus.delivered) {
      throw OrderAlreadyFinalException(order.orderNo);
    }
    if (order.status == OrderStatus.cancelled) {
      throw const OrderEditRejectedException(OrderEditRejection.cancelled);
    }

    final trial = request.trialDate ?? order.trialDate;
    final delivery = request.deliveryDate ?? order.deliveryDate;
    if (trial != null && _dayOf(trial).isAfter(_dayOf(delivery))) {
      throw const OrderEditRejectedException(OrderEditRejection.invalidDates);
    }

    // Quantity edits: each changed garment must still be editable for this role.
    final items = await _db.orderItemDao.getByOrder(order.id);
    final qty = {for (final i in items) i.id: i.quantity};
    final changes = request.itemQuantities ?? const <String, int>{};
    final isAdmin = await _isAdmin(request.updatedBy);
    for (final e in changes.entries) {
      final item = items.where((i) => i.id == e.key).firstOrNull;
      if (item == null) throw OrderNotFoundException(e.key);
      if (e.value < 1) {
        throw const OrderEditRejectedException(
          OrderEditRejection.invalidQuantity,
        );
      }
      if (e.value != item.quantity &&
          !canEditAtStage(item.stage, isAdmin: isAdmin)) {
        throw const OrderEditRejectedException(OrderEditRejection.itemLocked);
      }
      qty[item.id] = e.value;
    }

    final pricing = OrderPricing.compute(
      subtotal: orderSubtotal(
        items.map((i) => (price: i.price, quantity: qty[i.id]!)),
      ),
      discount: request.discount ?? order.discount,
      vatRate: _rateOf(order),
    );
    // Balance is total minus everything actually paid (advance + collections).
    final paid = await _netPaidOf(order.id);
    if (pricing.total < paid - 0.005) {
      throw const OrderEditRejectedException(OrderEditRejection.belowPaid);
    }

    return _db.transaction(() async {
      for (final item in items) {
        if (qty[item.id] != item.quantity) {
          await _db.orderItemDao.insertRow(
            item.copyWith(quantity: qty[item.id]).toCompanion(false),
          );
        }
      }
      await _db.orderDao.insertRow(
        order
            .copyWith(
              subtotal: pricing.subtotal,
              discount: pricing.discount,
              taxAmount: pricing.vatAmount,
              totalAmount: pricing.total,
              balanceDue: pricing.balanceAfter(paid),
              trialDate: Value(trial),
              deliveryDate: delivery,
              notes: Value(request.notes ?? order.notes),
            )
            .toCompanion(false),
      );
      if (request.updatedBy != null) {
        await _audit(request.updatedBy!, 'order.update', order);
      }
      return (await getOrderById(request.orderId))!;
    });
  }

  @override
  Future<OrderWithItems> cancelOrder({
    required String orderId,
    required CancelledReason reason,
    required String cancelledBy,
    String? note,
    bool refundAdvance = false,
  }) async {
    final order = await _db.orderDao.getById(orderId);
    if (order == null) throw OrderNotFoundException(orderId);
    if (order.status == OrderStatus.delivered) {
      throw OrderAlreadyFinalException(order.orderNo);
    }
    if (order.status == OrderStatus.cancelled) {
      throw const OrderEditRejectedException(
        OrderEditRejection.alreadyCancelled,
      );
    }
    final items = await _db.orderItemDao.getByOrder(orderId);
    // A garment already handed over can't be un-delivered by cancelling.
    if (items.any((i) => i.stage == OrderStatus.delivered)) {
      throw const OrderEditRejectedException(
        OrderEditRejection.hasDeliveredItems,
      );
    }

    final payments = await _db.paymentDao.getByOrder(orderId);
    final paid = netPaid(payments.map((p) => (type: p.type, amount: p.amount)));
    final now = DateTime.now();
    final trimmedNote = (note?.trim().isEmpty ?? true) ? null : note!.trim();

    return _db.transaction(() async {
      // Every garment moves to Cancelled; the audit note rides on its history row.
      for (final item in items) {
        await _db.orderStatusHistoryDao.insertRow(
          OrderStatusHistoriesCompanion.insert(
            id: _uuid.v4(),
            orderItemId: item.id,
            fromStatus: item.stage,
            toStatus: OrderStatus.cancelled,
            changedBy: cancelledBy,
            changedAt: now,
            notes: Value(trimmedNote),
            whatsappTriggered: false,
          ),
        );
        await _db.orderItemDao.insertRow(
          item.copyWith(stage: OrderStatus.cancelled).toCompanion(false),
        );
      }

      // Refunding hands back everything paid, recorded as a `refund` payment.
      // Either way nothing is left to collect on a cancelled order.
      if (refundAdvance && paid > 0) {
        await _db.paymentDao.insertRow(
          PaymentsCompanion.insert(
            id: _uuid.v4(),
            orderId: orderId,
            amount: paid,
            mode: payments.isEmpty ? PaymentMode.cash : payments.first.mode,
            type: PaymentType.refund,
            receiptNo: await nextReceiptNo(_db),
            collectedBy: cancelledBy,
            collectedAt: now,
          ),
        );
      }

      await _db.orderDao.insertRow(
        order
            .copyWith(
              status: OrderStatus.cancelled,
              cancelledReason: Value(reason),
              cancelledBy: Value(cancelledBy),
              refundAdvance: Value(refundAdvance),
              balanceDue: 0,
            )
            .toCompanion(false),
      );
      await _audit(cancelledBy, 'order.cancel', order, at: now);
      return (await getOrderById(orderId))!;
    });
  }

  /// Writes one audit row against [order].
  Future<void> _audit(
    String userId,
    String action,
    Order order, {
    DateTime? at,
  }) => _db.auditLogDao.insertRow(
    AuditLogsCompanion.insert(
      id: _uuid.v4(),
      userId: userId,
      action: action,
      entityType: 'order',
      entityId: order.id,
      branchId: Value(order.branchId),
      deviceId: AppConfig.localDeviceId,
      timestamp: at ?? DateTime.now(),
    ),
  );

  /// Advance + balance payments minus refunds for [orderId].
  Future<double> _netPaidOf(String orderId) async => netPaid(
    (await _db.paymentDao.getByOrder(
      orderId,
    )).map((p) => (type: p.type, amount: p.amount)),
  );

  /// Whether [userId] holds the Admin role (unknown users are treated as not).
  Future<bool> _isAdmin(String? userId) async {
    if (userId == null) return false;
    final user = await _db.userDao.getById(userId);
    if (user == null) return false;
    final role = await _db.roleDao.getById(user.roleId);
    return role?.name == 'Admin';
  }

  static DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  Future<OrderWithItems> updateItemStage({
    required String orderItemId,
    required OrderStatus toStage,
    required String changedBy,
    String? note,
    bool whatsappTriggered = false,
  }) async {
    final item = await _db.orderItemDao.getById(orderItemId);
    if (item == null) throw OrderNotFoundException(orderItemId);

    return _db.transaction(() async {
      await _db.orderStatusHistoryDao.insertRow(
        OrderStatusHistoriesCompanion.insert(
          id: _uuid.v4(),
          orderItemId: orderItemId,
          fromStatus: item.stage,
          toStatus: toStage,
          changedBy: changedBy,
          changedAt: DateTime.now(),
          notes: Value(note),
          whatsappTriggered: whatsappTriggered,
        ),
      );
      await _db.orderItemDao.insertRow(
        item.copyWith(stage: toStage).toCompanion(false),
      );

      // Re-roll-up the parent order's status from all its items.
      final siblings = await _db.orderItemDao.getByOrder(item.orderId);
      final rolled = rollUpOrderStatus(siblings.map((s) => s.stage));
      final order = await _db.orderDao.getById(item.orderId);
      if (order != null && order.status != rolled) {
        await _db.orderDao.insertRow(
          order.copyWith(status: rolled).toCompanion(false),
        );
      }
      return (await getOrderById(item.orderId))!;
    });
  }

  @override
  Future<OrderWithItems> reassignBranch({
    required String orderId,
    required String branchId,
    required String changedBy,
  }) async {
    final order = await _db.orderDao.getById(orderId);
    if (order == null) throw OrderNotFoundException(orderId);
    return _db.transaction(() async {
      await _db.orderDao.insertRow(
        order.copyWith(branchId: branchId).toCompanion(false),
      );
      await _db.auditLogDao.insertRow(
        AuditLogsCompanion.insert(
          id: _uuid.v4(),
          userId: changedBy,
          action: 'order.reassign_branch',
          entityType: 'order',
          entityId: orderId,
          branchId: Value(branchId),
          deviceId: AppConfig.localDeviceId,
          timestamp: DateTime.now(),
        ),
      );
      return (await getOrderById(orderId))!;
    });
  }

  @override
  Future<List<SavedMeasurement>> savedMeasurementsFor(String customerId) async {
    final orders =
        (await _db.orderDao.getAll())
            .where(
              (o) =>
                  o.customerId == customerId &&
                  o.status != OrderStatus.cancelled,
            )
            .toList()
          ..sort((a, b) => b.orderDate.compareTo(a.orderDate));
    final seen = <String, SavedMeasurement>{};
    for (final order in orders) {
      for (final item in await _db.orderItemDao.getByOrder(order.id)) {
        if (seen.containsKey(item.garmentTemplateId)) continue;
        final values = parseMeasurementValues(item.measurementsJson);
        if (values.isEmpty) continue;
        seen[item.garmentTemplateId] = SavedMeasurement(
          templateId: item.garmentTemplateId,
          values: values,
          unit: parseMeasurementUnit(item.measurementsJson),
          orderDate: order.orderDate,
        );
      }
    }
    return seen.values.toList();
  }

  @override
  Future<LastMeasurements?> lastMeasurementsFor({
    required String customerId,
    required String templateId,
  }) async {
    // The customer's orders, most recent first (exclude cancelled).
    final orders =
        (await _db.orderDao.getAll())
            .where((o) => o.customerId == customerId)
            .toList()
          ..sort((a, b) => b.orderDate.compareTo(a.orderDate));
    for (final order in orders) {
      if (order.status == OrderStatus.cancelled) continue;
      final items = await _db.orderItemDao.getByOrder(order.id);
      for (final item in items) {
        if (item.garmentTemplateId != templateId) continue;
        final values = parseMeasurementValues(item.measurementsJson);
        if (values.isNotEmpty) {
          return LastMeasurements(values: values, orderDate: order.orderDate);
        }
      }
    }
    return null;
  }

  // helpers

  /// `max(existing numeric order-no) + 1`, formatted `#TS-####`.
  Future<String> _nextOrderNo() async {
    final orders = await _db.orderDao.getAll();
    var maxNo = AppConfig.orderNoStart - 1;
    for (final o in orders) {
      final n = int.tryParse(_digitsOf(o.orderNo));
      if (n != null && n > maxNo) maxNo = n;
    }
    return '${AppConfig.orderNoPrefix}${maxNo + 1}';
  }

  /// The digit run of an order number (`#TS-1042` → `1042`).
  static String _digitsOf(String orderNo) =>
      orderNo.replaceAll(RegExp(r'[^0-9]'), '');

  /// VAT rate implied by an existing order's stored amounts (so an edit keeps the same rate).
  static double _rateOf(Order order) => effectiveVatRate(
    subtotal: order.subtotal,
    discount: order.discount,
    taxAmount: order.taxAmount,
    fallback: AppConfig.defaultVatRate,
  );
}

OrderStatus rollUpOrderStatus(Iterable<OrderStatus> itemStages) {
  final stages = itemStages.toList();
  if (stages.isEmpty) return OrderStatus.booked;

  final active = stages.where((s) => s != OrderStatus.cancelled).toList();
  if (active.isEmpty) return OrderStatus.cancelled;
  if (active.every((s) => s == OrderStatus.delivered)) {
    return OrderStatus.delivered;
  }

  // Least-advanced active stage (ignoring delivered items that are "done").
  const order = [
    OrderStatus.booked,
    OrderStatus.cutting,
    OrderStatus.stitching,
    OrderStatus.trial,
    OrderStatus.ready,
    OrderStatus.delivered,
  ];
  var min = OrderStatus.delivered;
  for (final s in active) {
    if (order.indexOf(s) < order.indexOf(min)) min = s;
  }
  return min;
}
