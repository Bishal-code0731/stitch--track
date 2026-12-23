import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/database/enums.dart';
import '../../../../core/i18n/locale_provider.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/utils/date_format.dart';
import '../../../../core/utils/numerals.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/navy_screen_header.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../branches/domain/entities/branch_entity.dart';
import '../../../branches/presentation/providers/branch_providers.dart';
import '../../domain/entities/order_sort.dart';
import '../providers/order_providers.dart';
import '../providers/orders_list_provider.dart';
import '../widgets/stage_pill.dart';

/// Orders list with search, filter sheet, sort and overdue colouring (built to `All Orders (Admin).html`).
///
/// Used as the Orders tab of both the Counter and Admin shells; Admin also gets branch reassign.
class OrdersListScreen extends ConsumerStatefulWidget {
  const OrdersListScreen({super.key});

  @override
  ConsumerState<OrdersListScreen> createState() => _OrdersListScreenState();
}

class _OrdersListScreenState extends ConsumerState<OrdersListScreen> {
  final _search = TextEditingController();
  int _visible = AppConfig.defaultPageSize;

  @override
  void initState() {
    super.initState();
    _search.text = ref.read(ordersListControllerProvider).query;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Infinite scroll: reveal the next page when near the bottom.
  bool _onScroll(ScrollNotification n, int total) {
    if (n.metrics.extentAfter < 300 && _visible < total) {
      setState(() => _visible += AppConfig.defaultPageSize);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider).languageCode;
    final locale = localeFromCode(lang);
    final s = ref.watch(ordersListControllerProvider);
    final ctrl = ref.read(ordersListControllerProvider.notifier);
    final rowsAsync = ref.watch(ordersListProvider);
    final rows = rowsAsync.value ?? const <OrderListRow>[];
    final branches =
        ref.watch(branchesProvider).value ?? const <BranchEntity>[];
    final user = ref.watch(authSessionProvider).value;
    final isAdmin = user?.isAdmin ?? false;
    final today = DateTime.now();
    final active = rows
        .where(
          (r) =>
              r.order.status != OrderStatus.delivered &&
              r.order.status != OrderStatus.cancelled,
        )
        .length;
    final branchCount = rows.map((r) => r.order.branchId).toSet().length;

    return Column(
      children: [
        NavyScreenHeader(
          title: 'orders_title'.tr(),
          showBack: false,
          bottom: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(13),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1F000000),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.search,
                    size: 19,
                    color: AppColors.faintText,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _search,
                      onChanged: (v) {
                        ctrl.setQuery(v);
                        setState(() => _visible = AppConfig.defaultPageSize);
                      },
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.ink,
                      ),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        border: InputBorder.none,
                        hintText: 'orders_search_hint'.tr(),
                        hintStyle: const TextStyle(color: AppColors.faintText),
                      ),
                    ),
                  ),
                  if (s.query.isNotEmpty)
                    InkWell(
                      onTap: () {
                        _search.clear();
                        ctrl.setQuery('');
                      },
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: const BoxDecoration(
                          color: Color(0xFFEEF1F6),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.close,
                          size: 14,
                          color: AppColors.mutedText,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        // Filter chips row
        Container(
          decoration: const BoxDecoration(
            color: AppColors.background,
            border: Border(bottom: BorderSide(color: AppColors.hairline)),
          ),
          height: 58,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            children: [
              _Chip(
                active: s.activeFilterCount > 0,
                icon: Icons.tune,
                label: 'orders_filters'.tr(),
                badge: s.activeFilterCount > 0
                    ? numerals(s.activeFilterCount, locale)
                    : null,
                onTap: () => _openFilters(context, s, branches, lang, isAdmin),
              ),
              _Chip(
                active: s.overdueOnly,
                danger: true,
                icon: Icons.schedule,
                label: 'orders_delayed_only'.tr(),
                onTap: () => ctrl.setOverdueOnly(!s.overdueOnly),
              ),
              if (s.branchId != null)
                _Chip(
                  active: true,
                  label:
                      branches
                          .where((b) => b.id == s.branchId)
                          .firstOrNull
                          ?.name(lang) ??
                      '',
                  onRemove: ctrl.clearBranch,
                ),
              if (s.status != null)
                _Chip(
                  active: true,
                  label: s.status!.labelKey.tr(),
                  onRemove: ctrl.clearStatus,
                ),
              if (s.dueRange != DueRange.all)
                _Chip(
                  active: true,
                  label: 'orders_due_${s.dueRange.name}'.tr(),
                  onRemove: ctrl.clearDueRange,
                ),
            ],
          ),
        ),
        // Summary + sort
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: numerals(active, locale),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      TextSpan(text: ' ${'orders_active_across'.tr()} '),
                      TextSpan(
                        text: numerals(branchCount, locale),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      TextSpan(
                        text:
                            ' ${(branchCount == 1 ? 'orders_branch' : 'orders_branches').tr()}',
                      ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.mutedText,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(11),
                child: InkWell(
                  borderRadius: BorderRadius.circular(11),
                  onTap: () => _openSort(context, s.sort),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.hairline),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.swap_vert,
                          size: 16,
                          color: AppColors.navy,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'orders_sort_${s.sort.name}'.tr(),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(ordersListProvider);
              await ref.read(ordersListProvider.future);
            },
            child: rowsAsync.isLoading && rows.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : rows.isEmpty
                ? ListView(
                    children: [
                      _Empty(
                        onClear: () {
                          _search.clear();
                          ctrl.clearAll();
                        },
                      ),
                    ],
                  )
                : NotificationListener<ScrollNotification>(
                    onNotification: (n) => _onScroll(n, rows.length),
                    child: ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 96),
                      itemCount: rows.length.clamp(0, _visible),
                      separatorBuilder: (_, _) => const SizedBox(height: 9),
                      itemBuilder: (_, i) => _OrderRow(
                        row: rows[i],
                        lang: lang,
                        today: today,
                        showBranch: isAdmin || branches.length > 1,
                        onTap: () =>
                            context.push(Routes.orderDetail(rows[i].order.id)),
                        onMore: () => _openActions(
                          context,
                          rows[i],
                          branches,
                          lang,
                          isAdmin,
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Future<void> _openSort(BuildContext context, OrderSort current) async {
    final picked = await _showSheet<OrderSort>(
      context,
      title: 'orders_sort_by'.tr(),
      child: Builder(
        builder: (ctx) => Column(
          children: [
            for (final o in OrderSort.values) ...[
              _OptionRow(
                label: 'orders_sort_${o.name}'.tr(),
                selected: o == current,
                onTap: () => Navigator.of(ctx).pop(o),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
    if (picked != null) {
      ref.read(ordersListControllerProvider.notifier).setSort(picked);
    }
  }

  Future<void> _openFilters(
    BuildContext context,
    OrdersListState s,
    List<BranchEntity> branches,
    String lang,
    bool isAdmin,
  ) {
    return _showSheet<void>(
      context,
      title: 'orders_filters'.tr(),
      child: _FilterSheet(
        initial: s,
        branches: isAdmin ? branches.where((b) => b.isActive).toList() : [],
        lang: lang,
        onApply: (draft) {
          ref
              .read(ordersListControllerProvider.notifier)
              .applyFilters(
                branchId: draft.branchId,
                status: draft.status,
                dueRange: draft.dueRange,
                overdueOnly: draft.overdueOnly,
              );
          setState(() => _visible = AppConfig.defaultPageSize);
        },
      ),
    );
  }

  Future<void> _openActions(
    BuildContext context,
    OrderListRow row,
    List<BranchEntity> branches,
    String lang,
    bool isAdmin,
  ) {
    return _showSheet<void>(
      context,
      title: '${row.order.orderNo} · ${row.customerName}',
      child: Builder(
        builder: (ctx) => Column(
          children: [
            _ActionRow(
              icon: Icons.open_in_new,
              label: 'orders_action_open'.tr(),
              onTap: () {
                Navigator.of(ctx).pop();
                context.push(Routes.orderDetail(row.order.id));
              },
            ),
            const SizedBox(height: 8),
            _ActionRow(
              icon: Icons.receipt_long_outlined,
              label: 'orders_action_invoice'.tr(),
              onTap: () {
                Navigator.of(ctx).pop();
                context.push(Routes.invoice(row.order.id));
              },
            ),
            const SizedBox(height: 8),
            _ActionRow(
              icon: Icons.qr_code_2,
              label: 'orders_action_labels'.tr(),
              onTap: () {
                Navigator.of(ctx).pop();
                context.push(Routes.labels(row.order.id));
              },
            ),
            if (isAdmin && branches.length > 1) ...[
              const SizedBox(height: 8),
              _ActionRow(
                icon: Icons.swap_horiz,
                label: 'orders_reassign'.tr(),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openReassign(context, row, branches, lang);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openReassign(
    BuildContext context,
    OrderListRow row,
    List<BranchEntity> branches,
    String lang,
  ) async {
    final picked = await _showSheet<BranchEntity>(
      context,
      title: 'orders_reassign_title'.tr(),
      child: Builder(
        builder: (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'orders_reassign_sub'.tr(namedArgs: {'id': row.order.orderNo}),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: AppColors.mutedText,
              ),
            ),
            const SizedBox(height: 16),
            for (final b in branches.where((b) => b.isActive)) ...[
              _OptionRow(
                label: b.name(lang),
                selected: b.id == row.order.branchId,
                icon: Icons.storefront_outlined,
                onTap: () {
                  if (b.id != row.order.branchId) Navigator.of(ctx).pop(b);
                },
              ),
              const SizedBox(height: 9),
            ],
          ],
        ),
      ),
    );
    if (picked == null) return;
    final user = ref.read(authSessionProvider).value;
    await ref
        .read(orderRepositoryProvider)
        .reassignBranch(
          orderId: row.order.id,
          branchId: picked.id,
          changedBy: user?.id ?? '',
        );
    ref.invalidate(ordersListProvider);
    if (context.mounted) {
      showAppToast(
        context,
        'orders_moved'.tr(
          namedArgs: {'id': row.order.orderNo, 'br': picked.name(lang)},
        ),
        success: true,
      );
    }
  }
}

/// The mockup's bottom sheet: grab handle, title, scrollable content.
Future<T?> _showSheet<T>(
  BuildContext context, {
  required String title,
  required Widget child,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    barrierColor: const Color(0x800F172A),
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.84,
    ),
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
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.active,
    required this.label,
    this.icon,
    this.badge,
    this.danger = false,
    this.onTap,
    this.onRemove,
  });

  final bool active;
  final String label;
  final IconData? icon;
  final String? badge;
  final bool danger;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final on = danger ? StatusColors.overdue.color : AppColors.navy;
    final fg = active ? AppColors.surface : AppColors.mutedText;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: active ? on : AppColors.surface,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap ?? onRemove,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active ? on : AppColors.hairline,
                width: 1.5,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 15, color: fg),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    constraints: const BoxConstraints(minWidth: 18),
                    height: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.surface.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badge!,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: fg,
                      ),
                    ),
                  ),
                ],
                if (onRemove != null) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.close, size: 14, color: fg),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({
    required this.row,
    required this.lang,
    required this.today,
    required this.showBranch,
    required this.onTap,
    required this.onMore,
  });

  final OrderListRow row;
  final String lang;
  final DateTime today;
  final bool showBranch;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final locale = localeFromCode(lang);
    final o = row.order;
    final over = daysOverdue(o, today);
    final faded =
        o.status == OrderStatus.delivered || o.status == OrderStatus.cancelled;
    return Opacity(
      opacity: faded ? 0.7 : 1,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: over > 0 ? const Color(0xFFF3C6C2) : AppColors.hairline,
              ),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Red left accent when overdue (design system: overdue card).
                  if (over > 0)
                    Container(width: 4, color: StatusColors.overdue.color),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(13, 12, 6, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                o.orderNo,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.navy,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: showBranch && row.branch != null
                                      ? Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF4F6FA),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Text(
                                            row.branch!.name(lang),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.mutedText,
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ),
                              const SizedBox(width: 6),
                              StagePill(status: o.status),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  row.customerName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.ink,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.sell_outlined,
                                size: 13,
                                color: AppColors.mutedText,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '${numerals(row.itemCount, locale)} ${(row.itemCount == 1 ? 'orders_item' : 'orders_items').tr()}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.mutedText,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Icon(
                                Icons.schedule,
                                size: 14,
                                color: over > 0
                                    ? StatusColors.overdue.color
                                    : AppColors.mutedText,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                over > 0
                                    ? 'orders_days_overdue'.tr(
                                        namedArgs: {
                                          'n': numerals(over, locale),
                                        },
                                      )
                                    : '${'orders_due'.tr()} ${formatShortDate(o.deliveryDate, locale)}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: over > 0
                                      ? StatusColors.overdue.color
                                      : AppColors.mutedText,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  // ⋯ opens the actions sheet; the rest of the card opens the order.
                  InkWell(
                    onTap: onMore,
                    child: Container(
                      width: 44,
                      decoration: const BoxDecoration(
                        border: Border(
                          left: BorderSide(color: AppColors.hairline),
                        ),
                      ),
                      child: const Icon(
                        Icons.more_vert,
                        size: 20,
                        color: AppColors.faintText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 50),
      child: Column(
        children: [
          Icon(
            Icons.search,
            size: 42,
            color: AppColors.faintText.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 12),
          Text(
            'orders_none'.tr(),
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: AppColors.mutedText,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'orders_none_sub'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: AppColors.faintText,
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: onClear,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.navy,
              side: const BorderSide(color: AppColors.hairline, width: 1.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              'orders_clear_filters'.tr(),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFEEF2FA) : AppColors.surface,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected ? AppColors.navy : AppColors.hairline,
              width: 1.5,
            ),
          ),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20, color: AppColors.navy),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.navy : AppColors.ink,
                  ),
                ),
              ),
              if (selected)
                const Icon(Icons.check, size: 20, color: AppColors.navy),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFF4F6FA),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
          child: Row(
            children: [
              Icon(icon, size: 20, color: AppColors.navy),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              const Icon(
                Icons.chevron_right,
                size: 20,
                color: AppColors.faintText,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Filter sheet body; keeps a draft until "Show results".
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.initial,
    required this.branches,
    required this.lang,
    required this.onApply,
  });

  final OrdersListState initial;

  /// Empty for non-admins (branch is fixed by the session).
  final List<BranchEntity> branches;
  final String lang;
  final ValueChanged<OrdersListState> onApply;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late OrdersListState _d = widget.initial;

  static const _stages = [
    OrderStatus.booked,
    OrderStatus.cutting,
    OrderStatus.stitching,
    OrderStatus.trial,
    OrderStatus.ready,
    OrderStatus.delivered,
    OrderStatus.cancelled,
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.branches.isNotEmpty)
          _group('orders_f_branch'.tr(), [
            _pill('orders_all'.tr(), _d.branchId == null, () {
              setState(() => _d = _d.copyWith(branchId: () => null));
            }),
            for (final b in widget.branches)
              _pill(b.name(widget.lang), _d.branchId == b.id, () {
                setState(() => _d = _d.copyWith(branchId: () => b.id));
              }),
          ]),
        _group('orders_f_stage'.tr(), [
          _pill('orders_all'.tr(), _d.status == null, () {
            setState(() => _d = _d.copyWith(status: () => null));
          }),
          for (final st in _stages)
            _pill(st.labelKey.tr(), _d.status == st, () {
              setState(() => _d = _d.copyWith(status: () => st));
            }),
        ]),
        _group('orders_f_due'.tr(), [
          for (final r in DueRange.values)
            _pill(
              r == DueRange.all
                  ? 'orders_all'.tr()
                  : 'orders_due_${r.name}'.tr(),
              _d.dueRange == r,
              () => setState(() => _d = _d.copyWith(dueRange: r)),
            ),
        ]),
        Container(
          margin: const EdgeInsets.only(top: 4, bottom: 18),
          padding: const EdgeInsets.fromLTRB(15, 8, 8, 8),
          decoration: BoxDecoration(
            color: const Color(0xFFF4F6FA),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: [
              Icon(Icons.schedule, size: 18, color: StatusColors.overdue.color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'orders_delayed_only'.tr(),
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              Switch(
                value: _d.overdueOnly,
                activeTrackColor: StatusColors.overdue.color,
                onChanged: (v) =>
                    setState(() => _d = _d.copyWith(overdueOnly: v)),
              ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 52,
                child: OutlinedButton(
                  onPressed: () => setState(
                    () => _d = OrdersListState(query: _d.query, sort: _d.sort),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.mutedText,
                    side: const BorderSide(
                      color: AppColors.hairline,
                      width: 1.5,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    'orders_reset'.tr(),
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              flex: 2,
              child: SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: () {
                    widget.onApply(_d);
                    Navigator.of(context).pop();
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.navy,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    'orders_show_results'.tr(),
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _group(String title, List<Widget> pills) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title.toUpperCase(),
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
            color: AppColors.faintText,
          ),
        ),
        const SizedBox(height: 9),
        Wrap(spacing: 8, runSpacing: 8, children: pills),
      ],
    ),
  );

  Widget _pill(String label, bool on, VoidCallback onTap) => Material(
    color: on ? AppColors.navy : AppColors.surface,
    borderRadius: BorderRadius.circular(999),
    child: InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: on ? AppColors.navy : AppColors.hairline,
            width: 1.5,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: on ? AppColors.surface : AppColors.mutedText,
          ),
        ),
      ),
    ),
  );
}
