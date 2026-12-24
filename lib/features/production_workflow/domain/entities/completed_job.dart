import 'package:flutter/foundation.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/database/enums.dart';

/// Stages that count as a worker's finished production work (My Work).
const Set<OrderStatus> productiveStages = {
  OrderStatus.cutting,
  OrderStatus.stitching,
};

/// One finished cutting/stitching job, from a completed `OrderItemAssignment`.
@immutable
class CompletedJob {
  const CompletedJob({
    required this.assignmentId,
    required this.orderItemId,
    required this.orderNo,
    required this.garmentEn,
    required this.garmentNe,
    required this.stage,
    required this.completedAt,
  });

  final String assignmentId;
  final String orderItemId;
  final String orderNo;
  final String garmentEn;
  final String garmentNe;

  /// [OrderStatus.cutting] or [OrderStatus.stitching].
  final OrderStatus stage;
  final DateTime completedAt;

  String garment(String lang) => lang == 'ne' ? garmentNe : garmentEn;
}

enum WorkPeriod { today, week, month }

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// Where [period] starts relative to [now]: today's midnight, the week's
/// first day ([AppConfig.weekStartDay]), or the 1st of the month.
DateTime workPeriodStart(WorkPeriod period, DateTime now) {
  final today = dayOf(now);
  return switch (period) {
    WorkPeriod.today => today,
    WorkPeriod.week => DateTime(
      today.year,
      today.month,
      today.day - (today.weekday - AppConfig.weekStartDay) % 7,
    ),
    WorkPeriod.month => DateTime(today.year, today.month),
  };
}

/// Jobs finished within [period] (up to now), newest first.
List<CompletedJob> jobsInPeriod(
  Iterable<CompletedJob> jobs,
  WorkPeriod period,
  DateTime now,
) {
  final from = workPeriodStart(period, now);
  return jobs
      .where(
        (j) => !j.completedAt.isBefore(from) && !j.completedAt.isAfter(now),
      )
      .toList()
    ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
}

@immutable
class WorkSummary {
  const WorkSummary({required this.cut, required this.stitched});

  final int cut;
  final int stitched;
  int get completed => cut + stitched;
}

WorkSummary summarizeWork(
  Iterable<CompletedJob> jobs,
  WorkPeriod period,
  DateTime now,
) {
  final inRange = jobsInPeriod(jobs, period, now);
  return WorkSummary(
    cut: inRange.where((j) => j.stage == OrderStatus.cutting).length,
    stitched: inRange.where((j) => j.stage == OrderStatus.stitching).length,
  );
}

/// Consecutive days with at least one finished job, counting back from
/// today — or from yesterday when nothing is done yet today, so a streak
/// isn't lost first thing in the morning.
int dayStreak(Iterable<CompletedJob> jobs, DateTime now) {
  final days = {for (final j in jobs) dayOf(j.completedAt)};
  var day = dayOf(now);
  if (!days.contains(day)) day = DateTime(day.year, day.month, day.day - 1);
  var streak = 0;
  while (days.contains(day)) {
    streak++;
    day = DateTime(day.year, day.month, day.day - 1);
  }
  return streak;
}

/// [jobs] (newest first) split into days, newest day first.
List<(DateTime day, List<CompletedJob> jobs)> groupJobsByDay(
  List<CompletedJob> jobs,
) {
  final out = <(DateTime, List<CompletedJob>)>[];
  for (final j in jobs) {
    final d = dayOf(j.completedAt);
    if (out.isEmpty || out.last.$1 != d) out.add((d, []));
    out.last.$2.add(j);
  }
  return out;
}
