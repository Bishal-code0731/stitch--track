import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/database/enums.dart';
import '../../../../core/i18n/locale_provider.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/numerals.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/navy_screen_header.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../payments/domain/entities/net_paid.dart';
import '../../domain/entities/edit_rights.dart';
import '../../domain/entities/order_entity.dart';
import '../../domain/entities/order_exceptions.dart';
import '../../domain/entities/order_pricing.dart';
import '../../domain/entities/order_requests.dart';
import '../providers/order_bundle_provider.dart';
import '../providers/order_detail_providers.dart';
import '../providers/order_providers.dart';
import '../widgets/garment_glyph.dart';
import '../widgets/stage_pill.dart';

const _red = Color(0xFFDC2626);
const _blue = Color(0xFF2563EB);
const _green = Color(0xFF16A34A);

/// Whether an order in this state may still be cancelled.
bool canCancelOrder(OrderEntity order, List<OrderItemEntity> items) =>
    order.status != OrderStatus.delivered &&
    order.status != OrderStatus.cancelled &&
    !items.any((i) => i.stage == OrderStatus.delivered);

/// Edit an order's garment quantities and dates, or cancel it (`Edit Cancel Order (O1)`).
///
/// Pops `true` when something was saved or the order was cancelled. The
/// repository enforces every rule again; this screen only mirrors them.
class EditOrderScreen extends ConsumerStatefulWidget {
  const EditOrderScreen({required this.orderId, super.key});

  final String orderId;

  @override
  ConsumerState<EditOrderScreen> createState() => _EditOrderScreenState();
}

class _EditOrderScreenState extends ConsumerState<EditOrderScreen> {
  // Working copy, filled from the order the first time it loads.
  Map<String, int>? _qty;
  DateTime? _trial;
  late DateTime _delivery;
  bool _busy = false;

  void _init(OrderBundle b) {
    if (_qty != null) return;
    _qty = {for (final i in b.items) i.id: i.quantity};
    _trial = b.order.trialDate;
    _delivery = b.order.deliveryDate;
  }

  String get _userId => ref.read(authSessionProvider).value?.id ?? '';

  /// Leaves the screen; lands on the order when opened by deep link.
  void _close(bool changed) {
    if (context.canPop()) {
      context.pop(changed);
    } else {
      context.go('/orders/${widget.orderId}');
    }
  }

  void _showError(Object e) {
    final key = switch (e) {
      OrderEditRejectedException(:final reason) => 'edit_err_${reason.name}',
      OrderAlreadyFinalException() => 'edit_err_delivered',
      _ => 'edit_err_generic',
    };
    showAppToast(context, key.tr());
  }

  Future<void> _save(OrderBundle b) async {
    final o = b.order;
    final changedQty = {
      for (final i in b.items)
        if (_qty![i.id] != i.quantity) i.id: _qty![i.id]!,
    };
    setState(() => _busy = true);
    try {
      await ref
          .read(orderRepositoryProvider)
          .updateOrder(
            UpdateOrderRequest(
              orderId: o.id,
              itemQuantities: changedQty.isEmpty ? null : changedQty,
              trialDate: _trial,
              deliveryDate: _delivery,
              updatedBy: _userId,
            ),
          );
      invalidateOrder(ref, b.order.id, customerId: b.order.customerId);
      if (!mounted) return;
      showAppToast(context, 'edit_saved'.tr(), success: true);
      _close(true);
    } catch (e) {
      if (mounted) _showError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(OrderBundle b, double paid) async {
    final result = await showModalBottomSheet<_CancelChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CancelSheet(orderNo: b.order.orderNo, paid: paid),
    );
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(orderRepositoryProvider)
          .cancelOrder(
            orderId: b.order.id,
            reason: result.reason,
            cancelledBy: _userId,
            note: result.note,
            refundAdvance: result.refund,
          );
      invalidateOrder(ref, b.order.id, customerId: b.order.customerId);
      if (!mounted) return;
      showAppToast(context, 'edit_cancelled'.tr(), success: true);
      _close(true);
    } catch (e) {
      if (mounted) _showError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDate({required bool trial, required OrderEntity o}) async {
    final initial = trial ? (_trial ?? _delivery) : _delivery;
    final first = o.orderDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(first) ? first : initial,
      firstDate: first,
      lastDate: first.add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() => trial ? _trial = picked : _delivery = picked);
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider).languageCode;
    final locale = localeFromCode(lang);
    final isAdmin = ref.watch(authSessionProvider).value?.isAdmin ?? false;
    final async = ref.watch(orderBundleProvider(widget.orderId));

    return Scaffold(
      backgroundColor: AppColors.background,
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (b) {
          if (b == null) {
            return Column(
              children: [
                NavyScreenHeader(title: 'edit_title'.tr()),
                Expanded(child: Center(child: Text('detail_not_found'.tr()))),
              ],
            );
          }
          _init(b);
          final o = b.order;
          final pricing = OrderPricing.compute(
            subtotal: orderSubtotal(
              b.items.map((i) => (price: i.price, quantity: _qty![i.id]!)),
            ),
            discount: o.discount,
            vatRate: effectiveVatRate(
              subtotal: o.subtotal,
              discount: o.discount,
              taxAmount: o.taxAmount,
              fallback: AppConfig.defaultVatRate,
            ),
          );
          final paid = netPaid(
            b.payments.map((p) => (type: p.type, amount: p.amount)),
          );
          final final_ =
              o.status == OrderStatus.delivered ||
              o.status == OrderStatus.cancelled;
          final datesValid = _trial == null || !_dayAfter(_trial!, _delivery);
          final belowPaid = pricing.total < paid - 0.005;
          final changed =
              b.items.any((i) => _qty![i.id] != i.quantity) ||
              _trial != o.trialDate ||
              _delivery != o.deliveryDate;
          final canSave =
              !final_ && changed && datesValid && !belowPaid && !_busy;
          final inProduction = o.status != OrderStatus.booked;

          return Column(
            children: [
              NavyScreenHeader(
                title: 'edit_title'.tr(),
                subtitle: [
                  o.orderNo,
                  if (b.customer != null) b.customer!.name,
                ].join(' · '),
                onBack: () => _close(false),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  children: [
                    if (final_)
                      _Banner(
                        text: o.status == OrderStatus.cancelled
                            ? 'edit_err_cancelled'.tr()
                            : 'edit_err_delivered'.tr(),
                        danger: true,
                      )
                    else if (inProduction)
                      _Banner(text: 'edit_warn'.tr()),
                    _Label('edit_garments'.tr()),
                    for (final item in b.items) ...[
                      _ItemRow(
                        name: b.garmentName(item, lang),
                        glyph: garmentGlyphFor(
                          b.templates[item.garmentTemplateId]?.nameEn ?? '',
                        ),
                        priceLabel:
                            '${formatMoney(item.price, locale)} ${'edit_each'.tr()}',
                        qty: _qty![item.id]!,
                        locale: locale,
                        lockedAt:
                            !final_ &&
                                canEditAtStage(item.stage, isAdmin: isAdmin)
                            ? null
                            : item.stage,
                        onChanged: (v) => setState(() => _qty![item.id] = v),
                      ),
                      const SizedBox(height: 10),
                    ],
                    const SizedBox(height: 12),
                    _Label('edit_schedule'.tr()),
                    // Two date cards side by side; stacked if the screen is too narrow.
                    LayoutBuilder(
                      builder: (context, c) {
                        final trialCard = _DateCard(
                          label: 'edit_trial'.tr(),
                          value: _trial == null
                              ? 'edit_not_set'.tr()
                              : formatShortDate(_trial!, locale),
                          color: _blue,
                          onTap: final_
                              ? null
                              : () => _pickDate(trial: true, o: o),
                        );
                        final deliveryCard = _DateCard(
                          label: 'edit_delivery'.tr(),
                          value: formatShortDate(_delivery, locale),
                          color: AppColors.amberDark,
                          onTap: final_
                              ? null
                              : () => _pickDate(trial: false, o: o),
                        );
                        if (c.maxWidth < 300) {
                          return Column(
                            children: [
                              trialCard,
                              const SizedBox(height: 10),
                              deliveryCard,
                            ],
                          );
                        }
                        return IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: trialCard),
                              const SizedBox(width: 10),
                              Expanded(child: deliveryCard),
                            ],
                          ),
                        );
                      },
                    ),
                    if (!datesValid) ...[
                      const SizedBox(height: 8),
                      _ErrorText('edit_err_invalidDates'.tr()),
                    ],
                    const SizedBox(height: 18),
                    _TotalCard(
                      total: pricing.total,
                      paid: paid,
                      balance: pricing.balanceAfter(paid),
                      locale: locale,
                    ),
                    if (belowPaid) ...[
                      const SizedBox(height: 8),
                      _ErrorText('edit_err_belowPaid'.tr()),
                    ],
                  ],
                ),
              ),
              _Footer(
                onSave: canSave ? () => _save(b) : null,
                onCancel: canCancelOrder(o, b.items) && !_busy
                    ? () => _cancel(b, paid)
                    : null,
                busy: _busy,
              ),
            ],
          );
        },
      ),
    );
  }

  static bool _dayAfter(DateTime a, DateTime b) => DateTime(
    a.year,
    a.month,
    a.day,
  ).isAfter(DateTime(b.year, b.month, b.day));
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, this.danger = false});

  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final fg = danger ? _red : AppColors.amberDark;
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: danger ? const Color(0xFFFBE9E7) : const Color(0xFFFFF6E6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: danger ? const Color(0xFFF5C2BD) : const Color(0xFFF3E2B8),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.info_outline, size: 17, color: fg),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: fg,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.5,
        color: AppColors.faintText,
      ),
    ),
  );
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: _red,
    ),
  );
}

BoxDecoration _card() => BoxDecoration(
  color: AppColors.surface,
  borderRadius: BorderRadius.circular(14),
  border: Border.all(color: AppColors.hairline),
  boxShadow: const [
    BoxShadow(color: Color(0x0D142850), blurRadius: 2, offset: Offset(0, 1)),
  ],
);

/// One garment with its quantity stepper (locked past the role's edit stage).
class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.name,
    required this.glyph,
    required this.priceLabel,
    required this.qty,
    required this.locale,
    required this.lockedAt,
    required this.onChanged,
  });

  final String name;
  final GarmentKind glyph;
  final String priceLabel;
  final int qty;
  final Locale locale;

  /// Stage the garment is locked at, or null when its quantity can change.
  final OrderStatus? lockedAt;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final locked = lockedAt != null;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _card(),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FA),
              borderRadius: BorderRadius.circular(11),
            ),
            child: GarmentGlyph(kind: glyph, size: 22, color: AppColors.navy),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                Text(
                  priceLabel,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.mutedText,
                  ),
                ),
                if (locked) ...[
                  const SizedBox(height: 4),
                  // Why the stepper is disabled: the garment's current stage.
                  Row(
                    children: [
                      const Icon(
                        Icons.lock_outline,
                        size: 13,
                        color: AppColors.faintText,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: StagePill(status: lockedAt!, compact: true),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          _StepButton(
            icon: Icons.remove,
            filled: false,
            tooltip: 'edit_qty_less'.tr(),
            onTap: !locked && qty > 1 ? () => onChanged(qty - 1) : null,
          ),
          SizedBox(
            width: 30,
            child: Text(
              numerals(qty, locale),
              key: const ValueKey('edit-qty'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
          ),
          _StepButton(
            icon: Icons.add,
            filled: true,
            tooltip: 'edit_qty_more'.tr(),
            onTap: !locked && qty < 99 ? () => onChanged(qty + 1) : null,
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.filled,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final bool filled;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final bg = filled
        ? (enabled ? AppColors.navy : AppColors.hairline)
        : AppColors.surface;
    final fg = filled
        ? AppColors.surface
        : (enabled ? AppColors.navy : AppColors.faintText);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
          child: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: filled
                ? null
                : BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: AppColors.hairline, width: 1.5),
                  ),
            child: Icon(icon, size: 17, color: fg),
          ),
        ),
      ),
    );
  }
}

class _DateCard extends StatelessWidget {
  const _DateCard({
    required this.label,
    required this.value,
    required this.color,
    required this.onTap,
  });

  final String label;
  final String value;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          decoration: _card(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label.toUpperCase(),
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: AppColors.faintText,
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Icon(Icons.calendar_today_outlined, size: 16, color: color),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      value,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Live total, what's been paid, and what would be left to collect.
class _TotalCard extends StatelessWidget {
  const _TotalCard({
    required this.total,
    required this.paid,
    required this.balance,
    required this.locale,
  });

  final double total;
  final double paid;
  final double balance;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    Widget small(String label, String value, Color color) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.mutedText,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: _card(),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'edit_total'.tr(),
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.mutedText,
                  ),
                ),
              ),
              Text(
                formatMoney(total, locale),
                key: const ValueKey('edit-total'),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
          small('edit_paid'.tr(), formatMoney(paid, locale), _green),
          small(
            'edit_new_balance'.tr(),
            formatMoney(balance, locale),
            AppColors.amberDark,
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.onSave,
    required this.onCancel,
    required this.busy,
  });

  final VoidCallback? onSave;
  final VoidCallback? onCancel;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottom),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 54,
            child: FilledButton.icon(
              key: const ValueKey('edit-save'),
              onPressed: onSave,
              icon: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.surface,
                      ),
                    )
                  : const Icon(Icons.save_outlined, size: 20),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'edit_save'.tr(),
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.navy,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              key: const ValueKey('edit-cancel-order'),
              onPressed: onCancel,
              icon: const Icon(Icons.delete_outline, size: 19),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'edit_cancel_order'.tr(),
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: _red,
                side: BorderSide(
                  color: onCancel == null
                      ? AppColors.hairline
                      : _red.withValues(alpha: 0.25),
                  width: 1.5,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What the user picked in the cancel sheet.
class _CancelChoice {
  const _CancelChoice(this.reason, this.note, this.refund);

  final CancelledReason reason;
  final String? note;
  final bool refund;
}

/// "Cancel this order?" — reason chips, audit note, refund-advance toggle.
class _CancelSheet extends StatefulWidget {
  const _CancelSheet({required this.orderNo, required this.paid});

  final String orderNo;
  final double paid;

  @override
  State<_CancelSheet> createState() => _CancelSheetState();
}

class _CancelSheetState extends State<_CancelSheet> {
  CancelledReason _reason = CancelledReason.customerCancelled;
  final _note = TextEditingController();
  bool _refund = true;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = context.locale;
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final safe = MediaQuery.paddingOf(context).bottom;
    final hasPaid = widget.paid > 0;

    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Text(
        t.toUpperCase(),
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: AppColors.faintText,
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: insets),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + safe),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 5,
                  margin: const EdgeInsets.only(top: 4, bottom: 16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD5DBE6),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBE9E7),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.warning_amber_rounded,
                      color: _red,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      'edit_cancel_title'.tr(),
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'edit_cancel_sub'.tr(namedArgs: {'no': widget.orderNo}),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.mutedText,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              label('edit_reason'.tr()),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in CancelledReason.values)
                    _ReasonChip(
                      text: 'edit_reason_${r.name}'.tr(),
                      selected: _reason == r,
                      onTap: () => setState(() => _reason = r),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              label('edit_note'.tr()),
              TextField(
                key: const ValueKey('cancel-note'),
                controller: _note,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  hintText: 'edit_note_hint'.tr(),
                  filled: true,
                  fillColor: AppColors.surface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 11,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: AppColors.hairline,
                      width: 1.5,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: AppColors.navy,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              // Refund toggle only matters when something was actually paid.
              if (hasPaid)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'edit_refund'.tr(),
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                            Text(
                              'edit_refund_sub'.tr(
                                namedArgs: {
                                  'amt': formatMoney(widget.paid, locale),
                                },
                              ),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        key: const ValueKey('cancel-refund'),
                        value: _refund,
                        activeTrackColor: _green,
                        onChanged: (v) => setState(() => _refund = v),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    flex: 10,
                    child: SizedBox(
                      height: 52,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.navy,
                          side: const BorderSide(
                            color: AppColors.hairline,
                            width: 1.5,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'edit_keep'.tr(),
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    flex: 13,
                    child: SizedBox(
                      height: 52,
                      child: FilledButton(
                        key: const ValueKey('cancel-confirm'),
                        onPressed: () => Navigator.of(context).pop(
                          _CancelChoice(
                            _reason,
                            _note.text.trim().isEmpty
                                ? null
                                : _note.text.trim(),
                            hasPaid && _refund,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: _red,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'edit_confirm_cancel'.tr(),
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReasonChip extends StatelessWidget {
  const _ReasonChip({
    required this.text,
    required this.selected,
    required this.onTap,
  });

  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFFBE9E7) : AppColors.surface,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? _red : AppColors.hairline,
          width: 1.5,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: selected ? _red : AppColors.ink,
            ),
          ),
        ),
      ),
    );
  }
}
