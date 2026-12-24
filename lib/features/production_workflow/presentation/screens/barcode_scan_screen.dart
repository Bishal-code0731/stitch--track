import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart'
    show BarcodeFormat, MobileScannerController, MobileScannerState, TorchState;
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/database/enums.dart';
import '../../../../core/i18n/locale_provider.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/services/barcode_service.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/widgets/app_avatar.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../orders/presentation/providers/order_providers.dart';
import '../../../orders/presentation/widgets/stage_pill.dart';
import '../../domain/entities/scanned_garment.dart';
import '../providers/worker_queue_providers.dart';

const _green = Color(0xFF16A34A);
const _scene = Color(0xFF0E1116);

/// Builds the camera layer; calls `onCode` for each decoded value. Tests swap in a fake.
typedef ScanCameraBuilder =
    Widget Function(BuildContext context, ValueChanged<String> onCode);

/// What the result sheet asks the screen to do next.
enum _SheetExit { scanNext, viewOrder }

/// Full-screen barcode scan (built to `Barcode Scan.html`): camera + corner
/// reticle, manual entry, torch; a hit opens the garment preview sheet.
class BarcodeScanScreen extends ConsumerStatefulWidget {
  const BarcodeScanScreen({this.cameraBuilder, super.key});

  final ScanCameraBuilder? cameraBuilder;

  @override
  ConsumerState<BarcodeScanScreen> createState() => _BarcodeScanScreenState();
}

class _BarcodeScanScreenState extends ConsumerState<BarcodeScanScreen> {
  MobileScannerController? _controller;
  bool _busy = false;
  bool _cameraFailed = false;

  // The camera reports the same label many times a second; ignore repeats briefly.
  String? _lastCode;
  DateTime _lastAt = DateTime(0);

  @override
  void initState() {
    super.initState();
    if (widget.cameraBuilder == null) {
      _controller = MobileScannerController(formats: [BarcodeFormat.code128]);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _onCamera(String raw) {
    final now = DateTime.now();
    if (raw == _lastCode && now.difference(_lastAt).inSeconds < 3) return;
    _lastCode = raw;
    _lastAt = now;
    _resolve(raw);
  }

  /// The one path for both camera and manual codes: look up, then preview.
  Future<void> _resolve(String code) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final garment = await ref
          .read(garmentScanRepositoryProvider)
          .findByBarcode(code);
      if (!mounted) return;
      if (garment == null) {
        showAppToast(
          context,
          'scan_not_found'.tr(namedArgs: {'code': normalizeBarcode(code)}),
        );
        return;
      }
      unawaited(HapticFeedback.mediumImpact());
      final exit = await showModalBottomSheet<_SheetExit>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (_) => _ResultSheet(garment: garment),
      );
      if (!mounted) return;
      if (exit == _SheetExit.viewOrder) {
        await context.push(Routes.orderDetail(garment.orderId));
      }
    } finally {
      _lastAt = DateTime.now(); // fresh grace period after the sheet closes
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openManual() async {
    final code = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => const _ManualEntrySheet(),
    );
    if (code != null && code.trim().isNotEmpty && mounted) {
      await _resolve(code);
    }
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.production);
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera =
        widget.cameraBuilder?.call(context, _resolve) ??
        BarcodeScannerView(
          controller: _controller,
          continuous: true,
          onDetected: _onCamera,
          errorBuilder: (context, error) {
            if (!_cameraFailed) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(() => _cameraFailed = true);
              });
            }
            return const _DarkScene();
          },
        );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: _scene,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const _DarkScene(),
            camera,
            SafeArea(
              child: Column(
                children: [
                  _TopBar(onClose: _close),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _Reticle(found: _busy),
                            const SizedBox(height: 26),
                            _HintPill(
                              text:
                                  (_cameraFailed
                                          ? 'scan_no_camera'
                                          : 'scan_hint')
                                      .tr(),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _BottomControls(
                    controller: _controller,
                    onManual: _busy ? null : _openManual,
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

/// The dim camera-like backdrop (also what shows when there's no camera).
class _DarkScene extends StatelessWidget {
  const _DarkScene();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.2),
          radius: 0.9,
          colors: [Color(0xFF2A2D36), Color(0xFF15171D), Color(0xFF0A0C10)],
          stops: [0, 0.6, 1],
        ),
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ne = ref.watch(localeProvider).languageCode == 'ne';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Row(
        children: [
          _GlassButton(
            tooltip: 'scan_close'.tr(),
            onTap: onClose,
            child: const Icon(Icons.close, color: AppColors.surface, size: 22),
          ),
          Expanded(
            child: Text(
              'scan_title'.tr(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.surface,
              ),
            ),
          ),
          _GlassButton(
            tooltip: 'language'.tr(),
            onTap: () => ref.read(localeProvider.notifier).toggle(),
            child: Text(
              ne ? 'ने' : 'EN',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.surface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlassButton extends StatelessWidget {
  const _GlassButton({
    required this.child,
    required this.onTap,
    required this.tooltip,
  });

  final Widget child;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(width: 42, height: 42, child: Center(child: child)),
        ),
      ),
    );
  }
}

/// Corner-bracket target with the amber sweep line; turns green on a hit.
class _Reticle extends StatefulWidget {
  const _Reticle({required this.found});

  final bool found;

  @override
  State<_Reticle> createState() => _ReticleState();
}

class _ReticleState extends State<_Reticle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.found ? _green : AppColors.surface;
    Widget corner({
      required Alignment at,
      required BorderSide top,
      required BorderSide bottom,
      required BorderSide left,
      required BorderSide right,
      required BorderRadius radius,
    }) => Align(
      alignment: at,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          border: Border(top: top, bottom: bottom, left: left, right: right),
          borderRadius: radius,
        ),
      ),
    );
    final side = BorderSide(color: color, width: 4);
    const none = BorderSide.none;
    return SizedBox(
      width: 232,
      height: 156,
      child: Stack(
        children: [
          corner(
            at: Alignment.topLeft,
            top: side,
            left: side,
            bottom: none,
            right: none,
            radius: const BorderRadius.only(topLeft: Radius.circular(12)),
          ),
          corner(
            at: Alignment.topRight,
            top: side,
            right: side,
            bottom: none,
            left: none,
            radius: const BorderRadius.only(topRight: Radius.circular(12)),
          ),
          corner(
            at: Alignment.bottomLeft,
            bottom: side,
            left: side,
            top: none,
            right: none,
            radius: const BorderRadius.only(bottomLeft: Radius.circular(12)),
          ),
          corner(
            at: Alignment.bottomRight,
            bottom: side,
            right: side,
            top: none,
            left: none,
            radius: const BorderRadius.only(bottomRight: Radius.circular(12)),
          ),
          if (!widget.found)
            AnimatedBuilder(
              animation: _sweep,
              builder: (context, _) => Align(
                alignment: Alignment(0, -0.7 + 1.4 * _sweep.value),
                child: Container(
                  height: 3,
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    gradient: LinearGradient(
                      colors: [
                        AppColors.amber.withValues(alpha: 0),
                        AppColors.amber,
                        AppColors.amber.withValues(alpha: 0),
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.amber.withValues(alpha: 0.7),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            const Center(
              child: SizedBox(
                width: 34,
                height: 34,
                child: CircularProgressIndicator(strokeWidth: 3, color: _green),
              ),
            ),
        ],
      ),
    );
  }
}

class _HintPill extends StatelessWidget {
  const _HintPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 24),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.document_scanner_outlined,
            size: 18,
            color: AppColors.amber,
          ),
          const SizedBox(width: 9),
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.surface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomControls extends StatelessWidget {
  const _BottomControls({required this.controller, required this.onManual});

  final MobileScannerController? controller;
  final VoidCallback? onManual;

  @override
  Widget build(BuildContext context) {
    final glass = Colors.white.withValues(alpha: 0.12);
    final edge = Colors.white.withValues(alpha: 0.25);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                key: const Key('scan-manual'),
                onPressed: onManual,
                style: OutlinedButton.styleFrom(
                  backgroundColor: glass,
                  foregroundColor: AppColors.surface,
                  side: BorderSide(color: edge),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.dialpad, size: 19),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'scan_manual'.tr(),
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          _TorchButton(controller: controller),
        ],
      ),
    );
  }
}

/// Torch toggle; disabled where the camera has no torch (or no camera).
class _TorchButton extends StatelessWidget {
  const _TorchButton({required this.controller});

  final MobileScannerController? controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    Widget button(TorchState state) {
      final on = state == TorchState.on;
      final usable = c != null && state != TorchState.unavailable;
      return Tooltip(
        message: 'scan_torch'.tr(),
        child: Material(
          color: on ? AppColors.amber : Colors.white.withValues(alpha: 0.12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: on
                  ? AppColors.amber
                  : Colors.white.withValues(alpha: 0.25),
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: usable ? () => c.toggleTorch() : null,
            child: SizedBox(
              width: 56,
              height: 52,
              child: Icon(
                on ? Icons.flashlight_on : Icons.flashlight_off_outlined,
                size: 22,
                color: on
                    ? AppColors.navyDark
                    : AppColors.surface.withValues(alpha: usable ? 1 : 0.4),
              ),
            ),
          ),
        ),
      );
    }

    if (c == null) return button(TorchState.unavailable);
    return ValueListenableBuilder<MobileScannerState>(
      valueListenable: c,
      builder: (context, state, _) => button(state.torchState),
    );
  }
}

/// "Enter barcode" sheet; returns the typed code.
class _ManualEntrySheet extends StatefulWidget {
  const _ManualEntrySheet();

  @override
  State<_ManualEntrySheet> createState() => _ManualEntrySheetState();
}

class _ManualEntrySheetState extends State<_ManualEntrySheet> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_code.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        10,
        18,
        18 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Grabber(),
            Text(
              'scan_manual_title'.tr(),
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'scan_manual_sub'.tr(),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: AppColors.mutedText,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('scan-manual-field'),
              controller: _code,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _submit(),
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
                color: AppColors.ink,
              ),
              decoration: InputDecoration(
                hintText: 'TS-0001-1',
                prefixIcon: const Icon(
                  Icons.document_scanner_outlined,
                  color: AppColors.navy,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: const BorderSide(
                    color: AppColors.navy,
                    width: 1.5,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: const BorderSide(color: AppColors.navy, width: 2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 54,
              child: FilledButton(
                key: const Key('scan-manual-find'),
                onPressed: _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.navy,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        'scan_find'.tr(),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right, size: 20),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Grabber extends StatelessWidget {
  const _Grabber();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 40,
        height: 5,
        margin: const EdgeInsets.only(top: 4, bottom: 16),
        decoration: BoxDecoration(
          color: const Color(0xFFD5DBE6),
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}

/// Garment preview after a hit: identity, customer, stage track, and
/// "Advance to next stage"; then the "Stage updated" confirmation.
class _ResultSheet extends ConsumerStatefulWidget {
  const _ResultSheet({required this.garment});

  final ScannedGarment garment;

  @override
  ConsumerState<_ResultSheet> createState() => _ResultSheetState();
}

class _ResultSheetState extends ConsumerState<_ResultSheet> {
  bool _saving = false;
  OrderStatus? _movedTo;

  Future<void> _advance(OrderStatus next) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final user = await ref.read(authSessionProvider.future);
      if (user == null) return;
      await ref
          .read(orderRepositoryProvider)
          .updateItemStage(
            orderItemId: widget.garment.orderItemId,
            toStage: next,
            changedBy: user.id,
          );
      ref.invalidate(myWorkerQueueProvider);
      if (mounted) setState(() => _movedTo = next);
    } catch (_) {
      if (mounted) showAppToast(context, 'scan_failed'.tr());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.locale.languageCode;
    final g = widget.garment;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
        child: _movedTo == null
            ? _matched(g, lang)
            : _advanced(g, lang, _movedTo!),
      ),
    );
  }

  Widget _matched(ScannedGarment g, String lang) {
    final next = g.nextStage;
    final colors = g.stage.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Grabber(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xFFE2F4E9),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check, size: 15, color: _green),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  'scan_matched'.tr(),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: _green,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: colors.chipBackground,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.sell_outlined,
                size: 26,
                color: colors.chipText,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    g.garment(lang),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  Text(
                    '${g.orderNo} · ${g.barcode}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.mutedText,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _CustomerRow(name: g.customerName, phone: g.customerPhone),
        const SizedBox(height: 16),
        Text(
          '${'scan_current'.tr()}: ${g.stage.labelKey.tr()}'.toUpperCase(),
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
            color: AppColors.faintText,
          ),
        ),
        const SizedBox(height: 12),
        _StageTrack(current: g.stage, next: next),
        const SizedBox(height: 18),
        if (next != null)
          SizedBox(
            width: double.infinity,
            height: 56,
            child: FilledButton(
              key: const Key('scan-advance'),
              onPressed: _saving ? null : () => _advance(next),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.amber,
                foregroundColor: AppColors.navyDark,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
              child: _saving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: AppColors.navyDark,
                      ),
                    )
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          Text(
                            'scan_advance'.tr(),
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Icon(Icons.arrow_forward, size: 20),
                          const SizedBox(width: 4),
                          Text(
                            next.labelKey.tr(),
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          )
        else
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Text(
              (g.stage == OrderStatus.cancelled
                      ? 'scan_cancelled'
                      : 'scan_no_next')
                  .tr(),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.mutedText,
              ),
            ),
          ),
        const SizedBox(height: 9),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(_SheetExit.viewOrder),
            child: Text(
              'scan_view_order'.tr(),
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _advanced(ScannedGarment g, String lang, OrderStatus moved) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Grabber(),
        Container(
          width: 72,
          height: 72,
          decoration: const BoxDecoration(
            color: Color(0xFFE2F4E9),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.check, size: 40, color: _green),
        ),
        const SizedBox(height: 14),
        Text(
          'scan_done'.tr(),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(
            text: '${g.garment(lang)} · ${'scan_moved'.tr()} ',
            children: [
              TextSpan(
                text: moved.labelKey.tr(),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: moved.colors.color,
                ),
              ),
            ],
          ),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: AppColors.mutedText,
          ),
        ),
        const SizedBox(height: 18),
        _StageTrack(current: moved, next: nextProductionStage(moved)),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          height: 56,
          child: FilledButton.icon(
            key: const Key('scan-next'),
            onPressed: () => Navigator.of(context).pop(_SheetExit.scanNext),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.navy,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            icon: const Icon(Icons.document_scanner_outlined, size: 21),
            label: Text(
              'scan_next'.tr(),
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CustomerRow extends StatelessWidget {
  const _CustomerRow({required this.name, required this.phone});

  final String name;
  final String phone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          AppAvatar(name: name, size: 38),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                if (phone.isNotEmpty)
                  Text(
                    phone,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.mutedText,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          ),
          if (phone.isNotEmpty)
            Tooltip(
              message: 'scan_call'.tr(),
              child: Material(
                color: AppColors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: AppColors.hairline),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => launchUrl(
                    Uri(scheme: 'tel', path: phone),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const SizedBox(
                    width: 36,
                    height: 36,
                    child: Icon(Icons.call_outlined, size: 18, color: _green),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Booked → Ready dots: done (green), current (navy), next (amber ring).
class _StageTrack extends StatelessWidget {
  const _StageTrack({required this.current, required this.next});

  static const _stages = [
    OrderStatus.booked,
    OrderStatus.cutting,
    OrderStatus.stitching,
    OrderStatus.trial,
    OrderStatus.ready,
  ];

  final OrderStatus current;
  final OrderStatus? next;

  @override
  Widget build(BuildContext context) {
    final idx = _stages.indexOf(current);
    final children = <Widget>[];
    for (var i = 0; i < _stages.length; i++) {
      final s = _stages[i];
      final done = idx >= 0 && i < idx;
      final on = i == idx;
      final isNext = s == next;
      children.add(
        SizedBox(
          width: 52,
          child: Column(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: done
                      ? _green
                      : on
                      ? AppColors.navy
                      : isNext
                      ? AppColors.amber
                      : const Color(0xFFE2E7F0),
                  boxShadow: isNext
                      ? [
                          BoxShadow(
                            color: AppColors.amber.withValues(alpha: 0.2),
                            spreadRadius: 4,
                          ),
                        ]
                      : null,
                ),
                child: done
                    ? const Icon(Icons.check, size: 13, color: Colors.white)
                    : on
                    ? Center(
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                        ),
                      )
                    : null,
              ),
              const SizedBox(height: 5),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  s.labelKey.tr(),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: on || isNext
                        ? FontWeight.w800
                        : FontWeight.w600,
                    color: on
                        ? AppColors.ink
                        : isNext
                        ? AppColors.amberDark
                        : AppColors.faintText,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      if (i < _stages.length - 1) {
        children.add(
          Expanded(
            child: Container(
              height: 2,
              margin: const EdgeInsets.only(bottom: 18),
              color: idx >= 0 && i < idx ? _green : const Color(0xFFE2E7F0),
            ),
          ),
        );
      }
    }
    return Row(children: children);
  }
}
