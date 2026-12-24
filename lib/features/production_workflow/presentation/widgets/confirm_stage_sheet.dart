import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/enums.dart';
import '../../../../core/theme/colors.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../orders/domain/entities/order_exceptions.dart';
import '../../../orders/presentation/widgets/stage_pill.dart';
import '../../domain/services/stage_transition_service.dart';
import '../providers/worker_queue_providers.dart';

const _green = Color(0xFF16A34A);
const _indigo = Color(0xFF5B47C7);

/// Opens "Move to next stage?" (built to `Confirm Stage Change.html`) for
/// one garment; resolves true once the move is saved. [doneLabel] names the
/// success button (e.g. "Scan next garment"); defaults to "Done".
Future<bool> showConfirmStageSheet(
  BuildContext context, {
  required String orderItemId,
  required OrderStatus toStage,
  String? doneLabel,
}) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => ConfirmStageSheet(
      orderItemId: orderItemId,
      toStage: toStage,
      doneLabel: doneLabel,
    ),
  );
  return changed ?? false;
}

class ConfirmStageSheet extends ConsumerStatefulWidget {
  const ConfirmStageSheet({
    required this.orderItemId,
    required this.toStage,
    this.doneLabel,
    super.key,
  });

  final String orderItemId;
  final OrderStatus toStage;
  final String? doneLabel;

  @override
  ConsumerState<ConfirmStageSheet> createState() => _ConfirmStageSheetState();
}

class _ConfirmStageSheetState extends ConsumerState<ConfirmStageSheet> {
  final _note = TextEditingController();
  late final Future<StageChangePreview> _preview = ref
      .read(stageTransitionServiceProvider)
      .preview(orderItemId: widget.orderItemId, toStage: widget.toStage);

  bool? _notify; // null until the preview sets its default
  bool _saving = false;
  String? _error;
  StageChangeResult? _done;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _confirm(StageChangePreview p) async {
    if (_saving) return;
    final lang = context.locale.languageCode;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final user = await ref.read(authSessionProvider.future);
      if (user == null) return;
      final result = await ref
          .read(stageTransitionServiceProvider)
          .changeStage(
            orderItemId: p.orderItemId,
            toStage: p.to,
            changedBy: user.id,
            note: _note.text,
            notifyCustomer: (_notify ?? p.notifyByDefault) && p.canNotify,
            lang: lang,
          );
      ref.invalidate(myWorkerQueueProvider);
      ref.invalidate(myCompletedJobsProvider);
      if (mounted) setState(() => _done = result);
    } on InvalidStageTransitionException {
      if (mounted) setState(() => _error = 'confirm_stage_stale'.tr());
    } catch (_) {
      if (mounted) setState(() => _error = 'scan_failed'.tr());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.locale.languageCode;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: FutureBuilder<StageChangePreview>(
            future: _preview,
            builder: (context, snap) {
              if (snap.hasError) {
                return _Message(
                  text:
                      (snap.error is InvalidStageTransitionException
                              ? 'confirm_stage_stale'
                              : 'scan_failed')
                          .tr(),
                );
              }
              final p = snap.data;
              if (p == null) {
                return const SizedBox(
                  height: 220,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final done = _done;
              return done == null
                  ? _form(p, lang)
                  : _success(
                      done,
                      widget.doneLabel ?? 'confirm_stage_done'.tr(),
                    );
            },
          ),
        ),
      ),
    );
  }

  Widget _form(StageChangePreview p, String lang) {
    final notify = (_notify ?? p.notifyByDefault) && p.canNotify;
    final wa = StatusColors.whatsapp.color;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Grabber(),
        Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFFECE9FB),
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(Icons.sell_outlined, size: 23, color: _indigo),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.garment(lang),
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  Text(
                    '${p.orderNo} · ${p.customerName}',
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
        const SizedBox(height: 18),
        Text(
          'confirm_stage_heading'.tr(),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(15),
          ),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              _StageChip(
                key: const Key('confirm-from'),
                label: p.from.labelKey.tr(),
                background: const Color(0xFFECE9FB),
                foreground: const Color(0xFF4B36A8),
                dot: _indigo,
              ),
              const Icon(Icons.arrow_forward, size: 24, color: AppColors.navy),
              _StageChip(
                key: const Key('confirm-to'),
                label: p.to.labelKey.tr(),
                background: const Color(0xFFFFF4DC),
                foreground: AppColors.amberDark,
                dot: AppColors.amber,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('confirm-note'),
          controller: _note,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          style: const TextStyle(fontSize: 14.5, color: AppColors.ink),
          decoration: InputDecoration(
            hintText: 'confirm_stage_note'.tr(),
            prefixIcon: const Icon(
              Icons.sticky_note_2_outlined,
              size: 19,
              color: AppColors.faintText,
            ),
            isDense: true,
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: const BorderSide(
                color: AppColors.hairline,
                width: 1.5,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: const BorderSide(color: AppColors.navy, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (p.canNotify) ...[
          _WhatsAppCard(
            on: notify,
            message: p.message(lang),
            onToggle: (v) => setState(() => _notify = v),
          ),
          const SizedBox(height: 18),
        ],
        if (_error != null) ...[
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFFDC2626),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 54,
                child: OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => Navigator.of(context).pop(false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.mutedText,
                    side: const BorderSide(
                      color: AppColors.hairline,
                      width: 1.5,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'confirm_stage_cancel'.tr(),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              flex: 2,
              child: SizedBox(
                height: 54,
                child: FilledButton(
                  key: const Key('confirm-stage'),
                  onPressed: _saving ? null : () => _confirm(p),
                  style: FilledButton.styleFrom(
                    backgroundColor: notify ? wa : AppColors.navy,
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
                            color: Colors.white,
                          ),
                        )
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            children: [
                              Icon(
                                notify ? Icons.chat_outlined : Icons.check,
                                size: 20,
                              ),
                              const SizedBox(width: 9),
                              Text(
                                (notify
                                        ? 'confirm_stage_notify_go'
                                        : 'confirm_stage_go')
                                    .tr(),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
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

  Widget _success(StageChangeResult r, String doneLabel) {
    final wa = StatusColors.whatsapp;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Grabber(),
        Container(
          width: 74,
          height: 74,
          decoration: const BoxDecoration(
            color: Color(0xFFE2F4E9),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.check, size: 42, color: _green),
        ),
        const SizedBox(height: 15),
        Text(
          'confirm_stage_moved'.tr(namedArgs: {'stage': r.to.labelKey.tr()}),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 10),
        if (r.notified)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: wa.chipBackground,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.chat_outlined, size: 16, color: wa.color),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    'confirm_stage_ok_wa'.tr(),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: wa.chipText,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          Text(
            'confirm_stage_ok'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.mutedText,
            ),
          ),
        const SizedBox(height: 22),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton(
            key: const Key('confirm-done'),
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.navy,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            child: Text(
              doneLabel,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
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

class _Message extends StatelessWidget {
  const _Message({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Grabber(),
        const Icon(Icons.info_outline, size: 34, color: AppColors.faintText),
        const SizedBox(height: 10),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: AppColors.mutedText,
          ),
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('scan_close'.tr()),
          ),
        ),
      ],
    );
  }
}

class _StageChip extends StatelessWidget {
  const _StageChip({
    required this.label,
    required this.background,
    required this.foreground,
    required this.dot,
    super.key,
  });

  final String label;
  final Color background;
  final Color foreground;
  final Color dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Notify customer on WhatsApp" toggle with the rendered message bubble.
class _WhatsAppCard extends StatelessWidget {
  const _WhatsAppCard({
    required this.on,
    required this.message,
    required this.onToggle,
  });

  final bool on;
  final String message;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final wa = StatusColors.whatsapp.color;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: on ? const Color(0xFFE7F8EE) : const Color(0xFFF4F6FA),
        border: Border.all(
          color: on ? const Color(0xFFBCE8CD) : AppColors.hairline,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: on ? wa : const Color(0xFFCBD2DE),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  Icons.chat_outlined,
                  size: 21,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'confirm_stage_notify'.tr(),
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    Text(
                      (on
                              ? 'confirm_stage_will_send'
                              : 'confirm_stage_wont_send')
                          .tr(),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: on ? wa : AppColors.mutedText,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                key: const Key('confirm-notify'),
                value: on,
                onChanged: onToggle,
                activeTrackColor: wa,
              ),
            ],
          ),
          if (on) ...[
            const SizedBox(height: 12),
            Text(
              'confirm_stage_preview'.tr().toUpperCase(),
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: wa,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(3),
                  topRight: Radius.circular(12),
                  bottomLeft: Radius.circular(12),
                  bottomRight: Radius.circular(12),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Text(
                      message,
                      key: const Key('confirm-message'),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        height: 1.45,
                        color: Color(0xFF2A3442),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'confirm_stage_now'.tr(),
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.faintText,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.done_all,
                        size: 15,
                        color: Color(0xFF34B7F1),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
