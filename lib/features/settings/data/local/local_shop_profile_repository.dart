import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/entities/shop_profile_entity.dart';
import '../../domain/repositories/shop_profile_repository.dart';

/// Drift-backed [ShopProfileRepository] (one row per install).
class LocalShopProfileRepository implements ShopProfileRepository {
  LocalShopProfileRepository(this._db);

  final AppDatabase _db;

  @override
  Future<ShopProfileEntity?> get() async {
    final row = (await _db.shopProfileDao.getAll()).firstOrNull;
    if (row == null) return null;
    return ShopProfileEntity(
      id: row.id,
      shopName: row.shopName,
      address: row.address,
      vatNumber: row.vatNumber,
      invoiceContact: row.invoiceContact,
      logoUrl: row.logoUrl,
    );
  }

  @override
  Future<void> save(ShopProfileEntity p) => _db.shopProfileDao.insertRow(
    ShopProfilesCompanion.insert(
      id: p.id,
      shopName: p.shopName,
      address: p.address,
      vatNumber: p.vatNumber,
      invoiceContact: p.invoiceContact,
      logoUrl: Value(p.logoUrl),
    ),
  );
}
