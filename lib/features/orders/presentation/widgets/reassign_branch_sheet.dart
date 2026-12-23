import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/colors.dart';
import '../../../branches/domain/entities/branch_entity.dart';

/// Admin "Reassign to branch" sheet; pops the chosen branch (never the current one).
Future<BranchEntity?> showReassignBranchSheet(
  BuildContext context, {
  required String orderNo,
  required String currentBranchId,
  required List<BranchEntity> branches,
  required String lang,
}) {
  return showModalBottomSheet<BranchEntity>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    barrierColor: const Color(0x800F172A),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        18,
        10,
        18,
        18 + MediaQuery.paddingOf(ctx).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 5,
              margin: const EdgeInsets.only(top: 4, bottom: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFD5DBE6),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Text(
            'orders_reassign'.tr(),
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'orders_reassign_sub'.tr(namedArgs: {'id': orderNo}),
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: AppColors.mutedText,
            ),
          ),
          const SizedBox(height: 16),
          for (final b in branches.where((b) => b.isActive)) ...[
            _BranchRow(
              name: b.name(lang),
              current: b.id == currentBranchId,
              onTap: () {
                if (b.id != currentBranchId) Navigator.of(ctx).pop(b);
              },
            ),
            const SizedBox(height: 9),
          ],
        ],
      ),
    ),
  );
}

class _BranchRow extends StatelessWidget {
  const _BranchRow({
    required this.name,
    required this.current,
    required this.onTap,
  });

  final String name;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: current ? const Color(0xFFEEF2FA) : AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: current ? AppColors.navy : AppColors.hairline,
              width: 1.5,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: current ? AppColors.navy : const Color(0xFFEEF1F6),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.storefront_outlined,
                  size: 20,
                  color: current ? Colors.white : AppColors.navy,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              if (current)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    border: Border.all(color: AppColors.hairline),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'detail_current'.tr(),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                )
              else
                const Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: AppColors.faintText,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
