import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/database/enums.dart';
import '../../../../core/i18n/locale_provider.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/numerals.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/navy_screen_header.dart';
import '../../../orders/domain/entities/order_entity.dart';
import '../../../orders/presentation/providers/order_wizard_provider.dart';
import '../../../orders/presentation/widgets/measurement_grid.dart';
import '../../../orders/presentation/widgets/stage_pill.dart';
import '../../domain/entities/customer_entity.dart';
import '../providers/customer_profile_provider.dart';

const _waGreen = Color(0xFF25D366);
const _amber = Color(0xFFE0A800);
const _tint = Color(0xFFEEF2FA);

/// Customer Profile (built to `Customer Profile (C1).html`): identity, stats,
/// Orders / Measurements / Details tabs, call + WhatsApp, "New order" shortcut.
class CustomerProfileScreen extends ConsumerStatefulWidget {
  const CustomerProfileScreen({required this.customerId, super.key});

  final String customerId;

  @override
  ConsumerState<CustomerProfileScreen> createState() =>
      _CustomerProfileScreenState();
}

enum _Tab { orders, measurements, details }

class _CustomerProfileScreenState extends ConsumerState<CustomerProfileScreen> {
  _Tab _tab = _Tab.orders;

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider).languageCode;
    final locale = localeFromCode(lang);
    final async = ref.watch(customerProfileProvider(widget.customerId));
    return Scaffold(
      backgroundColor: AppColors.background,
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (p) {
          if (p == null) {
            return Column(
              children: [
                NavyScreenHeader(title: 'cust_title'.tr()),
                Expanded(child: Center(child: Text('cust_not_found'.tr()))),
              ],
            );
          }
          return Column(
            children: [
              NavyScreenHeader(
                title: 'cust_title'.tr(),
                bottom: _Identity(profile: p, locale: locale),
              ),
              _Tabs(tab: _tab, onTap: (t) => setState(() => _tab = t)),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(customerProfileProvider(widget.customerId));
                    await ref.read(
                      customerProfileProvider(widget.customerId).future,
                    );
                  },
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    children: [
                      switch (_tab) {
                        _Tab.orders => _OrdersTab(profile: p, lang: lang),
                        _Tab.measurements => _MeasurementsTab(
                          profile: p,
                          lang: lang,
                        ),
                        _Tab.details => _DetailsTab(customer: p.customer),
                      },
                    ],
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  12 + MediaQuery.paddingOf(context).bottom,
                ),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.hairline)),
                ),
                child: SizedBox(
                  height: 52,
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: p.customer.isActive
                        ? () => _newOrder(p.customer)
                        : null,
                    icon: const Icon(Icons.add, size: 20),
                    label: Text(
                      'cust_new_order'.tr(),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.navy,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Starts the wizard with this customer already picked (skips Step 1).
  void _newOrder(CustomerEntity c) {
    ref.read(orderWizardProvider.notifier)
      ..reset()
      ..selectCustomer(c);
    context.push(Routes.newOrderGarments);
  }
}

/// Opens the dialer / WhatsApp chat for [phone]; toasts the number if no app handles it.
Future<void> _launchContact(
  BuildContext context,
  String phone, {
  required bool whatsApp,
}) async {
  final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  final uri = whatsApp
      ? Uri.parse('https://wa.me/$digits')
      : Uri(scheme: 'tel', path: phone);
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showAppToast(context, phone);
}

class _Identity extends StatelessWidget {
  const _Identity({required this.profile, required this.locale});

  final CustomerProfile profile;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    final c = profile.customer;
    final s = profile.stats;
    final initials = c.name
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p.characters.first.toUpperCase())
        .join();
    Widget action(
      IconData icon,
      String label,
      VoidCallback onTap, {
      Color? bg,
    }) => Expanded(
      child: SizedBox(
        height: 44,
        child: Material(
          color: bg ?? Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: bg == null
                    ? Border.all(color: Colors.white.withValues(alpha: 0.25))
                    : null,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 19, color: Colors.white),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    Widget stat(String value, String label, {bool border = false}) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        decoration: BoxDecoration(
          border: border
              ? Border(
                  left: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                )
              : null,
        ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 1),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
    final sinceParts = formatShortDate(s.since, locale).split(' ');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Row(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: Colors.white.withValues(alpha: 0.16),
                child: Text(
                  initials,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          c.phonePrimary,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (s.isRegular)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: _amber.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star, size: 11, color: _amber),
                                const SizedBox(width: 4),
                                Text(
                                  'cust_regular'.tr(),
                                  style: const TextStyle(
                                    color: _amber,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Row(
            children: [
              action(
                Icons.call_outlined,
                'cust_call'.tr(),
                () => _launchContact(context, c.phonePrimary, whatsApp: false),
              ),
              const SizedBox(width: 10),
              action(
                Icons.chat_outlined,
                'cust_whatsapp'.tr(),
                () => _launchContact(context, c.phonePrimary, whatsApp: true),
                bg: _waGreen,
              ),
            ],
          ),
        ),
        Container(
          color: Colors.black.withValues(alpha: 0.16),
          child: Row(
            children: [
              stat(numerals(s.orderCount, locale), 'cust_orders'.tr()),
              stat(
                formatMoney(s.totalSpent, locale),
                'cust_spent'.tr(),
                border: true,
              ),
              stat(
                sinceParts.length == 3
                    ? '${sinceParts[1]} ${sinceParts[2]}'
                    : sinceParts.join(' '),
                'cust_since'.tr(),
                border: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.tab, required this.onTap});

  final _Tab tab;
  final ValueChanged<_Tab> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.hairline)),
      ),
      child: Row(
        children: [
          for (final t in _Tab.values)
            Expanded(
              child: InkWell(
                onTap: () => onTap(t),
                child: Container(
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: t == tab ? AppColors.navy : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                  ),
                  child: Text(
                    'cust_tab_${t.name}'.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: t == tab ? AppColors.navy : AppColors.faintText,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: AppColors.faintText,
        ),
      ),
    ),
  );
}

class _OrdersTab extends StatelessWidget {
  const _OrdersTab({required this.profile, required this.lang});

  final CustomerProfile profile;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final locale = localeFromCode(lang);
    if (profile.orders.isEmpty) return _Empty('cust_no_orders'.tr());
    return Column(
      children: [
        for (final OrderWithItems ow in profile.orders) ...[
          Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => context.push(Routes.orderDetail(ow.order.id)),
              child: Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.hairline),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: _tint,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Icon(
                        Icons.sell_outlined,
                        size: 20,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Wrap: the pill drops below the number on narrow screens.
                          Wrap(
                            spacing: 7,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                ow.order.orderNo,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.navy,
                                ),
                              ),
                              StagePill(status: ow.order.status, compact: true),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            ow.items
                                .map(
                                  (i) => profile.garmentName(
                                    i.garmentTemplateId,
                                    lang,
                                  ),
                                )
                                .join(', '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.mutedText,
                            ),
                          ),
                          Text(
                            formatShortDate(ow.order.orderDate, locale),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.faintText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatMoney(ow.order.totalAmount, locale),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: ow.order.status == OrderStatus.cancelled
                                ? AppColors.faintText
                                : AppColors.ink,
                            decoration: ow.order.status == OrderStatus.cancelled
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right,
                          size: 16,
                          color: Color(0xFFC7CEDA),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _MeasurementsTab extends StatelessWidget {
  const _MeasurementsTab({required this.profile, required this.lang});

  final CustomerProfile profile;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final locale = localeFromCode(lang);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: _tint,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(Icons.straighten, size: 17, color: AppColors.navy),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'cust_meas_hint'.tr(),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.navy,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (profile.measurements.isEmpty) _Empty('cust_no_meas'.tr()),
        for (final m in profile.measurements) ...[
          Container(
            padding: const EdgeInsets.all(14),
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
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: _tint,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(
                        Icons.straighten,
                        size: 18,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        profile.garmentName(m.templateId, lang),
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    Text(
                      formatShortDate(m.orderDate, locale),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.faintText,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                MeasurementGrid(values: m.values, unit: m.unit, locale: locale),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}

class _DetailsTab extends StatelessWidget {
  const _DetailsTab({required this.customer});

  final CustomerEntity customer;

  @override
  Widget build(BuildContext context) {
    final rows = <(IconData, String, String?, Color)>[
      (
        Icons.call_outlined,
        'cust_primary_phone'.tr(),
        customer.phonePrimary,
        const Color(0xFF2563EB),
      ),
      (
        Icons.call_outlined,
        'cust_alt_phone'.tr(),
        customer.phoneAlternate,
        AppColors.mutedText,
      ),
      (
        Icons.place_outlined,
        'cust_address'.tr(),
        customer.address,
        const Color(0xFF16A34A),
      ),
      (
        Icons.sticky_note_2_outlined,
        'cust_notes'.tr(),
        customer.notes,
        const Color(0xFFB45309),
      ),
    ];
    return Column(
      children: [
        for (final (icon, label, value, c) in rows) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 19, color: c),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                          color: AppColors.faintText,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        (value == null || value.trim().isEmpty) ? '—' : value,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}
