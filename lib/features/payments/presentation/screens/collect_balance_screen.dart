import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/database/enums.dart';
import '../../../../core/i18n/locale_provider.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/services/document_export_service.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/numerals.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/navy_screen_header.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../orders/presentation/providers/order_bundle_provider.dart';
import '../../../orders/presentation/providers/order_detail_providers.dart';
import '../../domain/entities/collect_payment.dart';
import '../providers/payment_providers.dart';

const _green = Color(0xFF16A34A);
const _amberDk = Color(0xFFB45309);
const _waGreen = Color(0xFF25D366);

/// Colour + icon per payment mode (mockup MODES).
const _modeStyle = <PaymentMode, (Color, IconData)>{
  PaymentMode.cash: (_green, Icons.payments_outlined),
  PaymentMode.upi: (Color(0xFF4F46E5), Icons.qr_code_2),
  PaymentMode.card: (Color(0xFF2563EB), Icons.credit_card),
  PaymentMode.bank: (Color(0xFF0F766E), Icons.account_balance_outlined),
};

/// Collect Balance (built to `Collect Balance (O3).html`): summary, full/partial
/// amount, payment mode, then the receipt with print / WhatsApp share.
class CollectBalanceScreen extends ConsumerStatefulWidget {
  const CollectBalanceScreen({required this.orderId, super.key});

  final String orderId;

  @override
  ConsumerState<CollectBalanceScreen> createState() =>
      _CollectBalanceScreenState();
}

class _CollectBalanceScreenState extends ConsumerState<CollectBalanceScreen> {
  final _amount = TextEditingController();
  final _receiptKey = GlobalKey();
  PaymentMode _mode = PaymentMode.cash;
  bool _prefilled = false;
  bool _busy = false;
  CollectPaymentResult? _result;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  double get _entered => double.tryParse(_amount.text.trim()) ?? 0;

  Future<void> _collect(double due) async {
    final amount = _entered;
    if (amount <= 0 || amount > due + 0.001 || _busy) return;
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(paymentRepositoryProvider)
          .collectBalance(
            CollectPaymentRequest(
              orderId: widget.orderId,
              amount: amount,
              mode: _mode,
              collectedBy: ref.read(authSessionProvider).value?.id ?? '',
            ),
          );
      invalidateOrder(
        ref,
        widget.orderId,
        customerId: ref
            .read(orderBundleProvider(widget.orderId))
            .value
            ?.order
            .customerId,
      );
      if (mounted) setState(() => _result = result);
    } on PaymentRejectedException catch (e) {
      if (mounted) showAppToast(context, 'collect_err_${e.reason.name}'.tr());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Rasterises the receipt card to a PDF and hands it to [send].
  Future<void> _export(
    Future<void> Function(DocumentExportService, Uint8List, String) send,
    String doneMessage,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final service = ref.read(documentExportServiceProvider);
      final boundary =
          _receiptKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final png = await service.capturePng(boundary);
      final pdf = await service.pdfFromPng(
        png,
        widthPx: boundary.size.width.round(),
        heightPx: boundary.size.height.round(),
        pageWidthMm: 80, // thermal receipt roll
      );
      await send(service, pdf, '${_result!.payment.receiptNo}.pdf');
      if (mounted) showAppToast(context, doneMessage, success: true);
    } catch (_) {
      if (mounted) showAppToast(context, 'doc_export_failed'.tr());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider).languageCode;
    final locale = localeFromCode(lang);
    final async = ref.watch(orderBundleProvider(widget.orderId));
    final b = async.value;
    if (b == null) {
      return Scaffold(
        body: Column(
          children: [
            NavyScreenHeader(title: 'collect_title'.tr()),
            Expanded(
              child: Center(
                child: async.isLoading
                    ? const CircularProgressIndicator()
                    : Text('detail_not_found'.tr()),
              ),
            ),
          ],
        ),
      );
    }
    final result = _result;
    if (result != null) {
      return _ReceiptView(
        result: result,
        bundle: b,
        locale: locale,
        repaintKey: _receiptKey,
        busy: _busy,
        onPrint: () => _export(
          (s, pdf, n) => s.printPdf(pdf, n),
          'doc_sent_to_printer'.tr(),
        ),
        onShare: () => _export(
          (s, pdf, n) => s.sharePdf(
            pdf,
            n,
            text: 'collect_share_text'.tr(
              namedArgs: {
                'no': result.payment.receiptNo,
                'order': result.orderNo,
              },
            ),
          ),
          'collect_shared'.tr(),
        ),
        // Opened by deep link there's nothing to pop: land on the order instead.
        onDone: () => context.canPop()
            ? context.pop(true)
            : context.go(Routes.orderDetail(widget.orderId)),
      );
    }

    final o = b.order;
    final due = o.balanceDue;
    if (!_prefilled) {
      _prefilled = true;
      _amount.text = _plain(due);
    }
    final entered = _entered;
    final tooMuch = entered > due + 0.001;
    final valid = entered > 0 && !tooMuch && due > 0;
    final remaining = (due - entered).clamp(0, due);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          NavyScreenHeader(
            title: 'collect_title'.tr(),
            subtitle: '${o.orderNo} · ${b.customer?.name ?? ''}',
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
              children: [
                // Summary: total − paid so far = balance due
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Column(
                    children: [
                      _Line(
                        'detail_total'.tr(),
                        formatMoney(o.totalAmount, locale),
                      ),
                      _Line(
                        'detail_paid'.tr(),
                        '− ${formatMoney(o.totalAmount - due, locale)}',
                        color: _green,
                      ),
                      const SizedBox(height: 10),
                      const Divider(height: 1, color: AppColors.hairline),
                      const SizedBox(height: 12),
                      Row(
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
                            formatMoney(due, locale),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: _amberDk,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _Label('collect_amount'.tr()),
                Container(
                  height: 64,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: tooMuch
                          ? StatusColors.overdue.color
                          : AppColors.navy,
                      width: 2,
                    ),
                  ),
                  child: Row(
                    children: [
                      Text(
                        lang == 'ne' ? 'रू' : 'Rs',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: AppColors.mutedText,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('collect-amount'),
                          controller: _amount,
                          onChanged: (_) => setState(() {}),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'^\d*\.?\d{0,2}'),
                            ),
                          ],
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                          ),
                          decoration: const InputDecoration(
                            isCollapsed: true,
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                      ActionChip(
                        label: Text('collect_full'.tr()),
                        onPressed: () =>
                            setState(() => _amount.text = _plain(due)),
                        backgroundColor: const Color(0xFFEEF2FA),
                        side: BorderSide(
                          color: AppColors.navy.withValues(alpha: 0.2),
                        ),
                        labelStyle: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                        shape: const StadiumBorder(),
                      ),
                    ],
                  ),
                ),
                if (tooMuch)
                  _Hint(
                    'collect_err_exceedsBalance'.tr(),
                    StatusColors.overdue.color,
                  )
                else if (entered > 0 && remaining > 0)
                  _Hint(
                    '${'collect_remaining'.tr()}: ${formatMoney(remaining, locale)}',
                    _amberDk,
                  ),
                const SizedBox(height: 22),
                _Label('collect_mode'.tr()),
                LayoutBuilder(
                  builder: (_, c) => Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final m in PaymentMode.values)
                        SizedBox(
                          width: (c.maxWidth - 10) / 2,
                          child: _ModeTile(
                            mode: m,
                            selected: m == _mode,
                            onTap: () => setState(() => _mode = m),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              12 + MediaQuery.paddingOf(context).bottom,
            ),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.hairline)),
            ),
            child: SizedBox(
              height: 56,
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('collect-submit'),
                onPressed: valid && !_busy ? () => _collect(due) : null,
                icon: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.payments_outlined, size: 20),
                label: Text(
                  '${'collect_submit'.tr()} ${formatMoney(valid ? entered : 0, locale)}',
                  style: const TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  disabledBackgroundColor: const Color(0xFFAEB6C4),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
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
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9, left: 2),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.5,
        color: AppColors.faintText,
      ),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, left: 2),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    ),
  );
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final PaymentMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (c, icon) = _modeStyle[mode]!;
    return Material(
      color: selected ? c.withValues(alpha: 0.07) : AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? c : AppColors.hairline,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: selected ? c : c.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 20, color: selected ? Colors.white : c),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  'review_${mode.name}'.tr(),
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              if (selected) Icon(Icons.check, size: 19, color: c),
            ],
          ),
        ),
      ),
    );
  }
}

/// Post-collection screen: status, receipt card (exported as PDF), actions.
class _ReceiptView extends StatelessWidget {
  const _ReceiptView({
    required this.result,
    required this.bundle,
    required this.locale,
    required this.repaintKey,
    required this.busy,
    required this.onPrint,
    required this.onShare,
    required this.onDone,
  });

  final CollectPaymentResult result;
  final OrderBundle bundle;
  final Locale locale;
  final GlobalKey repaintKey;
  final bool busy;
  final VoidCallback onPrint;
  final VoidCallback onShare;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final p = result.payment;
    final full = result.cleared;
    final (modeColor, modeIcon) = _modeStyle[p.mode]!;
    final t = p.collectedAt;
    final time =
        '${formatShortDate(t, locale)} · ${numerals('${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}', locale)}';
    Widget row(String label, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.mutedText,
              ),
            ),
          ),
          value,
        ],
      ),
    );
    Text val(String s, {Color? color}) => Text(
      s,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: color ?? AppColors.ink,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 32, 20, 12),
                child: Column(
                  children: [
                    Container(
                      width: 92,
                      height: 92,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: full
                            ? const Color(0xFFE2F4E9)
                            : const Color(0xFFFFF4DC),
                      ),
                      child: Icon(
                        full ? Icons.check_rounded : Icons.timelapse,
                        size: 48,
                        color: full ? _green : _amberDk,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      formatMoney(p.amount, locale),
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    Text(
                      (full ? 'collect_received' : 'collect_partial').tr(),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: full ? _green : _amberDk,
                      ),
                    ),
                    Text(
                      time,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.mutedText,
                      ),
                    ),
                    const SizedBox(height: 24),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 340),
                      child: RepaintBoundary(
                        key: repaintKey,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppColors.hairline),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Shop line so the exported PDF stands on its own.
                              if (bundle.shop != null) ...[
                                Text(
                                  bundle.shop!.shopName,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.navy,
                                  ),
                                ),
                                Text(
                                  [
                                    bundle.branch?.name(locale.languageCode),
                                    time,
                                  ].whereType<String>().join(' · '),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.mutedText,
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],
                              row(
                                'collect_receipt'.tr(),
                                val('#${p.receiptNo}'),
                              ),
                              row('collect_order'.tr(), val(result.orderNo)),
                              if (bundle.customer != null)
                                row(
                                  'review_customer'.tr(),
                                  val(bundle.customer!.name),
                                ),
                              row(
                                'collect_paid_via'.tr(),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(modeIcon, size: 15, color: modeColor),
                                    const SizedBox(width: 6),
                                    val(
                                      'review_${p.mode.name}'.tr(),
                                      color: modeColor,
                                    ),
                                  ],
                                ),
                              ),
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: Divider(
                                  height: 1,
                                  color: AppColors.hairline,
                                ),
                              ),
                              row(
                                'detail_balance'.tr(),
                                val(formatMoney(result.balanceBefore, locale)),
                              ),
                              row(
                                'collect_submit'.tr(),
                                val(
                                  '− ${formatMoney(p.amount, locale)}',
                                  color: _green,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Divider(
                                height: 1,
                                color: AppColors.hairline,
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'collect_remaining'.tr(),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.ink,
                                      ),
                                    ),
                                  ),
                                  if (full)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE2F4E9),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.check,
                                            size: 14,
                                            color: _green,
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            'collect_cleared'.tr(),
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: _green,
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else
                                    Text(
                                      formatMoney(result.balanceAfter, locale),
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: _amberDk,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 50,
                          child: OutlinedButton.icon(
                            onPressed: busy ? null : onPrint,
                            icon: const Icon(Icons.print_outlined, size: 19),
                            // Scales down to fit so the whole label stays readable.
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('collect_print'.tr(), maxLines: 1),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.navy,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              side: const BorderSide(
                                color: AppColors.hairline,
                                width: 1.5,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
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
                            onPressed: busy ? null : onShare,
                            icon: const Icon(Icons.chat_outlined, size: 19),
                            // Scales down to fit so the whole label stays readable.
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('collect_send'.tr(), maxLines: 1),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: _waGreen,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 52,
                    width: double.infinity,
                    child: FilledButton(
                      key: const ValueKey('collect-done'),
                      onPressed: onDone,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.navy,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        'collect_done'.tr(),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
