import '../entities/branch_entity.dart';

/// Branch data gateway.
abstract interface class BranchRepository {
  /// Every branch, active and inactive, oldest first.
  Future<List<BranchEntity>> getAll();

  Future<BranchEntity?> getById(String id);
}
