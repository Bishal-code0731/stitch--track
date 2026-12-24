import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/enums.dart';
import '../../../../core/i18n/locale_provider.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/utils/numerals.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/navy_screen_header.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../orders/domain/entities/measurement_utils.dart';
import '../../../orders/presentation/screens/new_order_measurements_screen.dart'
    show measurementFieldLabel;
import '../../../orders/presentation/widgets/measurement_grid.dart'
    show formatMeasurement;
import '../../domain/entities/job_card.dart';
import '../../domain/services/stage_transition_service.dart';
import '../providers/worker_queue_providers.dart';

const _green = Color(0xFF16A34A);
const _greenDark = Color(0xFF15803D);
const _greenBg = Color(0xFFE2F4E9);
const _greenLine = Color(0xFFA8E0BC);
const _amberBg = Color(0xFFFFF4DC);
const _amberLine = Color(0xFFF0DFA8);

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Records a garment's fitting (built to `Trial Outcome.html`): Fit OK →
/// Ready, or Needs alteration → back to Stitching with notes and a new trial
/// date. Corrected measurements are saved either way. Pops `true` once saved.
class TrialOutcomeScreen extends ConsumerWidget {
  const TrialOutcomeScreen({required this.orderItemId, super.key});

  final String orderItemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(jobCardProvider(orderItemId));
    final card = async.value;
    final locale = localeFromCode(context.locale.languageCode);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          NavyScreenHeader(
            title: 'trial_title'.tr(),
            subtitle: card?.trialDate == null
                ? null
                : 'trial_on'.tr(
                    namedArgs: {
                      'date': formatShortDate(card!.trialDate!, locale),
                    },
                  ),
          ),
          Expanded(
            child: switch (async) {
              AsyncValue(:final value?) when value.stage == OrderStatus.trial =>
                _TrialForm(card: value),
              AsyncValue(value: _?) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'trial_not_at_trial'.tr(),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              AsyncValue(hasError: true) => Center(
                child: Text('state_error_message'.tr()),
              ),
              AsyncValue(isLoading: false) => Center(
                child: Text('job_not_found'.tr()),
              ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ],
      ),
    );
  }
}

class _TrialForm extends ConsumerStatefulWidget {
  const _TrialForm({required this.card});

  final JobCard card;

  @override
  ConsumerState<_TrialForm> createState() => _TrialFormState();
}

class _TrialFormState extends ConsumerState<_TrialForm> {
  TrialOutcome _outcome = TrialOutcome.fitOk;
  late Map<String, double> _values = {...widget.card.measurements};
  final _notes = TextEditingController();
  late final DateTime _today = _day(DateTime.now());
  late DateTime _trialDate = _today.add(const Duration(days: 3));
  late DateTime _deliveryDate = _day(widget.card.dueDate);
  bool _saving = false;

  bool get _alter => _outcome == TrialOutcome.needsAlteration;

  int get _editedCount => _values.entries
      .where((e) => widget.card.measurements[e.key] != e.value)
      .length;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  /// A few quick picks around [anchor], always including [selected].
  List<DateTime> _options(DateTime anchor, DateTime selected) {
    final set = <DateTime>{
      for (var i = 0; i < 4; i++) anchor.add(Duration(days: i)),
      selected,
    };
    return set.toList()..sort();
  }

  Future<void> _pickDate({required bool trial}) async {
    final current = trial ? _trialDate : _deliveryDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: current.isBefore(_today) ? _today : current,
      firstDate: _today,
      lastDate: _today.add(const Duration(days: 365)),
      locale: context.locale,
    );
    if (picked == null) return;
    setState(() => trial ? _trialDate = picked : _deliveryDate = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final lang = context.locale.languageCode;
    try {
      final user = await ref.read(authSessionProvider.future);
      if (user == null) return;
      final edited = _editedCount > 0;
      await ref
          .read(stageTransitionServiceProvider)
          .recordTrialOutcome(
            orderItemId: widget.card.orderItemId,
            outcome: _outcome,
            changedBy: user.id,
            measurements: edited ? _values : null,
            notes: _alter ? _notes.text : null,
            newTrialDate: _alter ? _trialDate : null,
            deliveryDate: !_alter && _deliveryDate != _day(widget.card.dueDate)
                ? _deliveryDate
                : null,
            lang: lang,
          );
      // The Job Card refreshes itself on pop(true); reloading it here would
      // swap this form out (no longer at Trial) before it can pop.
      ref.invalidate(myWorkerQueueProvider);
      ref.invalidate(myCompletedJobsProvider);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: AppColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (_) => _SuccessSheet(alter: _alter, trialDate: _trialDate),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on Exception {
      if (mounted) showAppToast(context, 'state_error_message'.tr());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final lang = context.locale.languageCode;
    final locale = localeFromCode(lang);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              _GarmentRow(card: card, lang: lang),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 12),
                child: Text(
                  'trial_question'.tr(),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
              ),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _OutcomeCard(
                        key: const Key('trial-ok'),
                        selected: !_alter,
                        icon: Icons.check_circle_outline,
                        title: 'trial_ok'.tr(),
                        subtitle: 'trial_ok_sub'.tr(),
                        color: _green,
                        titleColor: _greenDark,
                        background: _greenBg,
                        onTap: () =>
                            setState(() => _outcome = TrialOutcome.fitOk),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _OutcomeCard(
                        key: const Key('trial-alter'),
                        selected: _alter,
                        icon: Icons.content_cut,
                        title: 'trial_alter'.tr(),
                        subtitle: 'trial_alter_sub'.tr(),
                        color: AppColors.amberDark,
                        titleColor: AppColors.amberDark,
                        background: _amberBg,
                        onTap: () => setState(
                          () => _outcome = TrialOutcome.needsAlteration,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _MeasurementEditor(
                original: card.measurements,
                values: _values,
                unit: card.unit,
                locale: locale,
                onChanged: (id, v) => setState(() => _values[id] = v),
                onReset: () => setState(() => _values = {...card.measurements}),
              ),
              const SizedBox(height: 14),
              if (_alter) ...[
                _SectionLabel(
                  icon: Icons.sticky_note_2_outlined,
                  text: 'trial_alter_notes'.tr(),
                ),
                TextField(
                  key: const Key('trial-notes'),
                  controller: _notes,
                  minLines: 3,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(fontSize: 15, color: AppColors.ink),
                  decoration: InputDecoration(
                    hintText: 'trial_alter_hint'.tr(),
                    filled: true,
                    fillColor: AppColors.surface,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: AppColors.hairline,
                        width: 1.5,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: AppColors.navy,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _SectionLabel(
                  icon: Icons.calendar_today_outlined,
                  text: 'trial_new_date'.tr(),
                ),
                _DateChips(
                  keyPrefix: 'trial-date',
                  options: _options(
                    _today.add(const Duration(days: 1)),
                    _trialDate,
                  ),
                  selected: _trialDate,
                  locale: locale,
                  activeColor: AppColors.amber,
                  activeBorder: AppColors.amberDark,
                  activeText: AppColors.navyDark,
                  onPick: (d) => setState(() => _trialDate = d),
                  onMore: () => _pickDate(trial: true),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _greenBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _greenLine),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: _green,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(
                          Icons.check,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'trial_ok_msg'.tr(),
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: _greenDark,
                              ),
                            ),
                            Text(
                              'trial_ok_msg_sub'.tr(),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1F9D55),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _SectionLabel(
                  icon: Icons.local_shipping_outlined,
                  text: 'trial_delivery_date'.tr(),
                ),
                _DateChips(
                  keyPrefix: 'delivery-date',
                  options: _options(_today, _deliveryDate),
                  selected: _deliveryDate,
                  locale: locale,
                  activeColor: AppColors.navy,
                  activeBorder: AppColors.navy,
                  activeText: Colors.white,
                  onPick: (d) => setState(() => _deliveryDate = d),
                  onMore: () => _pickDate(trial: false),
                ),
              ],
            ],
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.hairline)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  key: const Key('trial-save'),
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: _alter ? AppColors.amber : _green,
                    foregroundColor: _alter ? AppColors.navyDark : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        Icon(
                          _alter
                              ? Icons.content_cut
                              : Icons.local_shipping_outlined,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          (_alter ? 'trial_save_alter' : 'trial_mark_ready')
                              .tr(),
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Icon(Icons.arrow_forward, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GarmentRow extends StatelessWidget {
  const _GarmentRow({required this.card, required this.lang});

  final JobCard card;
  final String lang;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFFECE9FB),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.sell_outlined,
              size: 22,
              color: Color(0xFF5B47C7),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  card.garment(lang),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                Text(
                  '${card.orderNo} · ${card.customerName}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.mutedText,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OutcomeCard extends StatelessWidget {
  const _OutcomeCard({
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.titleColor,
    required this.background,
    required this.onTap,
    super.key,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final Color titleColor;
  final Color background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? background : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
        side: BorderSide(
          color: selected ? color : AppColors.hairline,
          width: 2,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(17),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 15, 12, 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: selected ? color : const Color(0xFFEEF1F6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      icon,
                      size: 24,
                      color: selected ? Colors.white : AppColors.faintText,
                    ),
                  ),
                  const Spacer(),
                  if (selected)
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check,
                        size: 14,
                        color: Colors.white,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: selected ? titleColor : AppColors.ink,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected ? color : AppColors.faintText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two-column ± steppers over the garment's measurements; edited values
/// turn amber with a "was …" hint.
class _MeasurementEditor extends StatelessWidget {
  const _MeasurementEditor({
    required this.original,
    required this.values,
    required this.unit,
    required this.locale,
    required this.onChanged,
    required this.onReset,
  });

  final Map<String, double> original;
  final Map<String, double> values;
  final GarmentUnit unit;
  final Locale locale;
  final void Function(String id, double value) onChanged;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final unitLabel =
        (unit == GarmentUnit.inch ? 'measure_in_abbr' : 'measure_cm_abbr').tr();
    final step = stepFor(unit);
    final anyEdited = values.entries.any((e) => original[e.key] != e.value);
    final ids = original.keys.toList();
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.straighten, size: 19, color: AppColors.navy),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'trial_measurements'.tr(),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
              ),
              if (anyEdited)
                TextButton.icon(
                  key: const Key('trial-reset'),
                  onPressed: onReset,
                  icon: const Icon(Icons.undo, size: 14),
                  label: Text('trial_reset'.tr()),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.navy,
                    backgroundColor: const Color(0xFFF4F6FA),
                    visualDensity: VisualDensity.compact,
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 13),
            child: Text(
              (ids.isEmpty ? 'detail_no_measure' : 'trial_measure_sub').tr(),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.faintText,
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, box) {
              final w = (box.maxWidth - 11) / 2;
              return Wrap(
                spacing: 11,
                runSpacing: 11,
                children: [
                  for (final id in ids)
                    SizedBox(
                      width: w,
                      child: _FieldStepper(
                        id: id,
                        value: values[id]!,
                        original: original[id]!,
                        step: step,
                        unitLabel: unitLabel,
                        locale: locale,
                        onChanged: (v) => onChanged(id, v),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _FieldStepper extends StatelessWidget {
  const _FieldStepper({
    required this.id,
    required this.value,
    required this.original,
    required this.step,
    required this.unitLabel,
    required this.locale,
    required this.onChanged,
  });

  final String id;
  final double value;
  final double original;
  final double step;
  final String unitLabel;
  final Locale locale;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final edited = value != original;
    Widget button(IconData icon, Key key, double next) => SizedBox(
      width: 38,
      height: 42,
      child: Material(
        color: AppColors.surface,
        child: InkWell(
          key: key,
          onTap: () => onChanged((next * 100).round() / 100),
          child: Icon(icon, size: 16, color: AppColors.navy),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  measurementFieldLabel(id),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
              ),
              if (edited) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: _amberBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'trial_edited'.tr(),
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.amberDark,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: edited ? const Color(0xFFFFF8E6) : const Color(0xFFF4F6FA),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: edited ? _amberLine : AppColors.hairline),
          ),
          child: Row(
            children: [
              button(
                Icons.remove,
                Key('trial-minus-$id'),
                value - step < 0 ? 0 : value - step,
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    key: Key('trial-value-$id'),
                    TextSpan(
                      text: numerals(formatMeasurement(value), locale),
                      children: [
                        TextSpan(
                          text: ' $unitLabel',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.faintText,
                          ),
                        ),
                      ],
                    ),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: edited ? AppColors.amberDark : AppColors.ink,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              button(Icons.add, Key('trial-plus-$id'), value + step),
            ],
          ),
        ),
        if (edited)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${'trial_was'.tr()} ${numerals(formatMeasurement(original), locale)} $unitLabel',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: AppColors.faintText,
              ),
            ),
          ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 9),
      child: Row(
        children: [
          Icon(icon, size: 15, color: AppColors.faintText),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: AppColors.faintText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A horizontal row of quick date picks plus a calendar button.
class _DateChips extends StatelessWidget {
  const _DateChips({
    required this.keyPrefix,
    required this.options,
    required this.selected,
    required this.locale,
    required this.activeColor,
    required this.activeBorder,
    required this.activeText,
    required this.onPick,
    required this.onMore,
  });

  final String keyPrefix;
  final List<DateTime> options;
  final DateTime selected;
  final Locale locale;
  final Color activeColor;
  final Color activeBorder;
  final Color activeText;
  final ValueChanged<DateTime> onPick;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    Widget chip({
      required Key key,
      required bool on,
      required Widget child,
      required VoidCallback onTap,
    }) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: on ? activeColor : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: on ? activeBorder : AppColors.hairline,
            width: 1.5,
          ),
        ),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
            child: child,
          ),
        ),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (i, d) in options.indexed)
            chip(
              key: Key('$keyPrefix-$i'),
              on: d == selected,
              onTap: () => onPick(d),
              child: Text(
                formatDayMonth(d, locale),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: d == selected ? activeText : AppColors.ink,
                ),
              ),
            ),
          chip(
            key: Key('$keyPrefix-more'),
            on: false,
            onTap: onMore,
            child: const Icon(
              Icons.calendar_month_outlined,
              size: 18,
              color: AppColors.navy,
            ),
          ),
        ],
      ),
    );
  }
}

class _SuccessSheet extends StatelessWidget {
  const _SuccessSheet({required this.alter, required this.trialDate});

  final bool alter;
  final DateTime trialDate;

  @override
  Widget build(BuildContext context) {
    final locale = localeFromCode(context.locale.languageCode);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 5,
              margin: const EdgeInsets.only(top: 4, bottom: 20),
              decoration: BoxDecoration(
                color: const Color(0xFFD5DBE6),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: alter ? _amberBg : _greenBg,
                shape: BoxShape.circle,
              ),
              child: Icon(
                alter ? Icons.content_cut : Icons.check,
                size: alter ? 36 : 42,
                color: alter ? AppColors.amberDark : _green,
              ),
            ),
            const SizedBox(height: 15),
            Text(
              (alter ? 'trial_alter_msg' : 'trial_ok_msg').tr(),
              key: const Key('trial-success'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              alter
                  ? '${'trial_alter_msg_sub'.tr()} · ${formatDayMonth(trialDate, locale)}'
                  : 'trial_ok_msg_sub'.tr(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.mutedText,
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton(
                key: const Key('trial-done'),
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.navy,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                child: Text(
                  'confirm_stage_done'.tr(),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
