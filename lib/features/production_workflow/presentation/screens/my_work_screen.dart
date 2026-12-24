import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/enums.dart';
import '../../../../core/i18n/locale_provider.dart';
import '../../../../core/providers/active_branch_provider.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/utils/numerals.dart';
import '../../../../core/widgets/navy_screen_header.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../branches/presentation/providers/branch_providers.dart';
import '../../domain/entities/completed_job.dart';
import '../providers/worker_queue_providers.dart';

const _blue = Color(0xFF2563EB);
const _blueBg = Color(0xFFE4EDFC);
const _indigo = Color(0xFF5B47C7);
const _indigoBg = Color(0xFFECE9FB);
const _green = Color(0xFF16A34A);

/// Worker tab "My work" (built to `Worker My Work (P5).html`): completed
/// count, cut/stitched split and day streak for today / this week / this
/// month, plus the completed history grouped by day.
class MyWorkScreen extends ConsumerStatefulWidget {
  const MyWorkScreen({super.key, this.clock});

  /// Injectable "now" for tests.
  final DateTime Function()? clock;

  @override
  ConsumerState<MyWorkScreen> createState() => _MyWorkScreenState();
}

class _MyWorkScreenState extends ConsumerState<MyWorkScreen> {
  WorkPeriod _period = WorkPeriod.today;

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final lang = locale.languageCode;
    final user = ref.watch(authSessionProvider).value;

    // Sub-line: worker · branch, like Worker Home.
    final activeId = ref.watch(activeBranchProvider);
    final branches = ref.watch(branchesProvider).value ?? const [];
    final branchId =
        activeId ??
        ((user?.branchIds.isNotEmpty ?? false) ? user!.branchIds.first : null);
    final branchName = branches
        .where((b) => b.id == branchId)
        .map((b) => b.name(lang))
        .firstOrNull;

    final async = ref.watch(myCompletedJobsProvider);
    final all = async.value ?? const <CompletedJob>[];
    final now = (widget.clock ?? DateTime.now)();
    final summary = summarizeWork(all, _period, now);
    final groups = groupJobsByDay(jobsInPeriod(all, _period, now));
    final streak = dayStreak(all, now);

    return ColoredBox(
      color: AppColors.background,
      child: Column(
        children: [
          NavyScreenHeader(
            title: 'my_work_title'.tr(),
            subtitle: [
              if (user != null) user.name,
              ?branchName,
            ].join(' · '),
            showBack: false,
            bottom: _PeriodToggle(
              value: _period,
              onChanged: (p) => setState(() => _period = p),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.refresh(myCompletedJobsProvider.future),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  _StatCards(summary: summary, locale: locale),
                  const SizedBox(height: 10),
                  _StreakBar(days: streak, locale: locale),
                  const SizedBox(height: 18),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
                    child: Text(
                      'my_work_history'.tr().toUpperCase(),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: AppColors.faintText,
                      ),
                    ),
                  ),
                  if (async.isLoading && all.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (groups.isEmpty)
                    _Empty()
                  else
                    for (final (day, jobs) in groups)
                      _DayGroup(day: day, jobs: jobs, now: now, locale: locale),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PeriodToggle extends StatelessWidget {
  const _PeriodToggle({required this.value, required this.onChanged});

  final WorkPeriod value;
  final ValueChanged<WorkPeriod> onChanged;

  @override
  Widget build(BuildContext context) {
    String label(WorkPeriod p) => switch (p) {
      WorkPeriod.today => 'my_work_today',
      WorkPeriod.week => 'my_work_week',
      WorkPeriod.month => 'my_work_month',
    }.tr();
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 16),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (final p in WorkPeriod.values)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: p.index == 0 ? 0 : 6),
                child: Material(
                  color: p == value ? AppColors.surface : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  child: InkWell(
                    key: Key('my-work-${p.name}'),
                    borderRadius: BorderRadius.circular(9),
                    onTap: () => onChanged(p),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 9,
                      ),
                      child: Text(
                        label(p),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: p == value
                              ? AppColors.navy
                              : Colors.white.withValues(alpha: 0.8),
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
}

class _StatCards extends StatelessWidget {
  const _StatCards({required this.summary, required this.locale});

  final WorkSummary summary;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    Widget small({
      required Key key,
      required IconData icon,
      required Color color,
      required Color bg,
      required int value,
      required String label,
    }) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 15, color: color),
            ),
            const SizedBox(width: 8),
            Text(
              numerals(value, locale),
              key: key,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.mutedText,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 6,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(
                color: AppColors.navy,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x331F3864),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.check,
                        size: 15,
                        color: Colors.white.withValues(alpha: 0.75),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'my_work_completed'.tr(),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.75),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    numerals(summary.completed, locale),
                    key: const Key('my-work-completed'),
                    style: const TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                      color: Colors.white,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 5,
            child: Column(
              children: [
                small(
                  key: const Key('my-work-cut'),
                  icon: Icons.content_cut,
                  color: _blue,
                  bg: _blueBg,
                  value: summary.cut,
                  label: 'my_work_cut'.tr(),
                ),
                const SizedBox(height: 10),
                small(
                  key: const Key('my-work-stitched'),
                  icon: Icons.gesture,
                  color: _indigo,
                  bg: _indigoBg,
                  value: summary.stitched,
                  label: 'my_work_stitched'.tr(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StreakBar extends StatelessWidget {
  const _StreakBar({required this.days, required this.locale});

  final int days;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6E6),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFF3E2B8)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.local_fire_department,
            size: 18,
            color: AppColors.amberDark,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${numerals(days, locale)} ${'my_work_streak'.tr()}',
              key: const Key('my-work-streak'),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppColors.amberDark,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.inventory_2_outlined,
            size: 28,
            color: AppColors.faintText,
          ),
          const SizedBox(height: 8),
          Text(
            'my_work_none'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.mutedText,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayGroup extends StatelessWidget {
  const _DayGroup({
    required this.day,
    required this.jobs,
    required this.now,
    required this.locale,
  });

  final DateTime day;
  final List<CompletedJob> jobs;
  final DateTime now;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    final today = dayOf(now);
    final diff = today.difference(day).inDays;
    final date = formatDayMonth(day, locale);
    final label = switch (diff) {
      0 => '${'my_work_today'.tr()} · $date',
      1 => '${'my_work_yesterday'.tr()} · $date',
      _ => date,
    };
    final lang = locale.languageCode;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.mutedText,
              ),
            ),
          ),
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Column(
              children: [
                for (final (i, j) in jobs.indexed)
                  _JobRow(
                    key: Key('my-work-job-${j.assignmentId}'),
                    job: j,
                    lang: lang,
                    locale: locale,
                    divider: i > 0,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _JobRow extends StatelessWidget {
  const _JobRow({
    required this.job,
    required this.lang,
    required this.locale,
    required this.divider,
    super.key,
  });

  final CompletedJob job;
  final String lang;
  final Locale locale;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final cut = job.stage == OrderStatus.cutting;
    final color = cut ? _blue : _indigo;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        border: divider
            ? const Border(top: BorderSide(color: AppColors.hairline))
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: cut ? _blueBg : _indigoBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              cut ? Icons.content_cut : Icons.gesture,
              size: 19,
              color: color,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  job.garment(lang),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: job.orderNo,
                        style: const TextStyle(color: AppColors.navy),
                      ),
                      const TextSpan(
                        text: '  ·  ',
                        style: TextStyle(color: Color(0xFFC7CEDA)),
                      ),
                      TextSpan(
                        text: (cut ? 'my_work_cut' : 'my_work_stitched').tr(),
                        style: TextStyle(color: color),
                      ),
                    ],
                  ),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(
                  color: Color(0xFFE2F4E9),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, size: 14, color: _green),
              ),
              const SizedBox(height: 3),
              Text(
                formatClock(job.completedAt, locale),
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.faintText,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
