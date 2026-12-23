import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../data/local/local_shop_profile_repository.dart';
import '../../domain/entities/shop_profile_entity.dart';
import '../../domain/repositories/shop_profile_repository.dart';

final shopProfileRepositoryProvider = Provider<ShopProfileRepository>((ref) {
  return LocalShopProfileRepository(ref.watch(appDatabaseProvider));
});

final shopProfileProvider = FutureProvider<ShopProfileEntity?>((ref) {
  return ref.watch(shopProfileRepositoryProvider).get();
});
