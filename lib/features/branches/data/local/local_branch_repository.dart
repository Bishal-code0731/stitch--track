import '../../../../core/database/app_database.dart';
import '../../domain/entities/branch_entity.dart';
import '../../domain/repositories/branch_repository.dart';

/// Drift-backed [BranchRepository].
class LocalBranchRepository implements BranchRepository {
  LocalBranchRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<BranchEntity>> getAll() async {
    final rows = await _db.branchDao.getAll()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return rows.map(_toEntity).toList();
  }

  @override
  Future<BranchEntity?> getById(String id) async {
    final row = await _db.branchDao.getById(id);
    return row == null ? null : _toEntity(row);
  }

  static BranchEntity _toEntity(Branch r) => BranchEntity(
    id: r.id,
    nameEn: r.nameEn,
    nameNe: r.nameNe,
    addressEn: r.addressEn,
    addressNe: r.addressNe,
    contactPhone: r.contactPhone,
    isActive: r.isActive,
    createdAt: r.createdAt,
  );
}
