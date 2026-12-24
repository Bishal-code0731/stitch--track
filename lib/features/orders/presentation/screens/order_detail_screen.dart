import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/database/enums.dart';
import '../../../../core/i18n/locale_provider.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/numerals.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/document_action_bar.dart';
import '../../../../core/widgets/navy_screen_header.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../branches/domain/entities/branch_entity.dart';
import '../../../branches/presentation/providers/branch_providers.dart';
import '../../domain/entities/customer_update.dart';
import '../../domain/entities/edit_rights.dart';
import '../../../payments/domain/entities/net_paid.dart';
import '../../domain/entities/order_activity.dart';
import '../../domain/entities/measurement_utils.dart';
import '../../domain/entities/order_entity.dart';
import '../../domain/entities/order_requests.dart';
import '../../domain/entities/stage_timeline.dart';
import '../providers/order_bundle_provider.dart';
import '../providers/order_detail_providers.dart';
import '../providers/order_providers.dart';
import '../widgets/measurement_grid.dart';
import '../widgets/reassign_branch_sheet.dart';
import '../widgets/stage_pill.dart';
import 'new_order_measurements_screen.dart' show measurementFieldLabel;

const _waGreen = Color(0xFF25D366);
const _tint = Color(0xFFEEF2FA);

/// Order Detail (built to `Order Detail (Counter).html` / `(Admin).html`):
/// Items, Measurements, Payments, Schedule; Admins also get branch chip, reassign and Activity.
class OrderDetailScreen extends ConsumerStatefulWidget {
  const OrderDetailScreen({required this.orderId, super.key});

  final String orderId;

  @override
  ConsumerState<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

enum _Tab { items, measure, payments, schedule, activity }

class _OrderDetailScreenState extends ConsumerState<OrderDetailScreen> {
  _Tab _tab = _Tab.items;
  bool _busy = false;

  /// Reloads this order and anything listing it.
  void _refresh() => invalidateOrder(ref, widget.orderId);

  String get _userId => ref.read(authSessionProvider).value?.id ?? '';

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider).languageCode;
    final async = ref.watch(orderBundleProvider(widget.orderId));
    final history =
        ref.watch(orderHistoryProvider(widget.orderId)).value ?? const [];
    // Admin variant: branch chip, reassign, Activity tab, edit past Stitching.
    final user = ref.watch(authSessionProvider).value;
    final isAdmin = user?.isAdmin ?? false;
    // Workers reach this via scan "View order"; edit/cancel stays counter/admin-only.
    final canEdit = user?.isProductionWorker != true;
    final branches =
        ref.watch(branchesProvider).value ?? const <BranchEntity>[];
    final tabs = [
      _Tab.items,
      _Tab.measure,
      _Tab.payments,
      _Tab.schedule,
      if (isAdmin) _Tab.activity,
    ];
    final tab = tabs.contains(_tab) ? _tab : _Tab.items;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (b) {
          if (b == null) {
            return Column(
              children: [
                NavyScreenHeader(title: 'detail_title'.tr()),
                Expanded(child: Center(child: Text('detail_not_found'.tr()))),
              ],
            );
          }
          return Column(
            children: [
              NavyScreenHeader(
                title: b.order.orderNo,
                actions: [
                  if ((canEdit && _canEdit(b)) ||
                      _canReassign(isAdmin, branches))
                    HeaderIconButton(
                      icon: Icons.more_horiz,
                      tooltip: 'detail_more'.tr(),
                      onTap: () => _moreActions(b, branches, lang, isAdmin),
                    ),
                ],
                bottom: _Hero(
                  bundle: b,
                  branchName: isAdmin ? b.branch?.name(lang) : null,
                  onCall: () => _call(b),
                  onCustomer: () =>
                      context.push(Routes.customerProfile(b.order.customerId)),
                  onWhatsApp: () => _sendUpdate(b, reminder: false),
                ),
              ),
              _Tabs(
                tabs: tabs,
                tab: tab,
                onTap: (t) => setState(() => _tab = t),
              ),
              if (b.order.status == OrderStatus.cancelled)
                _CancelledBanner(order: b.order),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    _refresh();
                    await ref.read(orderBundleProvider(widget.orderId).future);
                  },
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    children: [
                      switch (tab) {
                        _Tab.items => _ItemsTab(
                          bundle: b,
                          history: history,
                          lang: lang,
                        ),
                        _Tab.measure => _MeasureTab(
                          bundle: b,
                          lang: lang,
                          isAdmin: isAdmin,
                          onEdit: (item) => _editMeasurements(b, item, lang),
                        ),
                        _Tab.payments => _PaymentsTab(
                          bundle: b,
                          lang: lang,
                          onCollect: () async {
                            final collected = await context.push<bool>(
                              Routes.collectBalance(b.order.id),
                            );
                            if (collected ?? false) _refresh();
                          },
                        ),
                        _Tab.schedule => _ScheduleTab(
                          order: b.order,
                          lang: lang,
                          onReschedule: () => _reschedule(b.order),
                          onRemind: () => _sendUpdate(b, reminder: true),
                        ),
                        _Tab.activity => _ActivityTab(bundle: b, lang: lang),
                      },
                    ],
                  ),
                ),
              ),
              DocumentActionBar(
                busy: _busy,
                actions: [
                  DocumentAction(
                    icon: Icons.print_outlined,
                    label: 'detail_invoice'.tr(),
                    onTap: () => context.push(Routes.invoice(b.order.id)),
                  ),
                  DocumentAction(
                    icon: Icons.qr_code_2,
                    label: 'detail_labels'.tr(),
                    onTap: () => context.push(Routes.labels(b.order.id)),
                  ),
                  DocumentAction(
                    icon: Icons.chat_outlined,
                    label: 'detail_send_update'.tr(),
                    style: DocumentActionStyle.primary,
                    onTap: () => _sendUpdate(b, reminder: false),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  static bool _canEdit(OrderBundle b) =>
      b.order.status != OrderStatus.delivered &&
      b.order.status != OrderStatus.cancelled;

  static bool _canReassign(bool isAdmin, List<BranchEntity> branches) =>
      isAdmin && branches.where((x) => x.isActive).length > 1;

  /// The header ⋯ menu: Edit / cancel order, and (Admin) move to another branch.
  Future<void> _moreActions(
    OrderBundle b,
    List<BranchEntity> branches,
    String lang,
    bool isAdmin,
  ) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_canEdit(b))
                ListTile(
                  leading: const Icon(
                    Icons.edit_outlined,
                    color: AppColors.navy,
                  ),
                  title: Text('detail_edit_order'.tr()),
                  subtitle: Text('detail_edit_sub'.tr()),
                  onTap: () => Navigator.of(ctx).pop('edit'),
                ),
              if (_canReassign(isAdmin, branches))
                ListTile(
                  leading: const Icon(
                    Icons.storefront_outlined,
                    color: AppColors.navy,
                  ),
                  title: Text('orders_reassign'.tr()),
                  onTap: () => Navigator.of(ctx).pop('reassign'),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'reassign') return _reassign(b, branches, lang);
    // The edit screen refreshes this order's data itself when it saves.
    await context.push<bool>(Routes.editOrder(b.order.id));
  }

  Future<void> _reassign(
    OrderBundle b,
    List<BranchEntity> branches,
    String lang,
  ) async {
    final picked = await showReassignBranchSheet(
      context,
      orderNo: b.order.orderNo,
      currentBranchId: b.order.branchId,
      branches: branches,
      lang: lang,
    );
    if (picked == null) return;
    await ref
        .read(orderRepositoryProvider)
        .reassignBranch(
          orderId: b.order.id,
          branchId: picked.id,
          changedBy: _userId,
        );
    _refresh();
    if (mounted) {
      showAppToast(
        context,
        'orders_moved'.tr(
          namedArgs: {'id': b.order.orderNo, 'br': picked.name(lang)},
        ),
        success: true,
      );
    }
  }

  Future<void> _call(OrderBundle b) async {
    final phone = b.customer?.phonePrimary;
    if (phone == null || phone.isEmpty) return;
    final ok = await launchUrl(Uri(scheme: 'tel', path: phone));
    if (!ok && mounted) showAppToast(context, phone);
  }

  /// Queues a WhatsApp message (sent for real from Phase 09).
  Future<void> _sendUpdate(OrderBundle b, {required bool reminder}) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(orderRepositoryProvider)
          .sendCustomerUpdate(
            orderId: b.order.id,
            event: reminder
                ? reminderEventFor(b.order)
                : updateEventFor(b.order),
            sentBy: _userId,
          );
      if (mounted) {
        showAppToast(
          context,
          'detail_update_sent'.tr(namedArgs: {'name': b.customer?.name ?? ''}),
          success: true,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reschedule(OrderEntity o) async {
    final result = await showModalBottomSheet<(DateTime?, DateTime)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => _RescheduleSheet(order: o),
    );
    if (result == null) return;
    try {
      await ref
          .read(orderRepositoryProvider)
          .updateOrder(
            UpdateOrderRequest(
              orderId: o.id,
              trialDate: result.$1,
              deliveryDate: result.$2,
              updatedBy: _userId,
            ),
          );
      _refresh();
      if (mounted) {
        showAppToast(context, 'detail_rescheduled'.tr(), success: true);
      }
    } catch (_) {
      if (mounted) showAppToast(context, 'detail_save_failed'.tr());
    }
  }

  Future<void> _editMeasurements(
    OrderBundle b,
    OrderItemEntity item,
    String lang,
  ) async {
    final template = b.templates[item.garmentTemplateId];
    final values = parseMeasurementValues(item.measurementsJson);
    final fields = <String>{
      ...parseTemplateFields(template?.fieldsJson ?? '[]'),
      ...values.keys,
    }.toList();
    final edited = await showModalBottomSheet<Map<String, double>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => _MeasureEditSheet(
        title: b.garmentName(item, lang),
        fields: fields,
        values: values,
        unit: parseMeasurementUnit(item.measurementsJson),
      ),
    );
    if (edited == null) return;
    await ref
        .read(orderRepositoryProvider)
        .updateItemMeasurements(
          orderItemId: item.id,
          measurementsJson: encodeMeasurements(
            edited,
            parseMeasurementUnit(item.measurementsJson),
          ),
          changedBy: _userId,
        );
    _refresh();
    if (mounted) {
      showAppToast(context, 'detail_measure_saved'.tr(), success: true);
    }
  }
}

/// Customer hero under the header: avatar, name, order stage, call + WhatsApp.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.bundle,
    required this.onCall,
    required this.onWhatsApp,
    required this.onCustomer,
    this.branchName,
  });

  /// Opens the customer's profile (tap on avatar/name).
  final VoidCallback onCustomer;

  final OrderBundle bundle;
  final VoidCallback onCall;
  final VoidCallback onWhatsApp;

  /// Admin only: the order's branch, shown next to the stage.
  final String? branchName;

  @override
  Widget build(BuildContext context) {
    final name = bundle.customer?.name ?? '';
    final initials = name
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p.characters.first.toUpperCase())
        .join();
    Widget btn(IconData icon, VoidCallback onTap, {Color? bg}) => Material(
      color: bg ?? Colors.white.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: bg == null
                ? Border.all(color: Colors.white.withValues(alpha: 0.25))
                : null,
          ),
          child: Icon(icon, size: 20, color: Colors.white),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Row(
        children: [
          GestureDetector(
            onTap: onCustomer,
            child: CircleAvatar(
              radius: 23,
              backgroundColor: Colors.white.withValues(alpha: 0.16),
              child: Text(
                initials,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onCustomer,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StagePill(status: bundle.order.status, compact: true),
                      if (branchName != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.storefront_outlined,
                                size: 13,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 5),
                              // Shrinks with an ellipsis on narrow screens instead of overflowing.
                              Flexible(
                                child: Text(
                                  branchName!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          btn(Icons.call_outlined, onCall),
          const SizedBox(width: 8),
          btn(Icons.chat_outlined, onWhatsApp, bg: _waGreen),
        ],
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.tabs, required this.tab, required this.onTap});

  final List<_Tab> tabs;
  final _Tab tab;
  final ValueChanged<_Tab> onTap;

  static const _icons = {
    _Tab.items: Icons.sell_outlined,
    _Tab.measure: Icons.straighten,
    _Tab.payments: Icons.payments_outlined,
    _Tab.schedule: Icons.event_outlined,
    _Tab.activity: Icons.history,
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.hairline)),
      ),
      child: Row(
        children: [
          for (final t in tabs)
            Expanded(
              child: InkWell(
                onTap: () => onTap(t),
                child: Container(
                  height: 52,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: t == tab ? AppColors.navy : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _icons[t],
                        size: 18,
                        color: t == tab ? AppColors.navy : AppColors.faintText,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'detail_tab_${t.name}'.tr(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: t == tab
                              ? AppColors.navy
                              : AppColors.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// White rounded card used throughout the tabs.
class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = 14});

  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.hairline),
    ),
    child: child,
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
        color: AppColors.faintText,
      ),
    ),
  );
}

class _ItemsTab extends StatefulWidget {
  const _ItemsTab({
    required this.bundle,
    required this.history,
    required this.lang,
  });

  final OrderBundle bundle;
  final List<StatusChangeEntity> history;
  final String lang;

  @override
  State<_ItemsTab> createState() => _ItemsTabState();
}

class _ItemsTabState extends State<_ItemsTab> {
  /// Garment whose timeline is shown (each garment moves independently).
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    final b = widget.bundle;
    final locale = localeFromCode(widget.lang);
    final items = b.items;
    final sel = items.isEmpty
        ? null
        : items[_selected.clamp(0, items.length - 1)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sel != null)
          _Card(
            padding: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SectionTitle('detail_stage'.tr()),
                if (items.length > 1) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < items.length; i++)
                        ChoiceChip(
                          label: Text(b.garmentName(items[i], widget.lang)),
                          selected: items[i] == sel,
                          onSelected: (_) => setState(() => _selected = i),
                          selectedColor: _tint,
                          labelStyle: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: items[i] == sel
                                ? AppColors.navy
                                : AppColors.mutedText,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                StageTimeline(
                  steps: buildStageTimeline(
                    currentStage: sel.stage,
                    history: widget.history
                        .where((h) => h.orderItemId == sel.id)
                        .toList(),
                    orderDate: b.order.orderDate,
                    trialDate: b.order.trialDate,
                    deliveryDate: b.order.deliveryDate,
                  ),
                  locale: locale,
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        _SectionTitle(
          '${'detail_garments'.tr()} · ${numerals(items.length, locale)}',
        ),
        for (final item in items) ...[
          _Card(
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _tint,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.sell_outlined,
                        size: 22,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            b.garmentName(item, widget.lang),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          if ((item.fabricDetails ?? '').isNotEmpty ||
                              item.quantity > 1)
                            Text(
                              [
                                if (item.quantity > 1)
                                  '× ${numerals(item.quantity, locale)}',
                                if ((item.fabricDetails ?? '').isNotEmpty)
                                  item.fabricDetails!,
                              ].join(' · '),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: AppColors.mutedText,
                              ),
                            ),
                        ],
                      ),
                    ),
                    StagePill(status: item.stage, compact: true),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1, color: AppColors.hairline),
                const SizedBox(height: 11),
                Row(
                  children: [
                    const Icon(
                      Icons.qr_code_scanner,
                      size: 16,
                      color: AppColors.navy,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      item.barcode,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.mutedText,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      formatMoney(item.price * item.quantity, locale),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// Vertical stage timeline (done = green check, current = blue ring, pending = grey).
class StageTimeline extends StatelessWidget {
  const StageTimeline({required this.steps, required this.locale, super.key});

  final List<TimelineStep> steps;
  final Locale locale;

  static const _blue = Color(0xFF2563EB);
  static const _green = Color(0xFF16A34A);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  children: [
                    _dot(steps[i].state),
                    if (i < steps.length - 1)
                      Expanded(
                        child: Container(
                          width: 2,
                          margin: const EdgeInsets.only(top: 2),
                          constraints: const BoxConstraints(minHeight: 22),
                          color: steps[i].state == TimelineState.done
                              ? _green
                              : const Color(0xFFE2E7F0),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: 3,
                      bottom: i < steps.length - 1 ? 16 : 0,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                steps[i].stage.labelKey.tr(),
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: switch (steps[i].state) {
                                    TimelineState.current => FontWeight.w800,
                                    TimelineState.done => FontWeight.w700,
                                    TimelineState.pending => FontWeight.w600,
                                  },
                                  color: steps[i].state == TimelineState.pending
                                      ? AppColors.faintText
                                      : AppColors.ink,
                                ),
                              ),
                              if (steps[i].state == TimelineState.current)
                                Text(
                                  'detail_current'.tr(),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: _blue,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (steps[i].date != null)
                          Text(
                            formatShortDate(
                              steps[i].date!,
                              locale,
                            ).split(' ').take(2).join(' '),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: steps[i].state == TimelineState.pending
                                  ? AppColors.faintText
                                  : AppColors.mutedText,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _dot(TimelineState s) {
    final on = s == TimelineState.current;
    final done = s == TimelineState.done;
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done
            ? _green
            : on
            ? _blue
            : AppColors.surface,
        border: done || on
            ? null
            : Border.all(color: const Color(0xFFD5DBE6), width: 2),
        boxShadow: on
            ? [BoxShadow(color: _blue.withValues(alpha: 0.13), spreadRadius: 4)]
            : null,
      ),
      child: done
          ? const Icon(Icons.check, size: 16, color: Colors.white)
          : on
          ? Center(
              child: Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
              ),
            )
          : null,
    );
  }
}

class _MeasureTab extends StatelessWidget {
  const _MeasureTab({
    required this.bundle,
    required this.lang,
    required this.isAdmin,
    required this.onEdit,
  });

  final OrderBundle bundle;
  final String lang;
  final bool isAdmin;
  final ValueChanged<OrderItemEntity> onEdit;

  @override
  Widget build(BuildContext context) {
    final locale = localeFromCode(lang);
    return Column(
      children: [
        for (final item in bundle.items) ...[
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: _tint,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.straighten,
                        size: 19,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        bundle.garmentName(item, lang),
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    if (canEditAtStage(item.stage, isAdmin: isAdmin))
                      OutlinedButton.icon(
                        onPressed: () => onEdit(item),
                        icon: const Icon(Icons.edit_outlined, size: 15),
                        label: Text('detail_edit'.tr()),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.navy,
                          side: const BorderSide(color: AppColors.hairline),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          visualDensity: VisualDensity.compact,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                MeasurementGrid(
                  values: parseMeasurementValues(item.measurementsJson),
                  unit: parseMeasurementUnit(item.measurementsJson),
                  locale: locale,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}

String _fmt(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

class _PaymentsTab extends StatelessWidget {
  const _PaymentsTab({
    required this.bundle,
    required this.lang,
    required this.onCollect,
  });

  final OrderBundle bundle;
  final String lang;
  final VoidCallback onCollect;

  static const _green = Color(0xFF16A34A);
  static const _amberDk = Color(0xFFB45309);

  @override
  Widget build(BuildContext context) {
    final locale = localeFromCode(lang);
    final o = bundle.order;
    // From the payment rows so refunds on a cancelled order are netted out.
    final paid = netPaid(
      bundle.payments.map((p) => (type: p.type, amount: p.amount)),
    );
    Widget line(String label, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.mutedText,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: color ?? AppColors.ink,
            ),
          ),
        ],
      ),
    );
    Widget payRow({
      required String title,
      required String sub,
      required double amount,
      bool due = false,
      bool refund = false,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: due ? const Color(0xFFFFF6E6) : const Color(0xFFE2F4E9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.payments_outlined,
              size: 19,
              color: due ? _amberDk : _green,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: due ? _amberDk : AppColors.ink,
                  ),
                ),
                Text(
                  sub,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.mutedText,
                  ),
                ),
              ],
            ),
          ),
          Text(
            refund
                ? '− ${formatMoney(amount, locale)}'
                : formatMoney(amount, locale),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: refund
                  ? StatusColors.overdue.color
                  : (due ? _amberDk : AppColors.ink),
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Card(
          padding: 16,
          child: Column(
            children: [
              line('detail_total'.tr(), formatMoney(o.totalAmount, locale)),
              line(
                'detail_paid'.tr(),
                formatMoney(paid, locale),
                color: _green,
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF6E6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'detail_balance'.tr(),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: _amberDk,
                        ),
                      ),
                    ),
                    Text(
                      formatMoney(o.balanceDue, locale),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: _amberDk,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _SectionTitle('detail_history'.tr()),
        _Card(
          padding: 6,
          child: Column(
            children: [
              if (bundle.payments.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'detail_no_payments'.tr(),
                    style: const TextStyle(color: AppColors.faintText),
                  ),
                ),
              for (final p in bundle.payments)
                payRow(
                  title:
                      '${'detail_pay_${p.type.name}'.tr()} — ${'review_${p.mode.name}'.tr()}',
                  sub:
                      '${formatShortDate(p.collectedAt, locale)} · ${p.receiptNo}',
                  amount: p.amount,
                  refund: p.type == PaymentType.refund,
                ),
              if (o.balanceDue > 0) ...[
                const Divider(height: 1, color: AppColors.hairline),
                payRow(
                  title: 'detail_balance'.tr(),
                  sub:
                      '${'detail_delivery'.tr()} · ${formatShortDate(o.deliveryDate, locale)}',
                  amount: o.balanceDue,
                  due: true,
                ),
              ],
            ],
          ),
        ),
        if (o.balanceDue > 0 && o.status != OrderStatus.cancelled) ...[
          const SizedBox(height: 14),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: onCollect,
              icon: const Icon(Icons.payments_outlined, size: 20),
              label: Text(
                '${'detail_collect'.tr()} · ${formatMoney(o.balanceDue, locale)}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: _green,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// "Today" / "in N days" / "N days ago" relative to today.
String _relativeDay(DateTime d, Locale locale) {
  final now = DateTime.now();
  final diff = DateTime(
    d.year,
    d.month,
    d.day,
  ).difference(DateTime(now.year, now.month, now.day)).inDays;
  if (diff == 0) return 'detail_today'.tr();
  final n = numerals(diff.abs(), locale);
  return diff > 0
      ? 'detail_in_days'.tr(namedArgs: {'n': n})
      : 'detail_days_ago'.tr(namedArgs: {'n': n});
}

class _ScheduleTab extends StatelessWidget {
  const _ScheduleTab({
    required this.order,
    required this.lang,
    required this.onReschedule,
    required this.onRemind,
  });

  final OrderEntity order;
  final String lang;
  final VoidCallback onReschedule;
  final VoidCallback onRemind;

  @override
  Widget build(BuildContext context) {
    final locale = localeFromCode(lang);
    final finished =
        order.status == OrderStatus.delivered ||
        order.status == OrderStatus.cancelled;
    Widget row(
      IconData icon,
      String label,
      DateTime date,
      Color tint,
      Color c, {
      bool note = true,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _Card(
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 21, color: c),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.mutedText,
                    ),
                  ),
                  Text(
                    formatShortDate(date, locale),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
            if (note && !finished) _dayNote(date, tint, c, locale),
          ],
        ),
      ),
    );
    return _buildRows(row, finished);
  }

  /// Relative-day pill; red "Nd overdue" once the date has passed.
  Widget _dayNote(DateTime date, Color tint, Color c, Locale locale) {
    final today = DateTime.now();
    final late = DateTime(
      date.year,
      date.month,
      date.day,
    ).difference(DateTime(today.year, today.month, today.day)).inDays;
    final overdue = late < 0;
    if (overdue) {
      tint = StatusColors.overdue.chipBackground;
      c = StatusColors.overdue.chipText;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        overdue
            ? 'orders_days_overdue'.tr(
                namedArgs: {'n': numerals(-late, locale)},
              )
            : _relativeDay(date, locale),
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c),
      ),
    );
  }

  Widget _buildRows(
    Widget Function(
      IconData icon,
      String label,
      DateTime date,
      Color tint,
      Color c, {
      bool note,
    })
    row,
    bool finished,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (order.trialDate != null)
          row(
            Icons.straighten,
            'detail_trial'.tr(),
            order.trialDate!,
            const Color(0xFFEAF0FB),
            const Color(0xFF2563EB),
          ),
        row(
          Icons.local_shipping_outlined,
          'detail_delivery'.tr(),
          order.deliveryDate,
          const Color(0xFFFFF4DC),
          const Color(0xFFB45309),
        ),
        row(
          Icons.event_outlined,
          'detail_booked_on'.tr(),
          order.orderDate,
          const Color(0xFFEEF1F6),
          AppColors.mutedText,
          note: false,
        ),
        if (!finished)
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: OutlinedButton.icon(
                    onPressed: onReschedule,
                    icon: const Icon(Icons.edit_calendar_outlined, size: 18),
                    // Scales down to fit so the whole label stays readable.
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('detail_reschedule'.tr(), maxLines: 1),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.navy,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      side: const BorderSide(
                        color: AppColors.hairline,
                        width: 1.5,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: onRemind,
                    icon: const Icon(Icons.chat_outlined, size: 18),
                    // Scales down to fit so the whole label stays readable.
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('detail_remind'.tr(), maxLines: 1),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: _waGreen,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Bottom sheet: pick new trial/delivery dates. Pops `(trial, delivery)`.
class _RescheduleSheet extends StatefulWidget {
  const _RescheduleSheet({required this.order});

  final OrderEntity order;

  @override
  State<_RescheduleSheet> createState() => _RescheduleSheetState();
}

class _RescheduleSheetState extends State<_RescheduleSheet> {
  late DateTime? _trial = widget.order.trialDate;
  late DateTime _delivery = widget.order.deliveryDate;

  Future<DateTime?> _pick(DateTime initial) {
    final first = widget.order.orderDate;
    return showDatePicker(
      context: context,
      initialDate: initial.isBefore(first) ? first : initial,
      firstDate: first,
      lastDate: first.add(const Duration(days: 365)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = context.locale;
    final valid = _trial == null || !_trial!.isAfter(_delivery);
    Widget field(String label, DateTime? value, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
            suffixIcon: const Icon(Icons.event_outlined),
          ),
          child: Text(value == null ? '—' : formatShortDate(value, locale)),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        18,
        18,
        18 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'detail_reschedule'.tr(),
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 16),
          field('detail_trial'.tr(), _trial, () async {
            final d = await _pick(_trial ?? _delivery);
            if (d != null) setState(() => _trial = d);
          }),
          field('detail_delivery'.tr(), _delivery, () async {
            final d = await _pick(_delivery);
            if (d != null) setState(() => _delivery = d);
          }),
          if (!valid)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'detail_trial_after_delivery'.tr(),
                style: TextStyle(color: StatusColors.overdue.color),
              ),
            ),
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: valid
                  ? () => Navigator.of(context).pop((_trial, _delivery))
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.navy,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text('detail_save'.tr()),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet editing one garment's measurements. Pops the new value map.
class _MeasureEditSheet extends StatefulWidget {
  const _MeasureEditSheet({
    required this.title,
    required this.fields,
    required this.values,
    required this.unit,
  });

  final String title;
  final List<String> fields;
  final Map<String, double> values;
  final GarmentUnit unit;

  @override
  State<_MeasureEditSheet> createState() => _MeasureEditSheetState();
}

class _MeasureEditSheetState extends State<_MeasureEditSheet> {
  late final Map<String, TextEditingController> _c = {
    for (final f in widget.fields)
      f: TextEditingController(
        text: widget.values[f] == null ? '' : _fmt(widget.values[f]!),
      ),
  };

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unit =
        (widget.unit == GarmentUnit.inch
                ? 'measure_in_abbr'
                : 'measure_cm_abbr')
            .tr();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        18,
        18,
        18 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (_, c) => Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final f in widget.fields)
                    SizedBox(
                      width: (c.maxWidth - 10) / 2,
                      child: TextField(
                        key: ValueKey('measure-$f'),
                        controller: _c[f],
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                        ],
                        decoration: InputDecoration(
                          labelText: measurementFieldLabel(f),
                          suffixText: unit,
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: () {
                  final out = <String, double>{};
                  _c.forEach((k, c) {
                    final v = double.tryParse(c.text.trim());
                    if (v != null && v > 0) out[k] = v;
                  });
                  Navigator.of(context).pop(out);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.navy,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text('detail_save'.tr()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Localised role label for an actor's role name.
String _roleLabel(String role) => switch (role) {
  'Admin' => 'act_role_admin'.tr(),
  'Counter' => 'act_role_counter'.tr(),
  'Production Worker' => 'act_role_worker'.tr(),
  _ => role,
};

/// Admin Activity tab: audit trail (merged feed) + WhatsApp history.
class _ActivityTab extends ConsumerWidget {
  const _ActivityTab({required this.bundle, required this.lang});

  final OrderBundle bundle;
  final String lang;

  static const _blue = Color(0xFF2563EB);
  static const _green = Color(0xFF16A34A);
  static const _amberDk = Color(0xFFB45309);

  String _garment(String? itemId) {
    final item = bundle.items.where((i) => i.id == itemId).firstOrNull;
    return item == null ? '' : bundle.garmentName(item, lang);
  }

  String _describe(
    ActivityEntry e,
    Locale locale,
    List<BranchEntity> branches,
  ) {
    String branch(String? id) =>
        branches.where((b) => b.id == id).firstOrNull?.name(lang) ?? '';
    return switch (e.kind) {
      ActivityKind.create => 'act_created'.tr(
        namedArgs: {'br': branch(e.branchId ?? bundle.order.branchId)},
      ),
      ActivityKind.stage => 'act_stage'.tr(
        namedArgs: {
          'g': _garment(e.orderItemId),
          'st': (e.toStage ?? OrderStatus.booked).labelKey.tr(),
        },
      ),
      ActivityKind.edit =>
        e.orderItemId != null
            ? 'act_measure'.tr(namedArgs: {'g': _garment(e.orderItemId)})
            : 'act_updated'.tr(),
      ActivityKind.payment when e.paymentType == PaymentType.refund =>
        'act_refund'.tr(
          namedArgs: {
            'amt': formatMoney(e.amount ?? 0, locale),
            'mode': 'review_${(e.paymentMode ?? PaymentMode.cash).name}'.tr(),
          },
        ),
      ActivityKind.payment => 'act_payment'.tr(
        namedArgs: {
          'type': 'act_pay_${(e.paymentType ?? PaymentType.balance).name}'.tr(),
          'amt': formatMoney(e.amount ?? 0, locale),
          'mode': 'review_${(e.paymentMode ?? PaymentMode.cash).name}'.tr(),
        },
      ),
      ActivityKind.branchMove => 'act_moved'.tr(
        namedArgs: {'br': branch(e.branchId)},
      ),
      ActivityKind.cancel => 'act_cancelled'.tr(),
      ActivityKind.other => e.action,
    };
  }

  String _when(DateTime t, Locale locale) {
    final date = formatShortDate(t, locale).split(' ').take(2).join(' ');
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '$date · ${numerals('$hh:$mm', locale)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = localeFromCode(lang);
    final branches =
        ref.watch(branchesProvider).value ?? const <BranchEntity>[];
    final async = ref.watch(orderActivityProvider(bundle.order.id));
    final activity = async.value;
    if (activity == null) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final entries = activity.entries;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle('act_audit'.tr()),
        _Card(
          padding: 14,
          child: entries.isEmpty
              ? Text(
                  'act_none'.tr(),
                  style: const TextStyle(color: AppColors.faintText),
                )
              : Column(
                  children: [
                    for (var i = 0; i < entries.length; i++)
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Column(
                              children: [
                                _kindIcon(entries[i].kind),
                                if (i < entries.length - 1)
                                  Expanded(
                                    child: Container(
                                      width: 2,
                                      margin: const EdgeInsets.only(top: 4),
                                      color: const Color(0xFFE2E7F0),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(width: 13),
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  top: 2,
                                  bottom: i < entries.length - 1 ? 14 : 0,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _describe(entries[i], locale, branches),
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.ink,
                                        height: 1.3,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      [
                                        entries[i].actorRole.isEmpty
                                            ? entries[i].actorName
                                            : '${entries[i].actorName} (${_roleLabel(entries[i].actorRole)})',
                                        _when(entries[i].at, locale),
                                      ].join('  ·  '),
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.mutedText,
                                      ),
                                    ),
                                    // The note recorded with the event (e.g. why it was cancelled).
                                    if (entries[i].note != null) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        '"${entries[i].note!}"',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontStyle: FontStyle.italic,
                                          fontWeight: FontWeight.w500,
                                          color: AppColors.ink,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const Icon(Icons.chat_outlined, size: 16, color: _waGreen),
            const SizedBox(width: 7),
            Expanded(child: _SectionTitle('act_messages'.tr())),
          ],
        ),
        if (activity.messages.isEmpty)
          _Card(
            child: Text(
              'act_no_messages'.tr(),
              style: const TextStyle(color: AppColors.faintText),
            ),
          ),
        for (final m in activity.messages) ...[
          // Uniform hairline border + a separate green stripe (Flutter can't
          // round a border whose sides differ in colour).
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.hairline),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(width: 3, color: _waGreen),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 13, 15, 13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            m.body,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: AppColors.ink,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 9),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  m.sentAt == null
                                      ? 'act_msg_queued_sub'.tr()
                                      : _when(m.sentAt!, locale),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.mutedText,
                                  ),
                                ),
                              ),
                              _MessageStatus(status: m.status),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _kindIcon(ActivityKind k) {
    final (IconData icon, Color fg, Color bg) = switch (k) {
      ActivityKind.stage => (
        Icons.qr_code_scanner,
        _blue,
        const Color(0xFFE4EDFC),
      ),
      ActivityKind.edit => (
        Icons.edit_outlined,
        _amberDk,
        const Color(0xFFFFF4DC),
      ),
      ActivityKind.payment => (
        Icons.payments_outlined,
        _green,
        const Color(0xFFE2F4E9),
      ),
      ActivityKind.create => (Icons.add, AppColors.navy, _tint),
      ActivityKind.branchMove => (Icons.swap_horiz, AppColors.navy, _tint),
      ActivityKind.cancel => (
        Icons.close,
        StatusColors.overdue.chipText,
        StatusColors.overdue.chipBackground,
      ),
      ActivityKind.other => (
        Icons.history,
        AppColors.mutedText,
        const Color(0xFFEEF1F6),
      ),
    };
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Icon(icon, size: 17, color: fg),
    );
  }
}

class _MessageStatus extends StatelessWidget {
  const _MessageStatus({required this.status});

  final MessageStatus status;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color c) = switch (status) {
      MessageStatus.scheduled => (Icons.schedule, AppColors.mutedText),
      MessageStatus.delivered => (Icons.done_all, _waGreen),
      MessageStatus.read => (Icons.done_all, const Color(0xFF2563EB)),
      MessageStatus.failed => (Icons.error_outline, StatusColors.overdue.color),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: c),
        const SizedBox(width: 4),
        Text(
          'act_msg_${status.name}'.tr(),
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c),
        ),
      ],
    );
  }
}

/// Red strip under the tabs on a cancelled order: reason + what happened to the money.
class _CancelledBanner extends StatelessWidget {
  const _CancelledBanner({required this.order});

  final OrderEntity order;

  @override
  Widget build(BuildContext context) {
    final parts = [
      'detail_cancelled'.tr(),
      if (order.cancelledReason != null)
        'edit_reason_${order.cancelledReason!.name}'.tr(),
      if (order.advancePaid > 0 || order.refundAdvance == true)
        (order.refundAdvance ?? false)
            ? 'detail_refunded'.tr()
            : 'detail_kept'.tr(),
    ];
    return Container(
      width: double.infinity,
      color: const Color(0xFFFBE9E7),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          const Icon(Icons.block, size: 16, color: Color(0xFFDC2626)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              parts.join(' · '),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Color(0xFFDC2626),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
