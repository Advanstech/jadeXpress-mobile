import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/money_text.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/visuals.dart';
import '../approvals/approvals_repository.dart';
import '../audit/audit_logs_page.dart';
import '../branches/branches_page.dart';
import '../reports/report_hub_page.dart';

class OverviewPage extends StatefulWidget {
  const OverviewPage({
    super.key,
    required this.session,
    required this.onOpenApprovals,
    this.onOpenSales,
    this.onOpenMore,
    this.onPendingChanged,
    this.onBranchSwitched,
  });

  final SessionController session;
  final VoidCallback onOpenApprovals;
  final VoidCallback? onOpenSales;
  final VoidCallback? onOpenMore;
  final ValueChanged<int>? onPendingChanged;
  final VoidCallback? onBranchSwitched;

  @override
  State<OverviewPage> createState() => OverviewPageState();
}

class OverviewPageState extends State<OverviewPage> {
  Map<String, dynamic>? _kpis;
  List<Map<String, dynamic>> _sparkline = const [];
  List<Map<String, dynamic>> _pulse = const [];
  List<Map<String, dynamic>> _branches = const [];
  int _pending = 0;
  bool _pendingIncomplete = false;
  bool _loading = true;
  String? _error;
  DateTime? _updatedAt;

  late final _approvals = ApprovalsRepository(widget.session.api);

  @override
  void initState() {
    super.initState();
    _load();
  }

  void reload() => _load();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final canSwitch = widget.session.staff?.canSwitchBranches ?? false;
    try {
      final results = await Future.wait<dynamic>([
        widget.session.api.get('dashboard/kpis'),
        _approvals.loadPendingResult(),
        widget.session.api.get('dashboard/sparkline', query: {'days': 14}),
        widget.session.api.get('dashboard/live-feed', query: {'limit': 6}),
        if (canSwitch)
          widget.session.api
              .get('branches')
              .catchError((_) => const <dynamic>[]),
      ]);
      if (!mounted) return;
      final approvals = results[1] as ApprovalsResult;
      final pending = approvals.items.length;
      setState(() {
        _kpis = results[0] is Map
            ? Map<String, dynamic>.from(results[0] as Map)
            : null;
        _sparkline = results[2] is List
            ? (results[2] as List)
                  .whereType<Map>()
                  .map((row) => Map<String, dynamic>.from(row))
                  .toList()
            : const [];
        _pulse = results[3] is List
            ? (results[3] as List)
                  .whereType<Map>()
                  .map((row) => Map<String, dynamic>.from(row))
                  .toList()
            : const [];
        if (canSwitch && results.length > 4 && results[4] is List) {
          _branches = (results[4] as List)
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList();
        }
        _pending = pending;
        _pendingIncomplete = approvals.incomplete;
        _updatedAt = DateTime.now();
      });
      widget.onPendingChanged?.call(pending);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic> _section(String key) {
    final value = _kpis?[key];
    return value is Map ? Map<String, dynamic>.from(value) : const {};
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final today = _section('today');
    final month = _section('month');
    final inventory = _section('inventory');
    final finance = _section('finance');
    final staff = widget.session.staff;
    final roleLevel = staff?.roleLevel ?? 0;
    final canSwitch = staff?.canSwitchBranches ?? false;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ResponsiveLayout.listPadding(
          context,
          top: 14,
          bottom: 32,
          includeBottomSafeArea: false,
        ),
        children: [
          _TodayHero(
            firstName: staff?.firstName ?? 'there',
            partOfDay: _partOfDay(),
            date: dayLabel(DateTime.now().toIso8601String()),
            roleLabel: staff?.roleLabel ?? 'Management',
            roleLevel: roleLevel,
            revenuePesewas: pickAmount(today, ['revenuePesewas']),
            saleCount: (today['saleCount'] as num?)?.toInt() ?? 0,
            trendPct: (today['revenueTrendPct'] as num?)?.toInt(),
            monthRevenue: pickAmount(month, ['revenuePesewas']),
            newCustomers: (month['newCustomers'] as num?)?.toInt(),
            onOpenSales: widget.onOpenSales,
            sparklineValues: _sparkline
                .map((r) => pickAmount(r, ['revenue']) ?? 0)
                .toList(),
          ),
          if (_loading) ...[
            const SizedBox(height: 10),
            const ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(99)),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          ],
          const SizedBox(height: 16),
          if (_error != null)
            InlineError(message: _error!, onRetry: _load)
          else ...[
            _AttentionCard(
              count: _pending,
              incomplete: _pendingIncomplete,
              onTap: widget.onOpenApprovals,
            ),
            if (canSwitch && _branches.length > 1) ...[
              const SizedBox(height: 18),
              _NetworkPulseCard(
                branches: _branches,
                activeStoreId: widget.session.activeStoreId,
                onOpenBranches: () async {
                  final switched = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => BranchesPage(session: widget.session),
                    ),
                  );
                  if (switched == true) widget.onBranchSwitched?.call();
                },
              ),
            ],
            const SizedBox(height: 22),
            const SectionHeader(
              'Fourteen-day revenue rhythm',
              subtitle: 'Tap any bar to inspect daily revenue and receipts',
            ),
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                child: RevenueTrendChart(rows: _sparkline),
              ),
            ),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                final stacked = constraints.maxWidth < 365 || textScale >= 1.25;
                final ringCard = Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Center(
                      child: StockHealthRing(
                        percent:
                            (inventory['stockHealthIndex'] as num?)?.toInt() ??
                            0,
                      ),
                    ),
                  ),
                );
                final pulseCard = Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Live pulse',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Latest branch movement',
                          style: TextStyle(fontSize: 12, color: colors.muted),
                        ),
                        const SizedBox(height: 12),
                        if (_pulse.isEmpty)
                          Text(
                            'No recent activity yet.',
                            style: TextStyle(color: colors.muted, fontSize: 13),
                          )
                        else ...[
                          for (final item in _pulse.take(5))
                            _PulseLine(item: item),
                          if (_pulse.length > 5)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '+ ${_pulse.length - 5} more activities',
                                style: TextStyle(
                                  color: colors.muted,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                );
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [ringCard, const SizedBox(height: 12), pulseCard],
                  );
                }
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ringCard,
                      const SizedBox(width: 12),
                      Expanded(child: pulseCard),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 22),
            const SectionHeader(
              'Branch pulse',
              subtitle: 'Inventory risk and supplier exposure',
            ),
            const SizedBox(height: 10),
            JadeMetricRow(
              children: [
                _MetricCard(
                  icon: Icons.inventory_2_outlined,
                  label: 'Low stock',
                  value: '${inventory['lowStockProducts'] ?? '—'}',
                  caption:
                      '${inventory['totalProducts'] ?? '—'} tracked · ${inventory['stockAlerts'] ?? 0} alerts',
                  color: colors.warning,
                  background: colors.warning.withValues(alpha: 0.12),
                ),
                _MetricCard(
                  icon: Icons.account_balance_wallet_outlined,
                  label: 'Payables',
                  amountPesewas: pickAmount(finance, [
                    'accountsPayablePesewas',
                  ]),
                  caption:
                      '${finance['overduePayablesCount'] ?? 0} overdue balances',
                ),
              ],
            ),
            const SizedBox(height: 24),
            const SectionHeader(
              'Executive desk',
              subtitle: 'Move from insight to action in one tap',
            ),
            const SizedBox(height: 10),
            Card(
              child: Column(
                children: [
                  _QuickAction(
                    icon: Icons.fact_check_outlined,
                    title: 'Review decisions',
                    subtitle: _pending == 0
                        ? 'Approvals and sign-offs are clear'
                        : '$_pending item${_pending == 1 ? '' : 's'} waiting for sign-off',
                    trailing: _pending == 0
                        ? null
                        : Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: JadeTheme.goldSoft,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              '$_pending',
                              style: const TextStyle(
                                color: JadeTheme.charcoal,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                fontFeatures: JadeTheme.tabularFigures,
                              ),
                            ),
                          ),
                    onTap: widget.onOpenApprovals,
                  ),
                  if (roleLevel >= 3) ...[
                    const Divider(height: 1, indent: 68),
                    _QuickAction(
                      icon: Icons.analytics_outlined,
                      title: 'Report centre',
                      subtitle: canSwitch
                          ? 'Sales, stock & finance reports across branches'
                          : 'Sales, stock, finance & operations reports',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              ReportHubPage(session: widget.session),
                        ),
                      ),
                    ),
                  ],
                  if (roleLevel >= 4) ...[
                    const Divider(height: 1, indent: 68),
                    _QuickAction(
                      icon: Icons.verified_user_outlined,
                      title: 'Team audit log',
                      subtitle: 'Voids, refunds, logins and branch switches',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              AuditLogsPage(session: widget.session),
                        ),
                      ),
                    ),
                  ],
                  const Divider(height: 1, indent: 68),
                  _QuickAction(
                    icon: Icons.receipt_long_outlined,
                    title: 'Explore recent sales',
                    subtitle: 'Receipts, tenders and cashier activity',
                    onTap: widget.onOpenSales,
                  ),
                  const Divider(height: 1, indent: 68),
                  _QuickAction(
                    icon: Icons.apps_outlined,
                    title: 'Open full workspace',
                    subtitle: 'Inventory, finance, branches and settings',
                    onTap: widget.onOpenMore,
                  ),
                ],
              ),
            ),
            if (_updatedAt != null) ...[
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 13,
                    color: colors.muted,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      'Updated ${dateTimeLabel(_updatedAt!.toIso8601String())}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.muted, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  String _partOfDay() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'morning';
    if (hour < 17) return 'afternoon';
    return 'evening';
  }
}

class _TodayHero extends StatelessWidget {
  const _TodayHero({
    required this.firstName,
    required this.partOfDay,
    required this.date,
    required this.roleLabel,
    required this.roleLevel,
    required this.saleCount,
    this.revenuePesewas,
    this.trendPct,
    this.monthRevenue,
    this.newCustomers,
    this.onOpenSales,
    this.sparklineValues = const [],
  });

  final String firstName;
  final String partOfDay;
  final String date;
  final String roleLabel;
  final int roleLevel;
  final num? revenuePesewas;
  final int saleCount;
  final int? trendPct;
  final num? monthRevenue;
  final int? newCustomers;
  final VoidCallback? onOpenSales;
  final List<num> sparklineValues;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: JadeTheme.executiveGradient,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: JadeTheme.jadeDeep.withValues(alpha: 0.18),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -48,
            top: -58,
            child: Container(
              height: 170,
              width: 170,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.045),
              ),
            ),
          ),
          Positioned(
            right: 38,
            bottom: -70,
            child: Container(
              height: 140,
              width: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: JadeTheme.goldSoft.withValues(alpha: 0.09),
                  width: 24,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        date.toUpperCase(),
                        style: const TextStyle(
                          color: JadeTheme.goldSoft,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    RoleBadge(
                      roleLabel: roleLabel,
                      roleLevel: roleLevel,
                      onDark: true,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Good $partOfDay, $firstName.',
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: 3),
                Text(
                  'Here’s the shape of your business today.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Text(
                      "TODAY'S SALES",
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const Spacer(),
                    if (trendPct != null && trendPct != 0)
                      TrendBadge(percent: trendPct!, onDark: true),
                  ],
                ),
                const SizedBox(height: 5),
                MoneyText(
                  revenuePesewas,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 36,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    fontFeatures: JadeTheme.tabularFigures,
                  ),
                ),
                if (sparklineValues.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 36,
                    child: MiniSparkline(
                      values: sparklineValues,
                      color: JadeTheme.goldSoft,
                      fill: true,
                    ),
                  ),
                ],
                if (monthRevenue != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Month-to-date: ${money(monthRevenue)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              fontFeatures: JadeTheme.tabularFigures,
                            ),
                          ),
                        ),
                        if (newCustomers != null)
                          Text(
                            '+$newCustomers customers',
                            style: const TextStyle(
                              color: JadeTheme.goldSoft,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$saleCount transaction${saleCount == 1 ? '' : 's'} today',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 13,
                          fontFeatures: JadeTheme.tabularFigures,
                        ),
                      ),
                    ),
                    if (onOpenSales != null)
                      InkWell(
                        onTap: onOpenSales,
                        borderRadius: BorderRadius.circular(10),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              Text(
                                'View sales',
                                style: TextStyle(
                                  color: JadeTheme.goldSoft,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              SizedBox(width: 3),
                              Icon(
                                Icons.arrow_forward_rounded,
                                color: JadeTheme.goldSoft,
                                size: 15,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NetworkPulseCard extends StatelessWidget {
  const _NetworkPulseCard({
    required this.branches,
    required this.activeStoreId,
    required this.onOpenBranches,
  });

  final List<Map<String, dynamic>> branches;
  final String? activeStoreId;
  final VoidCallback onOpenBranches;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final totalToday = branches.fold<num>(
      0,
      (sum, b) => sum + (pickAmount(b, ['todaySalesRevenuePesewas']) ?? 0),
    );
    final totalRetail = branches.fold<num>(
      0,
      (sum, b) => sum + (pickAmount(b, ['totalRetailValuePesewas']) ?? 0),
    );
    return Card(
      child: InkWell(
        onTap: onOpenBranches,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const JadeIconBox(Icons.hub_outlined, size: 40),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Network pulse',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${branches.length} branch${branches.length == 1 ? '' : 'es'}'
                          ' · ${compactMoney(totalRetail)} retail stock',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.3,
                            color: colors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 22,
                    color: colors.muted,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'NETWORK SALES TODAY',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                  color: colors.muted,
                ),
              ),
              const SizedBox(height: 2),
              MoneyText(
                totalToday,
                style: TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: colors.primaryStrong,
                  fontFeatures: JadeTheme.tabularFigures,
                ),
              ),
              const SizedBox(height: 14),
              _branchGrid(),
            ],
          ),
        ),
      ),
    );
  }

  /// Even-width tiles so a branch label and its figure always sit in the same
  /// aligned cell: one row for two or three branches, then a two-column grid
  /// for four or a three-column grid for larger networks.
  Widget _branchGrid() {
    const gap = 8.0;
    final count = branches.length;
    final columns = count <= 3 ? count : (count == 4 ? 2 : 3);
    if (columns <= 0) return const SizedBox.shrink();

    final rows = <Widget>[];
    for (var start = 0; start < count; start += columns) {
      final cells = <Widget>[];
      for (var offset = 0; offset < columns; offset++) {
        if (offset > 0) cells.add(const SizedBox(width: gap));
        final index = start + offset;
        cells.add(
          Expanded(
            child: index < count
                ? _BranchPulseTile(
                    branch: branches[index],
                    active: '${branches[index]['id']}' == activeStoreId,
                  )
                : const SizedBox.shrink(),
          ),
        );
      }
      if (rows.isNotEmpty) rows.add(const SizedBox(height: gap));
      rows.add(Row(children: cells));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class _BranchPulseTile extends StatelessWidget {
  const _BranchPulseTile({required this.branch, required this.active});

  final Map<String, dynamic> branch;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final status = '${branch['status'] ?? 'active'}'.toLowerCase();
    final openingSoon = status == 'coming_soon';
    final inactive = status == 'inactive';
    final showStatus = !active && (openingSoon || inactive);
    final code = '${branch['code'] ?? 'BR'}'.toUpperCase();
    final amount = pickAmount(branch, ['todaySalesRevenuePesewas']) ?? 0;

    final background = active ? colors.primaryContainer : colors.surfaceAlt;
    final border = active ? colors.primary : colors.line;
    final foreground = active ? colors.onPrimaryContainer : colors.text;
    // A fixed line box (scaled with the OS setting) keeps every tile the same
    // height whether its footer is an amount or a muted status label.
    final figureHeight = MediaQuery.textScalerOf(context).scale(13.5 * 1.2);

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: active ? 1.4 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  code,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: foreground,
                  ),
                ),
              ),
              if (active)
                Icon(
                  Icons.check_circle_rounded,
                  size: 13,
                  color: colors.primary,
                ),
            ],
          ),
          const SizedBox(height: 5),
          SizedBox(
            height: figureHeight,
            child: showStatus
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      openingSoon ? 'Opening soon' : 'Inactive',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: colors.muted,
                      ),
                    ),
                  )
                : MoneyText(
                    amount,
                    expandable: false,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      color: active ? colors.onPrimaryContainer : colors.text,
                      fontFeatures: JadeTheme.tabularFigures,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _AttentionCard extends StatelessWidget {
  const _AttentionCard({
    required this.count,
    required this.onTap,
    this.incomplete = false,
  });

  final int count;
  final VoidCallback onTap;

  /// True when at least one approval queue could not be read, so a zero count
  /// is not a confirmed all-clear.
  final bool incomplete;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final clear = count == 0 && !incomplete;
    final unknown = count == 0 && incomplete;
    final bg = clear ? colors.primaryContainer : colors.attentionSurface;
    final border = clear ? colors.line : colors.attentionBorder;
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Row(
            children: [
              JadeIconBox(
                clear
                    ? Icons.verified_outlined
                    : unknown
                    ? Icons.wifi_off_rounded
                    : Icons.approval_outlined,
                size: 46,
                color: clear ? colors.primary : colors.warning,
                background: colors.surface.withValues(alpha: 0.72),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      unknown
                          ? 'Approvals not checked'
                          : clear
                          ? 'You’re all caught up'
                          : '$count decision${count == 1 ? '' : 's'} awaiting sign-off',
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      unknown
                          ? 'Offline — queues could not be read. Tap to retry when connected.'
                          : clear
                          ? 'No approvals need your attention.'
                          : 'Review EOD, refunds, expenses and more.',
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_rounded, size: 20, color: colors.text),
            ],
          ),
        ),
      ),
    );
  }
}

class _PulseLine extends StatelessWidget {
  const _PulseLine({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final type = '${item['type'] ?? 'activity'}';
    final severity = '${item['severity'] ?? 'info'}';
    final color = severity == 'critical'
        ? colors.danger
        : severity == 'warning'
        ? colors.warning
        : colors.primary;
    final icon = switch (type) {
      'sale' => Icons.point_of_sale_outlined,
      'refund' => Icons.undo_rounded,
      'stock_alert' => Icons.notification_important_outlined,
      'stock_in' => Icons.inventory_2_outlined,
      _ => Icons.bolt_outlined,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 14, color: color),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${item['text'] ?? 'Activity'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (item['amountPesewas'] != null)
                  Text(
                    money(item['amountPesewas']),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: color,
                      fontWeight: FontWeight.w800,
                      fontFeatures: JadeTheme.tabularFigures,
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

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.label,
    required this.caption,
    this.value,
    this.amountPesewas,
    this.color,
    this.background,
  });

  final IconData icon;
  final String label;
  final String? value;
  final num? amountPesewas;
  final String caption;
  final Color? color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    // Bare content: [JadeMetricRow] owns the card and the shared padding.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            JadeIconBox(
              icon,
              size: 34,
              color: color ?? colors.primary,
              background: background ?? colors.primaryContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: colors.muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (amountPesewas != null || value == null)
          MoneyText(
            amountPesewas,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          )
        else
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value!,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                fontFeatures: JadeTheme.tabularFigures,
              ),
            ),
          ),
        const SizedBox(height: 4),
        Text(
          caption,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: colors.muted, fontSize: 12, height: 1.35),
        ),
      ],
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return ListTile(
      onTap: onTap,
      enabled: onTap != null,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: JadeIconBox(icon, size: 40),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          subtitle,
          style: TextStyle(color: colors.muted, fontSize: 13),
        ),
      ),
      trailing:
          trailing ?? Icon(Icons.chevron_right, size: 19, color: colors.muted),
    );
  }
}
