import '../entities/worker_job.dart';

abstract interface class WorkerQueueRepository {
  /// The worker's open (not completed) assignments on garments still in
  /// production, sorted by due date (see [sortWorkerQueue]).
  Future<List<WorkerJob>> getQueue(String workerId);
}
