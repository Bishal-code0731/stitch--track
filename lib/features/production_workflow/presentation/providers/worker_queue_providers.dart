import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/local/local_garment_scan_repository.dart';
import '../../data/local/local_job_card_repository.dart';
import '../../data/local/local_my_work_repository.dart';
import '../../data/local/local_stage_transition_service.dart';
import '../../data/local/local_worker_queue_repository.dart';
import '../../domain/entities/completed_job.dart';
import '../../domain/entities/worker_job.dart';
import '../../domain/entities/job_card.dart';
import '../../domain/repositories/garment_scan_repository.dart';
import '../../domain/repositories/job_card_repository.dart';
import '../../domain/repositories/my_work_repository.dart';
import '../../domain/repositories/worker_queue_repository.dart';
import '../../domain/services/stage_transition_service.dart';

final workerQueueRepositoryProvider = Provider<WorkerQueueRepository>((ref) {
  return LocalWorkerQueueRepository(ref.watch(appDatabaseProvider));
});

/// The signed-in worker's queue (empty when signed out).
final myWorkerQueueProvider = FutureProvider.autoDispose<List<WorkerJob>>((
  ref,
) async {
  final user = ref.watch(authSessionProvider).value;
  if (user == null) return const [];
  return ref.watch(workerQueueRepositoryProvider).getQueue(user.id);
});

/// Barcode → garment lookup shared by the camera scan and manual entry.
final garmentScanRepositoryProvider = Provider<GarmentScanRepository>((ref) {
  return LocalGarmentScanRepository(ref.watch(appDatabaseProvider));
});

/// The one stage-change path (scan, Job Card, dispatch).
final stageTransitionServiceProvider = Provider<StageTransitionService>((ref) {
  return LocalStageTransitionService(ref.watch(appDatabaseProvider));
});

final jobCardRepositoryProvider = Provider<JobCardRepository>((ref) {
  return LocalJobCardRepository(ref.watch(appDatabaseProvider));
});

/// One garment's Job Card; invalidate after a stage change, note or issue.
final jobCardProvider = FutureProvider.autoDispose.family<JobCard?, String>(
  (ref, orderItemId) =>
      ref.watch(jobCardRepositoryProvider).getJobCard(orderItemId),
);

/// The worker's finished cutting/stitching work (My Work).
final myWorkRepositoryProvider = Provider<MyWorkRepository>((ref) {
  return LocalMyWorkRepository(ref.watch(appDatabaseProvider));
});

/// The signed-in worker's completed jobs, newest first.
final myCompletedJobsProvider = FutureProvider.autoDispose<List<CompletedJob>>((
  ref,
) async {
  final user = ref.watch(authSessionProvider).value;
  if (user == null) return const [];
  return ref.watch(myWorkRepositoryProvider).getCompletedJobs(user.id);
});
