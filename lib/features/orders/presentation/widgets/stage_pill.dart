import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../../core/database/enums.dart';
import '../../../../core/theme/colors.dart';

/// Booked isn't in the design's status table; it uses the navy tint the mockups use for "new".
const StatusColor _booked = StatusColor(
  color: AppColors.navy,
  chipBackground: Color(0xFFEEF2FA),
  chipText: AppColors.navy,
);

extension OrderStatusStyle on OrderStatus {
  /// Colour triplet from `docs/03-design-system.md`'s status table.
  StatusColor get colors => switch (this) {
    OrderStatus.booked => _booked,
    OrderStatus.cutting => StatusColors.cutting,
    OrderStatus.stitching => StatusColors.stitching,
    OrderStatus.trial => StatusColors.trial,
    OrderStatus.ready => StatusColors.ready,
    OrderStatus.delivered => StatusColors.delivered,
    OrderStatus.cancelled => StatusColors.overdue,
  };

  /// i18n key, e.g. `stage_cutting`.
  String get labelKey => 'stage_$name';
}

/// Dot + label stage pill (mockup list/detail style).
class StagePill extends StatelessWidget {
  const StagePill({required this.status, this.compact = false, super.key});

  final OrderStatus status;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = status.colors;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 9, vertical: 3),
      decoration: BoxDecoration(
        color: c.chipBackground,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: c.color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          // Never overflows its parent; shrinks with an ellipsis as a last resort.
          Flexible(
            child: Text(
              status.labelKey.tr(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 11 : 11.5,
                fontWeight: FontWeight.w700,
                color: c.chipText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
