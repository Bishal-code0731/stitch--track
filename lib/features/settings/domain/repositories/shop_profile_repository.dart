import '../entities/shop_profile_entity.dart';

abstract interface class ShopProfileRepository {
  /// The single shop profile, or null before setup.
  Future<ShopProfileEntity?> get();

  Future<void> save(ShopProfileEntity profile);
}
