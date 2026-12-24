import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/local/local_garment_scan_repository.dart';
import '../../data/local/local_worker_queue_repository.dart';
import '../../domain/entities/worker_job.dart';
import '../../domain/repositories/garment_scan_repository.dart';
import '../../domain/repositories/worker_queue_repository.dart';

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
