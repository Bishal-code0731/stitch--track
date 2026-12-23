import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../../core/database/enums.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/numerals.dart';
import '../screens/new_order_measurements_screen.dart'
    show measurementFieldLabel;

/// `40` for whole numbers, `40.5` otherwise.
String formatMeasurement(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// 3-column measurement tiles (label + value + unit), used on Order Detail and Customer Profile.
class MeasurementGrid extends StatelessWidget {
  const MeasurementGrid({
    required this.values,
    required this.unit,
    required this.locale,
    super.key,
  });

  final Map<String, double> values;
  final GarmentUnit unit;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    final unitLabel =
        (unit == GarmentUnit.inch ? 'measure_in_abbr' : 'measure_cm_abbr').tr();
    if (values.isEmpty) {
      return Text(
        'detail_no_measure'.tr(),
        style: const TextStyle(color: AppColors.faintText),
      );
    }
    return LayoutBuilder(
      builder: (_, c) {
        final w = (c.maxWidth - 16) / 3;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in values.entries)
              Container(
                width: w,
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      measurementFieldLabel(e.key),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.mutedText,
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        text: numerals(formatMeasurement(e.value), locale),
                        children: [
                          TextSpan(
                            text: ' $unitLabel',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.faintText,
                            ),
                          ),
                        ],
                      ),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
