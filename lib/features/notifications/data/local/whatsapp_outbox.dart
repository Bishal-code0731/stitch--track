import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/enums.dart';
import '../../domain/message_template.dart';

/// A customer message ready to queue: the rendered text and the template it came from.
typedef RenderedMessage = ({String? templateId, String body});

/// Stage wording used inside customer messages.
const _stageForCustomer = {
  'en': {
    OrderStatus.booked: 'booked',
    OrderStatus.cutting: 'in cutting',
    OrderStatus.stitching: 'being stitched',
    OrderStatus.trial: 'ready for trial',
    OrderStatus.ready: 'ready for pickup',
    OrderStatus.delivered: 'delivered',
    OrderStatus.cancelled: 'cancelled',
  },
  'ne': {
    OrderStatus.booked: 'बुक भएको',
    OrderStatus.cutting: 'कटाइमा',
    OrderStatus.stitching: 'सिलाइ हुँदै',
    OrderStatus.trial: 'ट्रायलका लागि तयार',
    OrderStatus.ready: 'लिन तयार',
    OrderStatus.delivered: 'डेलिभर भयो',
    OrderStatus.cancelled: 'रद्द भयो',
  },
};

String customerStageWording(OrderStatus stage, String lang) =>
    (_stageForCustomer[lang] ?? _stageForCustomer['en']!)[stage]!;

/// Default bodies when no active template exists for an event.
const _fallbackBodies = {
  'en': {
    WhatsAppEventType.orderConfirmed: 'Your order {order_no} is confirmed.',
    WhatsAppEventType.trialReminder:
        'Reminder: trial for order {order_no} on {date}.',
    WhatsAppEventType.readyForPickup: 'Your order {order_no} is ready.',
    WhatsAppEventType.custom:
        'Hi {customer_name}, an update on your order {order_no}: {stage}. — {shop_name}',
  },
  'ne': {
    WhatsAppEventType.orderConfirmed: 'तपाईंको अर्डर {order_no} पुष्टि भयो।',
    WhatsAppEventType.trialReminder:
        'सम्झना: अर्डर {order_no} को ट्रायल {date} मा।',
    WhatsAppEventType.readyForPickup: 'तपाईंको अर्डर {order_no} तयार छ।',
    WhatsAppEventType.custom:
        'नमस्ते {customer_name}, तपाईंको अर्डर {order_no}: {stage}। — {shop_name}',
  },
};

/// `yyyy-mm-dd`, the date form used in message bodies.
String messageDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Renders the active template for [event] in [lang] (`en`/`ne`) for an order's customer.
Future<RenderedMessage> renderWhatsApp(
  AppDatabase db, {
  required WhatsAppEventType event,
  required String orderNo,
  required String customerId,
  String lang = 'en',
  Map<String, String> extra = const {},
}) async {
  final template = (await db.whatsAppTemplateDao.getAll())
      .where((t) => t.isActive && t.eventType == event)
      .firstOrNull;
  final customer = await db.customerDao.getById(customerId);
  final shop = (await db.shopProfileDao.getAll()).firstOrNull;
  final ne = lang == 'ne';
  final body =
      (ne ? template?.bodyNe : template?.bodyEn) ??
      (_fallbackBodies[ne ? 'ne' : 'en']!)[event]!;
  return (
    templateId: template?.id,
    body: renderMessageTemplate(body, {
      'customer_name': customer?.name ?? '',
      'order_no': orderNo,
      'shop_name': shop?.shopName ?? '',
      ...extra,
    }),
  );
}

/// Writes a `scheduled` WhatsApp row; Phase 09's sender delivers it.
Future<void> queueWhatsApp(
  AppDatabase db, {
  required String orderId,
  required WhatsAppEventType event,
  required RenderedMessage message,
  Uuid uuid = const Uuid(),
}) => db.notificationDao.insertRow(
  NotificationsCompanion.insert(
    id: uuid.v4(),
    orderId: orderId,
    channel: MessageChannel.whatsapp,
    triggerType: event.name,
    templateId: Value(message.templateId),
    body: message.body,
    status: MessageStatus.scheduled,
    retryCount: 0,
  ),
);
