import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/i18n/locale_provider.dart';
import '../../../../core/services/barcode_service.dart';
import '../../../../core/services/document_export_service.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/utils/numerals.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/navy_screen_header.dart';
import '../../../../core/widgets/state_screen.dart';
import '../../domain/entities/order_entity.dart';
import '../providers/order_bundle_provider.dart';

/// Physical label stock sizes (mm), per the mockup's size picker.
enum LabelSize {
  small(38, 25, 'label_size_small'),
  medium(50, 30, 'label_size_medium'),
  large(75, 50, 'label_size_large');

  const LabelSize(this.widthMm, this.heightMm, this.labelKey);
  final double widthMm;
  final double heightMm;
  final String labelKey;
}

/// Barcode label preview + print/share (built to `Barcode Label Print (P1).html`).
class LabelPrintScreen extends ConsumerStatefulWidget {
  const LabelPrintScreen({required this.orderId, super.key});

  final String orderId;

  @override
  ConsumerState<LabelPrintScreen> createState() => _LabelPrintScreenState();
}

class _LabelPrintScreenState extends ConsumerState<LabelPrintScreen> {
  LabelSize _size = LabelSize.medium;
  int _copies = 1;
  bool _busy = false;
  final Map<String, GlobalKey> _keys = {};

  GlobalKey _keyFor(String itemId) => _keys.putIfAbsent(itemId, GlobalKey.new);

  /// Captures every label and builds one PDF page per label × copies at the stock size.
  Future<void> _export(OrderBundle bundle, {required bool print}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final service = ref.read(documentExportServiceProvider);
      final images = <({Uint8List png, int widthPx, int heightPx})>[];
      for (final item in bundle.items) {
        final boundary =
            _keyFor(item.id).currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        images.add((
          png: await service.capturePng(boundary, pixelRatio: 4),
          widthPx: boundary.size.width.round(),
          heightPx: boundary.size.height.round(),
        ));
      }
      final pdf = await service.pdfFromPngs(
        images,
        pageWidthMm: _size.widthMm,
        copies: _copies,
      );
      final name = 'labels-${bundle.order.orderNo.replaceAll('#', '')}.pdf';
      if (print) {
        await service.printPdf(pdf, name);
      } else {
        await service.sharePdf(pdf, name);
      }
      if (mounted) {
        showAppToast(
          context,
          (print ? 'label_sent' : 'label_exported').tr(),
          success: true,
        );
      }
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
    final bundleAsync = ref.watch(orderBundleProvider(widget.orderId));
    final bundle = bundleAsync.value;
    final count = bundle?.items.length ?? 0;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          children: [
            NavyScreenHeader(
              title: 'label_title'.tr(),
              subtitle: bundle == null
                  ? null
                  : '${bundle.order.orderNo} · ${bundle.customer?.name ?? ''}',
            ),
            Expanded(
              child: bundleAsync.isLoading && bundle == null
                  ? const Center(child: CircularProgressIndicator())
                  : bundle == null
                  ? StateScreen.error(
                      onRetry: () =>
                          ref.invalidate(orderBundleProvider(widget.orderId)),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                      children: [
                        Row(
                          children: [
                            _caps('label_preview'.tr()),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                '· ${'label_per_item'.tr()}',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.faintText,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 20,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEDF0F5),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFC4CCDA)),
                          ),
                          child: Column(
                            children: [
                              for (final item in bundle.items) ...[
                                RepaintBoundary(
                                  key: _keyFor(item.id),
                                  child: GarmentLabel(
                                    size: _size,
                                    shopName: bundle.shop?.shopName ?? '',
                                    orderNo: bundle.order.orderNo,
                                    garment: bundle.garmentName(item, lang),
                                    customer: bundle.customer?.name ?? '',
                                    due:
                                        '${'label_due'.tr()} ${formatShortDate(bundle.order.deliveryDate, locale)}',
                                    item: item,
                                  ),
                                ),
                                if (item != bundle.items.last)
                                  const SizedBox(height: 16),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                        _caps('label_size'.tr()),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            for (final s in LabelSize.values) ...[
                              if (s != LabelSize.small)
                                const SizedBox(width: 8),
                              Expanded(
                                child: _SizeChip(
                                  size: s,
                                  selected: s == _size,
                                  locale: locale,
                                  onTap: () => setState(() => _size = s),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 20),
                        _caps('label_copies'.tr()),
                        const SizedBox(height: 10),
                        _CopiesRow(
                          copies: _copies,
                          items: count,
                          locale: locale,
                          onChanged: (c) => setState(() => _copies = c),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF6E6),
                            border: Border.all(color: const Color(0xFFF3E2B8)),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.info_outline,
                                size: 16,
                                color: AppColors.amberDark,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  'label_printer_note'.tr(),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    height: 1.4,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.amberDark,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
            if (bundle != null)
              _Footer(
                busy: _busy,
                onShare: () => _export(bundle, print: false),
                onPrint: () => _export(bundle, print: true),
              ),
          ],
        ),
      ),
    );
  }

  Widget _caps(String text) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.5,
      color: AppColors.faintText,
    ),
  );
}

/// One printable garment label; laid out at 230px wide then fitted to the stock's aspect ratio.
class GarmentLabel extends ConsumerWidget {
  const GarmentLabel({
    required this.size,
    required this.shopName,
    required this.orderNo,
    required this.garment,
    required this.customer,
    required this.due,
    required this.item,
    super.key,
  });

  final LabelSize size;
  final String shopName;
  final String orderNo;
  final String garment;
  final String customer;
  final String due;
  final OrderItemEntity item;

  static const double _baseWidth = 230;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const ink = Color(0xFF111111);
    const grey = Color(0xFF444444);
    final barcode = ref.read(barcodeServiceProvider);
    final content = SizedBox(
      width: _baseWidth - 24,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.only(bottom: 5),
            margin: const EdgeInsets.only(bottom: 7),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: ink, width: 1.5)),
            ),
            child: Row(
              children: [
                SvgPicture.asset(
                  'assets/branding/logo.svg',
                  width: 15,
                  height: 15,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    shopName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                ),
                Text(
                  orderNo,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: grey,
                  ),
                ),
              ],
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  garment,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                due,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: grey,
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              customer,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: grey,
              ),
            ),
          ),
          const SizedBox(height: 8),
          // The scannable value is exactly OrderItem.barcode.
          barcode.buildBarcode(
            item.barcode,
            width: 180,
            height: 42,
            drawText: false,
          ),
          const SizedBox(height: 3),
          Text(
            item.barcode,
            style: const TextStyle(
              fontSize: 12,
              letterSpacing: 3,
              fontWeight: FontWeight.w800,
              color: ink,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    return Container(
      width: _baseWidth,
      height: _baseWidth * size.heightMm / size.widthMm,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: const Color(0xFFD6DCE6)),
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F142850),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: FittedBox(fit: BoxFit.scaleDown, child: content),
    );
  }
}

class _SizeChip extends StatelessWidget {
  const _SizeChip({
    required this.size,
    required this.selected,
    required this.locale,
    required this.onTap,
  });

  final LabelSize size;
  final bool selected;
  final Locale locale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFEEF2FA) : AppColors.surface,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected ? AppColors.navy : AppColors.hairline,
              width: 2,
            ),
          ),
          child: Column(
            children: [
              Text(
                size.labelKey.tr(),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: selected ? AppColors.navy : AppColors.ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                numerals(
                  '${size.widthMm.round()}×${size.heightMm.round()}mm',
                  locale,
                ),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.faintText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CopiesRow extends StatelessWidget {
  const _CopiesRow({
    required this.copies,
    required this.items,
    required this.locale,
    required this.onChanged,
  });

  final int copies;
  final int items;
  final Locale locale;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.hairline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text:
                    '${numerals(copies, locale)} × ${numerals(items, locale)} = ',
                children: [
                  TextSpan(
                    text:
                        '${numerals(copies * items, locale)} ${'label_total'.tr()}',
                    style: const TextStyle(color: AppColors.navy),
                  ),
                ],
              ),
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ),
          _StepButton(
            icon: Icons.remove,
            filled: false,
            onTap: copies > 1 ? () => onChanged(copies - 1) : null,
          ),
          SizedBox(
            width: 34,
            child: Text(
              numerals(copies, locale),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
          ),
          _StepButton(
            icon: Icons.add,
            filled: true,
            onTap: copies < 9 ? () => onChanged(copies + 1) : null,
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.filled, this.onTap});

  final IconData icon;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: filled ? AppColors.navy : AppColors.surface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: filled
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.hairline, width: 1.5),
                ),
          child: Icon(
            icon,
            size: 18,
            color: filled ? AppColors.surface : AppColors.navy,
          ),
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.busy,
    required this.onShare,
    required this.onPrint,
  });

  final bool busy;
  final VoidCallback onShare;
  final VoidCallback onPrint;

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.hairline)),
      ),
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottomPad),
      child: Row(
        children: [
          Expanded(
            flex: 10,
            child: SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                onPressed: busy ? null : onShare,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  foregroundColor: AppColors.navy,
                  side: const BorderSide(color: AppColors.hairline, width: 1.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.ios_share, size: 18),
                label: Text(
                  'label_share_pdf'.tr(),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 14,
            child: SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: busy ? null : onPrint,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  backgroundColor: AppColors.navy,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: AppColors.surface,
                        ),
                      )
                    : const Icon(Icons.print_outlined, size: 20),
                label: Text(
                  'doc_print'.tr(),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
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
