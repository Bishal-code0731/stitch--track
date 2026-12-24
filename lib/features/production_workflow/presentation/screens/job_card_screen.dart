import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/database/enums.dart';
import '../../../../core/i18n/locale_provider.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/services/barcode_service.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/utils/numerals.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/navy_screen_header.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../orders/presentation/screens/new_order_measurements_screen.dart'
    show measurementFieldLabel;
import '../../../orders/presentation/widgets/measurement_grid.dart'
    show formatMeasurement;
import '../../../orders/presentation/widgets/stage_pill.dart';
import '../../domain/entities/job_card.dart';
import '../../domain/services/stage_transition_service.dart';
import '../providers/worker_queue_providers.dart';
import '../widgets/confirm_stage_sheet.dart';

const _green = Color(0xFF16A34A);
const _red = Color(0xFFDC2626);
const _indigo = Color(0xFF5B47C7);

/// The production stages a worker's stepper shows (Booked is "not started").
const jobStepperStages = [
  OrderStatus.cutting,
  OrderStatus.stitching,
  OrderStatus.trial,
  OrderStatus.ready,
];

/// One garment for the worker (built to `Job Card.html`): barcode, spec,
/// instructions, notes/issues, stepper, and "Mark … complete" through the
/// stage-transition service.
class JobCardScreen extends ConsumerWidget {
  const JobCardScreen({required this.orderItemId, super.key});

  final String orderItemId;

  void _refresh(WidgetRef ref) {
    ref
      ..invalidate(jobCardProvider(orderItemId))
      ..invalidate(myWorkerQueueProvider)
      ..invalidate(myCompletedJobsProvider);
  }

  Future<void> _advance(
    BuildContext context,
    WidgetRef ref,
    JobCard card,
  ) async {
    // A fitting has two outcomes, so Trial gets its own screen.
    if (card.stage == OrderStatus.trial) {
      final saved = await context.push<bool>(
        Routes.trialOutcome(card.orderItemId),
      );
      if (saved ?? false) _refresh(ref);
      return;
    }
    final next = lifecycleNextStage(card.stage);
    if (next == null || card.stage == OrderStatus.ready) return;
    final changed = await showConfirmStageSheet(
      context,
      orderItemId: card.orderItemId,
      toStage: next,
    );
    if (changed) _refresh(ref);
  }

  Future<void> _addNote(BuildContext context, WidgetRef ref) async {
    final text = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: _sheetShape,
      builder: (_) => const _NoteSheet(),
    );
    if (text == null || text.trim().isEmpty) return;
    final user = await ref.read(authSessionProvider.future);
    if (user == null) return;
    await ref
        .read(jobCardRepositoryProvider)
        .addNote(orderItemId: orderItemId, authorId: user.id, body: text);
    _refresh(ref);
    if (context.mounted) {
      showAppToast(context, 'job_note_added'.tr(), success: true);
    }
  }

  Future<void> _reportIssue(BuildContext context, WidgetRef ref) async {
    final type = await showModalBottomSheet<GarmentIssueType>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: _sheetShape,
      builder: (_) => const _IssueSheet(),
    );
    if (type == null) return;
    final user = await ref.read(authSessionProvider.future);
    if (user == null) return;
    await ref
        .read(jobCardRepositoryProvider)
        .reportIssue(orderItemId: orderItemId, authorId: user.id, type: type);
    _refresh(ref);
    if (context.mounted) showAppToast(context, 'job_issue_sent'.tr());
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(jobCardProvider(orderItemId));
    final lang = context.locale.languageCode;
    final card = async.value;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          NavyScreenHeader(
            title: 'job_title'.tr(),
            bottom: card == null ? null : _HeaderBlock(card: card, lang: lang),
          ),
          Expanded(
            child: switch (async) {
              AsyncValue(:final value?) => _Body(card: value, lang: lang),
              AsyncValue(hasError: true) => Center(
                child: Text('state_error_message'.tr()),
              ),
              AsyncValue(isLoading: false) => Center(
                child: Text('job_not_found'.tr()),
              ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
          if (card != null)
            _ActionBar(
              card: card,
              onAdvance: () => _advance(context, ref, card),
              onNote: () => _addNote(context, ref),
              onIssue: () => _reportIssue(context, ref),
            ),
        ],
      ),
    );
  }
}

const _sheetShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
);

/// Garment name, order # · customer, and the barcode strip with Re-scan.
class _HeaderBlock extends ConsumerWidget {
  const _HeaderBlock({required this.card, required this.lang});

  final JobCard card;
  final String lang;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            card.garment(lang),
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              height: 1.15,
              color: AppColors.surface,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${card.orderNo} · ${card.customerName}',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppColors.surface.withValues(alpha: 0.7),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      ref
                          .read(barcodeServiceProvider)
                          .buildBarcode(
                            card.barcode,
                            height: 46,
                            drawText: false,
                          ),
                      const SizedBox(height: 3),
                      Text(
                        card.barcode,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 3,
                          color: AppColors.ink,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Material(
                  color: const Color(0xFFEEF2FA),
                  borderRadius: BorderRadius.circular(11),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(11),
                    onTap: () => context.pushReplacement(Routes.scan),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 9,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.document_scanner_outlined,
                            size: 22,
                            color: AppColors.navy,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'job_rescan'.tr(),
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.card, required this.lang});

  final JobCard card;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final locale = localeFromCode(lang);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _Measurements(card: card, locale: locale),
        const SizedBox(height: 14),
        _Instructions(card: card),
        if (card.notes.isNotEmpty) ...[
          const SizedBox(height: 14),
          _NotesList(card: card, locale: locale),
        ],
        const SizedBox(height: 14),
        _StageCard(stage: card.stage, locale: locale),
      ],
    );
  }
}

BoxDecoration _cardDecoration() => BoxDecoration(
  color: AppColors.surface,
  borderRadius: BorderRadius.circular(16),
  border: Border.all(color: AppColors.hairline),
  boxShadow: const [
    BoxShadow(color: Color(0x0D142850), blurRadius: 2, offset: Offset(0, 1)),
  ],
);

class _Measurements extends StatelessWidget {
  const _Measurements({required this.card, required this.locale});

  final JobCard card;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    final inch = card.unit == GarmentUnit.inch;
    final unit = (inch ? 'measure_in_abbr' : 'measure_cm_abbr').tr();
    final rows = card.measurements.entries.toList();
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 13, 15, 4),
            child: Row(
              children: [
                const Icon(Icons.straighten, size: 20, color: AppColors.navy),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'job_spec_title'.tr(),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 0, 15, 10),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 13,
                  color: AppColors.faintText,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    (inch ? 'job_all_inch' : 'job_all_cm').tr(),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.faintText,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (rows.isEmpty)
            Container(
              padding: const EdgeInsets.all(15),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.hairline)),
              ),
              child: Text(
                'detail_no_measure'.tr(),
                style: const TextStyle(color: AppColors.faintText),
              ),
            ),
          for (var i = 0; i < rows.length; i++)
            Container(
              key: Key('job-measure-${rows[i].key}'),
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
              decoration: BoxDecoration(
                color: i.isOdd ? const Color(0xFFFAFBFD) : AppColors.surface,
                border: const Border(
                  top: BorderSide(color: AppColors.hairline),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      measurementFieldLabel(rows[i].key),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.mutedText,
                      ),
                    ),
                  ),
                  Text.rich(
                    TextSpan(
                      text: numerals(formatMeasurement(rows[i].value), locale),
                      children: [
                        TextSpan(
                          text: ' $unit',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.faintText,
                          ),
                        ),
                      ],
                    ),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The counter's special instructions + fabric (amber card).
class _Instructions extends StatelessWidget {
  const _Instructions({required this.card});

  final JobCard card;

  @override
  Widget build(BuildContext context) {
    final empty = card.instructions.isEmpty && card.fabric == null;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBF0),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF0E2B8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.sticky_note_2_outlined,
                size: 18,
                color: AppColors.amberDark,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'job_instructions'.tr(),
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF5A4A12),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          if (empty)
            Text(
              'job_no_instructions'.tr(),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF8A7A44),
              ),
            ),
          for (final line in card.instructions)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(top: 8),
                    decoration: const BoxDecoration(
                      color: AppColors.amber,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      line,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                        color: Color(0xFF6B5D2E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (card.fabric != null)
            Container(
              width: double.infinity,
              margin: EdgeInsets.only(top: card.instructions.isEmpty ? 0 : 2),
              padding: const EdgeInsets.only(top: 10),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFFE8D9A8))),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 13,
                    color: AppColors.amberDark,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${'job_fabric'.tr()}: ${card.fabric}',
                      style: const TextStyle(
                        fontSize: 12,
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
    );
  }
}

/// Workers' notes and issue reports, newest first.
class _NotesList extends StatelessWidget {
  const _NotesList({required this.card, required this.locale});

  final JobCard card;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'job_notes_title'.tr().toUpperCase(),
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
              color: AppColors.faintText,
            ),
          ),
          for (final n in card.notes) ...[
            const SizedBox(height: 11),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: n.kind == GarmentNoteKind.issue
                        ? const Color(0xFFFCECEA)
                        : const Color(0xFFEEF2FA),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    n.kind == GarmentNoteKind.issue
                        ? Icons.flag_outlined
                        : Icons.sticky_note_2_outlined,
                    size: 16,
                    color: n.kind == GarmentNoteKind.issue
                        ? _red
                        : AppColors.navy,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        n.kind == GarmentNoteKind.issue
                            ? [
                                issueTypeLabel(n.issueType!),
                                if (n.body != null) n.body!,
                              ].join(' — ')
                            : n.body ?? '',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: n.kind == GarmentNoteKind.issue
                              ? _red
                              : AppColors.ink,
                        ),
                      ),
                      Text(
                        '${n.authorName} · ${formatDayMonth(n.createdAt, locale)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.faintText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

String issueTypeLabel(GarmentIssueType t) => switch (t) {
  GarmentIssueType.fabricShortage => 'job_issue_fabric_shortage',
  GarmentIssueType.measurementUnclear => 'job_issue_measurement',
  GarmentIssueType.fabricDamage => 'job_issue_fabric_damage',
  GarmentIssueType.machineProblem => 'job_issue_machine',
  GarmentIssueType.other => 'job_issue_other',
}.tr();

class _StageCard extends StatelessWidget {
  const _StageCard({required this.stage, required this.locale});

  final OrderStatus stage;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    final colors = stage.colors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'job_stage_title'.tr().toUpperCase(),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: AppColors.faintText,
                  ),
                ),
              ),
              Container(
                key: const Key('job-stage-chip'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colors.chipBackground,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: colors.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      stage.labelKey.tr(),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.chipText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          JobStepper(stage: stage, locale: locale),
        ],
      ),
    );
  }
}

/// Cutting → Stitching → Trial → Ready: done green, current indigo, rest numbered.
class JobStepper extends StatelessWidget {
  const JobStepper({required this.stage, required this.locale, super.key});

  final OrderStatus stage;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    // Booked: nothing started; Delivered: everything done.
    final idx = stage == OrderStatus.delivered
        ? jobStepperStages.length
        : jobStepperStages.indexOf(stage);
    final children = <Widget>[];
    for (var i = 0; i < jobStepperStages.length; i++) {
      final done = idx >= 0 && i < idx;
      final on = i == idx;
      children.add(
        SizedBox(
          width: 58,
          child: Column(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: done
                      ? _green
                      : on
                      ? _indigo
                      : AppColors.surface,
                  border: done || on
                      ? null
                      : Border.all(color: const Color(0xFFD5DBE6), width: 2),
                  boxShadow: on
                      ? [
                          BoxShadow(
                            color: _indigo.withValues(alpha: 0.14),
                            spreadRadius: 4,
                          ),
                        ]
                      : null,
                ),
                child: Center(
                  child: done
                      ? const Icon(Icons.check, size: 16, color: Colors.white)
                      : on
                      ? Container(
                          width: 9,
                          height: 9,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                        )
                      : Text(
                          numerals(i + 1, locale),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.faintText,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  jobStepperStages[i].labelKey.tr(),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: on
                        ? FontWeight.w800
                        : done
                        ? FontWeight.w700
                        : FontWeight.w600,
                    color: on
                        ? AppColors.ink
                        : done
                        ? _green
                        : AppColors.faintText,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      if (i < jobStepperStages.length - 1) {
        children.add(
          Expanded(
            child: Container(
              height: 2.5,
              margin: const EdgeInsets.only(top: 14),
              decoration: BoxDecoration(
                color: idx >= 0 && i < idx ? _green : const Color(0xFFE2E7F0),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        );
      }
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

/// The primary button's label for the garment's current stage.
String jobPrimaryLabel(OrderStatus stage) => switch (stage) {
  OrderStatus.booked => 'job_start'.tr(
    namedArgs: {'stage': OrderStatus.cutting.labelKey.tr()},
  ),
  OrderStatus.cutting || OrderStatus.stitching => 'job_mark_done'.tr(
    namedArgs: {'stage': stage.labelKey.tr()},
  ),
  OrderStatus.trial => 'job_trial_outcome'.tr(),
  OrderStatus.ready || OrderStatus.delivered => '${stage.labelKey.tr()} ✓',
  OrderStatus.cancelled => 'job_cancelled'.tr(),
};

class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.card,
    required this.onAdvance,
    required this.onNote,
    required this.onIssue,
  });

  final JobCard card;
  final VoidCallback onAdvance;
  final VoidCallback onNote;
  final VoidCallback onIssue;

  @override
  Widget build(BuildContext context) {
    final stage = card.stage;
    final canAdvance = switch (stage) {
      OrderStatus.booked ||
      OrderStatus.cutting ||
      OrderStatus.stitching ||
      OrderStatus.trial => true,
      _ => false,
    };
    final finished =
        stage == OrderStatus.ready || stage == OrderStatus.delivered;
    final open = stage != OrderStatus.cancelled;

    Widget secondary({
      required Key key,
      required IconData icon,
      required String label,
      required Color color,
      required Color border,
      required VoidCallback onTap,
    }) => Expanded(
      child: SizedBox(
        height: 48,
        child: OutlinedButton(
          key: key,
          onPressed: open ? onTap : null,
          style: OutlinedButton.styleFrom(
            foregroundColor: color,
            side: BorderSide(color: border, width: 1.5),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                Icon(icon, size: 18),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  secondary(
                    key: const Key('job-add-note'),
                    icon: Icons.sticky_note_2_outlined,
                    label: 'job_add_note'.tr(),
                    color: AppColors.navy,
                    border: AppColors.hairline,
                    onTap: onNote,
                  ),
                  const SizedBox(width: 10),
                  secondary(
                    key: const Key('job-report-issue'),
                    icon: Icons.flag_outlined,
                    label: 'job_report_issue'.tr(),
                    color: _red,
                    border: const Color(0xFFF3C6C2),
                    onTap: onIssue,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  key: const Key('job-advance'),
                  onPressed: canAdvance ? onAdvance : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.amber,
                    foregroundColor: AppColors.navyDark,
                    disabledBackgroundColor: finished
                        ? _green
                        : const Color(0xFFE2E7F0),
                    disabledForegroundColor: finished
                        ? Colors.white
                        : AppColors.mutedText,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        Text(
                          jobPrimaryLabel(stage),
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (canAdvance) ...[
                          const SizedBox(width: 9),
                          const Icon(Icons.arrow_forward, size: 20),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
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

/// "Add a note" sheet; returns the typed text.
class _NoteSheet extends StatefulWidget {
  const _NoteSheet();

  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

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
              'job_note_title'.tr(),
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('job-note-field'),
              controller: _text,
              autofocus: true,
              minLines: 3,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 15.5, color: AppColors.ink),
              decoration: InputDecoration(
                hintText: 'job_note_hint'.tr(),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: const BorderSide(
                    color: AppColors.hairline,
                    width: 1.5,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: const BorderSide(
                    color: AppColors.navy,
                    width: 1.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 54,
              child: FilledButton(
                key: const Key('job-note-save'),
                onPressed: _text.text.trim().isEmpty
                    ? null
                    : () => Navigator.of(context).pop(_text.text),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.navy,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                child: Text(
                  'job_note_save'.tr(),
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
    );
  }
}

/// "Report an issue" sheet; returns the chosen issue type.
class _IssueSheet extends StatefulWidget {
  const _IssueSheet();

  @override
  State<_IssueSheet> createState() => _IssueSheetState();
}

class _IssueSheetState extends State<_IssueSheet> {
  GarmentIssueType? _picked;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Grabber(),
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: _red.withValues(alpha: 0.09),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(
                    Icons.warning_amber_rounded,
                    size: 20,
                    color: _red,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'job_issue_title'.tr(),
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      Text(
                        'job_issue_sub'.tr(),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in GarmentIssueType.values)
                  _IssueChip(
                    key: Key('job-issue-${t.name}'),
                    label: issueTypeLabel(t),
                    selected: _picked == t,
                    onTap: () => setState(() => _picked = t),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 54,
              child: FilledButton(
                key: const Key('job-issue-submit'),
                onPressed: _picked == null
                    ? null
                    : () => Navigator.of(context).pop(_picked),
                style: FilledButton.styleFrom(
                  backgroundColor: _red,
                  disabledBackgroundColor: _red.withValues(alpha: 0.45),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                child: Text(
                  'job_issue_submit'.tr(),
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
    );
  }
}

class _IssueChip extends StatelessWidget {
  const _IssueChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFFCECEA) : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(
          color: selected ? _red : AppColors.hairline,
          width: 1.5,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: selected ? _red : AppColors.mutedText,
            ),
          ),
        ),
      ),
    );
  }
}
