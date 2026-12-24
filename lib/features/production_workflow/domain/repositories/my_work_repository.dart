import '../entities/completed_job.dart';

/// A worker's finished production work (My Work).
abstract interface class MyWorkRepository {
  /// Every cutting/stitching assignment [workerId] has completed.
  Future<List<CompletedJob>> getCompletedJobs(String workerId);
}
