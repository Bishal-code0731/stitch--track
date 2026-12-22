import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/providers/active_branch_provider.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/local/local_branch_repository.dart';
import '../../domain/entities/branch_entity.dart';
import '../../domain/repositories/branch_repository.dart';

final branchRepositoryProvider = Provider<BranchRepository>((ref) {
  return LocalBranchRepository(ref.watch(appDatabaseProvider));
});

/// All branches (active + inactive).
final branchesProvider = FutureProvider<List<BranchEntity>>((ref) {
  return ref.watch(branchRepositoryProvider).getAll();
});

/// Branch id a new record should be written to: the active branch, else the user's first, else the first active branch.
final writeBranchIdProvider = FutureProvider<String?>((ref) async {
  final active = ref.watch(activeBranchProvider);
  if (active != null) return active;
  final user = ref.watch(authSessionProvider).value;
  if (user != null && user.branchIds.isNotEmpty) return user.branchIds.first;
  final branches = await ref.watch(branchesProvider.future);
  for (final b in branches) {
    if (b.isActive) return b.id;
  }
  return null;
});
