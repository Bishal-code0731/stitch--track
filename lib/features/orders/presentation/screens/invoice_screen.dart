import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/i18n/locale_provider.dart';
import '../../../../core/services/document_export_service.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/amount_in_words.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/numerals.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/document_action_bar.dart';
import '../../../../core/widgets/navy_screen_header.dart';
import '../../../../core/widgets/state_screen.dart';
import '../../domain/entities/order_entity.dart';
import '../providers/order_bundle_provider.dart';

/// VAT invoice preview for one order (built to `Invoice Preview.html`).
class InvoiceScreen extends ConsumerStatefulWidget {
  const InvoiceScreen({required this.orderId, super.key});

  final String orderId;

  @override
  ConsumerState<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends ConsumerState<InvoiceScreen> {
  final _paperKey = GlobalKey();
  bool _busy = false;

  /// Rasterises the paper and hands the PDF to [send].
  Future<void> _export(
    OrderBundle bundle,
    Future<void> Function(DocumentExportService, Uint8List, String) send,
    String doneMessage,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final service = ref.read(documentExportServiceProvider);
      final boundary =
          _paperKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final png = await service.capturePng(boundary);
      final pdf = await service.pdfFromPng(
        png,
        widthPx: boundary.size.width.round(),
        heightPx: boundary.size.height.round(),
      );
      await send(service, pdf, '${bundle.invoiceNo}.pdf');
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
    final bundleAsync = ref.watch(orderBundleProvider(widget.orderId));
    final bundle = bundleAsync.value;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          children: [
            NavyScreenHeader(
              title: 'invoice_title'.tr(),
              subtitle: bundle == null
                  ? null
                  : '${bundle.invoiceNo} · ${bundle.order.orderNo}',
            ),
            Expanded(
              child: bundleAsync.isLoading && bundle == null
                  ? const Center(child: CircularProgressIndicator())
                  : bundle == null
                  ? StateScreen.error(
                      onRetry: () {
                        ref.invalidate(orderBundleProvider(widget.orderId));
                      },
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                      child: RepaintBoundary(
                        key: _paperKey,
                        child: InvoicePaper(bundle: bundle, lang: lang),
                      ),
                    ),
            ),
            if (bundle != null)
              DocumentActionBar(
                busy: _busy,
                actions: [
                  DocumentAction(
                    icon: Icons.print_outlined,
                    label: 'doc_print'.tr(),
                    onTap: () => _export(
                      bundle,
                      (s, pdf, name) => s.printPdf(pdf, name),
                      'doc_sent_to_printer'.tr(),
                    ),
                  ),
                  DocumentAction(
                    icon: Icons.chat_bubble_outline,
                    label: 'WhatsApp',
                    style: DocumentActionStyle.whatsapp,
                    onTap: () => _export(
                      bundle,
                      (s, pdf, name) => s.sharePdf(
                        pdf,
                        name,
                        text: 'invoice_share_text'.tr(
                          namedArgs: {'no': bundle.invoiceNo},
                        ),
                      ),
                      'invoice_shared'.tr(),
                    ),
                  ),
                  DocumentAction(
                    icon: Icons.picture_as_pdf_outlined,
                    label: 'doc_save_pdf'.tr(),
                    style: DocumentActionStyle.primary,
                    onTap: () => _export(
                      bundle,
                      (s, pdf, name) => s.savePdf(pdf, name),
                      'doc_pdf_saved'.tr(namedArgs: {'name': bundle.invoiceNo}),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// The printable invoice "paper" — also what gets rasterised into the PDF.
class InvoicePaper extends StatelessWidget {
  const InvoicePaper({required this.bundle, required this.lang, super.key});

  final OrderBundle bundle;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final locale = localeFromCode(lang);
    final o = bundle.order;
    final shop = bundle.shop;
    final paid = o.totalAmount - o.balanceDue;
    final stamp = o.balanceDue <= 0.005
        ? 'invoice_stamp_paid'.tr()
        : paid > 0
        ? 'invoice_stamp_partial'.tr()
        : null;
    // Amount without the currency symbol (table cells).
    String amt(num v) => formatMoney(v, locale).split(' ').last;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x24142850),
            blurRadius: 30,
            offset: Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Brand header
              Container(
                color: AppColors.navy,
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.surface.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: SvgPicture.asset(
                        'assets/branding/logo.svg',
                        width: 28,
                        height: 28,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shop?.shopName ?? 'StitchTrack',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: AppColors.surface,
                            ),
                          ),
                          if (bundle.branch != null)
                            Text(
                              bundle.branch!.name(lang),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: AppColors.surface.withValues(alpha: 0.7),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(height: 4, color: AppColors.amber),

              // Meta row
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _meta(
                            bundle.branch?.address(lang) ?? shop?.address ?? '',
                          ),
                          _meta(shop?.invoiceContact ?? ''),
                          _meta(
                            '${'invoice_pan'.tr()}: ${numerals(shop?.vatNumber ?? '', locale)}',
                            bold: true,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF2FA),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            'invoice_tax_invoice'.tr(),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1,
                              color: AppColors.navy,
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        _labelled('invoice_no'.tr(), bundle.invoiceNo),
                        _labelled(
                          'invoice_date'.tr(),
                          formatShortDate(o.orderDate, locale),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Bill to
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                child: Container(
                  padding: const EdgeInsets.only(top: 12),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: AppColors.hairline)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'invoice_bill_to'.tr().toUpperCase(),
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: AppColors.faintText,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        bundle.customer?.name ?? '—',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      Text(
                        bundle.customer?.phonePrimary ?? '',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Line items
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF4F6FA),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: _row(
                        'invoice_sn'.tr(),
                        'invoice_item'.tr(),
                        'invoice_qty'.tr(),
                        'invoice_rate'.tr(),
                        'invoice_amount'.tr(),
                        header: true,
                      ),
                    ),
                    for (var i = 0; i < bundle.items.length; i++)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 11,
                        ),
                        decoration: const BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: AppColors.hairline),
                          ),
                        ),
                        child: _row(
                          numerals(i + 1, locale),
                          bundle.garmentName(bundle.items[i], lang),
                          numerals(bundle.items[i].quantity, locale),
                          amt(bundle.items[i].price),
                          amt(bundle.items[i].price * bundle.items[i].quantity),
                        ),
                      ),
                  ],
                ),
              ),

              // Totals
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FractionallySizedBox(
                    widthFactor: 0.74,
                    child: Column(
                      children: [
                        _total('invoice_subtotal'.tr(), amt(o.subtotal)),
                        if (o.discount > 0)
                          _total(
                            'invoice_discount'.tr(),
                            '− ${amt(o.discount)}',
                          ),
                        _total(
                          'invoice_vat'.tr(
                            namedArgs: {
                              'rate': numerals(_vatPercent(o), locale),
                            },
                          ),
                          amt(o.taxAmount),
                        ),
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: const BoxDecoration(
                            border: Border(
                              top: BorderSide(color: AppColors.navy, width: 2),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'invoice_grand_total'.tr(),
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.ink,
                                  ),
                                ),
                              ),
                              Text(
                                formatMoney(o.totalAmount, locale),
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.navy,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Payment status
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF4F6FA),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          _total(
                            'invoice_paid'.tr(),
                            '− ${amt(paid)}',
                            valueColor: StatusColors.ready.color,
                          ),
                          Container(
                            margin: const EdgeInsets.only(top: 3),
                            padding: const EdgeInsets.only(top: 7),
                            decoration: const BoxDecoration(
                              border: Border(
                                top: BorderSide(color: Color(0xFFD9DFEA)),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'invoice_balance'.tr(),
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.amberDark,
                                    ),
                                  ),
                                ),
                                Text(
                                  formatMoney(o.balanceDue, locale),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.amberDark,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Amount-in-words is English only (no Nepali number-words util yet).
                    if (lang == 'en')
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '${'invoice_in_words'.tr()}: ${amountInWordsEn(o.totalAmount)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            fontStyle: FontStyle.italic,
                            color: AppColors.mutedText,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // Footer
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
                child: Container(
                  padding: const EdgeInsets.only(top: 14),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: AppColors.hairline)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'invoice_thanks'.tr(),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: AppColors.navy,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'invoice_terms'.tr(),
                              style: const TextStyle(
                                fontSize: 10.5,
                                height: 1.4,
                                fontWeight: FontWeight.w500,
                                color: AppColors.faintText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        width: 96,
                        padding: const EdgeInsets.only(top: 5),
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: AppColors.ink, width: 1.5),
                          ),
                        ),
                        child: Text(
                          'invoice_signature'.tr(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppColors.mutedText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (stamp != null)
            Positioned(
              top: 224,
              right: 22,
              child: IgnorePointer(
                child: Transform.rotate(
                  angle: -13 * 3.1415926 / 180,
                  child: Opacity(
                    opacity: 0.42,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: o.balanceDue <= 0.005
                              ? StatusColors.ready.color
                              : AppColors.amberDark,
                          width: 2.5,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        stamp,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                          color: o.balanceDue <= 0.005
                              ? StatusColors.ready.color
                              : AppColors.amberDark,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// VAT % implied by the stored amounts, rounded (13 for the default rate).
  static int _vatPercent(OrderEntity o) {
    final taxable = o.subtotal - o.discount;
    if (taxable <= 0) return 0;
    return (o.taxAmount / taxable * 100).round();
  }

  Widget _meta(String text, {bool bold = false}) => Text(
    text,
    style: TextStyle(
      fontSize: 11.5,
      height: 1.5,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
      color: AppColors.mutedText,
    ),
  );

  Widget _labelled(String label, String value) => Text.rich(
    TextSpan(
      text: '$label ',
      children: [
        TextSpan(
          text: value,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
      ],
    ),
    style: const TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: AppColors.mutedText,
    ),
  );

  Widget _row(
    String sn,
    String item,
    String qty,
    String rate,
    String amount, {
    bool header = false,
  }) {
    TextStyle s(Color c, FontWeight w) => TextStyle(
      fontSize: header ? 10.5 : 12.5,
      fontWeight: header ? FontWeight.w800 : w,
      color: header ? AppColors.mutedText : c,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      children: [
        SizedBox(
          width: 24,
          child: Text(sn, style: s(AppColors.faintText, FontWeight.w700)),
        ),
        Expanded(
          child: Text(
            header ? item.toUpperCase() : item,
            style: s(AppColors.ink, FontWeight.w600),
          ),
        ),
        SizedBox(
          width: 34,
          child: Text(
            header ? qty.toUpperCase() : qty,
            textAlign: TextAlign.center,
            style: s(AppColors.ink, FontWeight.w700),
          ),
        ),
        SizedBox(
          width: 60,
          child: Text(
            header ? rate.toUpperCase() : rate,
            textAlign: TextAlign.right,
            style: s(AppColors.mutedText, FontWeight.w600),
          ),
        ),
        SizedBox(
          width: 70,
          child: Text(
            header ? amount.toUpperCase() : amount,
            textAlign: TextAlign.right,
            style: s(AppColors.ink, FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _total(String label, String value, {Color? valueColor}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.mutedText,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: valueColor ?? AppColors.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}
