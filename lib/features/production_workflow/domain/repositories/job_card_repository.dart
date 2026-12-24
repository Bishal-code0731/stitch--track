import '../../../../core/database/enums.dart';
import '../entities/job_card.dart';

abstract interface class JobCardRepository {
  /// Null when the garment doesn't exist.
  Future<JobCard?> getJobCard(String orderItemId);

  /// Saves a worker's note (trimmed; blank notes are ignored).
  Future<void> addNote({
    required String orderItemId,
    required String authorId,
    required String body,
  });

  /// Flags the garment to the counter.
  Future<void> reportIssue({
    required String orderItemId,
    required String authorId,
    required GarmentIssueType type,
    String? body,
  });
}
