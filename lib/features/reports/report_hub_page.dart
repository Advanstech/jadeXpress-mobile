import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'branch_report_page.dart';
import 'daily_sales_report_page.dart';
import 'eod_report_page.dart';
import 'expenses_report_page.dart';
import 'inventory_report_page.dart';
import 'procurement_report_page.dart';
import 'profit_loss_report_page.dart';
import 'report_data.dart';
import 'report_export.dart';
import 'report_widgets.dart';
import 'reports_page.dart';

/// Report centre — one directory for every report in the app. The chosen
/// period and branch scope flow into each report when it opens, and the hero
/// card exports a quick executive snapshot of the same window.
class ReportHubPage extends StatefulWidget {
  const ReportHubPage({super.key, required this.session});

  final SessionController session;

  @override
  State<ReportHubPage> createState() => _ReportHubPageState();
}

class _ReportHubPageState extends State<ReportHubPage> {
  late JadeDateRange _period;
  bool _allBranches = false;
  bool _loading = true;
  String? _error;

  Map<String, dynamic> _summary = const {};
  List<Map<String, dynamic>> _byDay = const [];

  bool get _canView => (widget.session.staff?.roleLevel ?? 0) >= 3;

  bool get _canSeeFinance => (widget.session.staff?.roleLevel ?? 0) >= 4;

  @override
  void initState() {
    super.initState();
    _period = JadeDateRange.forPreset(JadePeriodPreset.last7);
    if (_canView) {
      _load();
    } else {
      _loading = false;
    }
  }

  String get _scopeTitle => reportScopeLabel(widget.session, _allBranches);

  Future<void> _load() async {
    if (!_canView) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final range = reportRange(_period);
    final query = <String, dynamic>{
      ...range.query,
      if (_allBranches) 'storeId': 'all',
    };
    try {
      final results = await Future.wait<dynamic>([
        widget.session.api.get('reporting/summary', query: query),
        widget.session.api.get('reporting/by-day', query: query),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = reportMap(results[0]);
        _byDay = reportRows(results[1]);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
          _summary = const {};
          _byDay = const [];
        });
      }
    }
  }

  List<Map<String, dynamic>> get _sortedDays {
    final rows = [..._byDay];
    rows.sort((a, b) => '${a['date'] ?? ''}'.compareTo('${b['date'] ?? ''}'));
    return rows;
  }

  Future<void> _openExport() =>
      showReportExportSheet(context, buildDocument: _buildDocument);

  ReportDocument _buildDocument() {
    final days = _sortedDays;
    final totalRevenue =
        pickAmount(_summary, ['totalRevenuePesewas']) ??
        days.fold<num>(
          0,
          (sum, row) => sum + (pickAmount(row, ['revenue']) ?? 0),
        );
    final totalReceipts =
        pickAmount(_summary, ['totalSales'])?.round() ??
        days.fold<int>(
          0,
          (sum, row) => sum + (pickAmount(row, ['count'])?.round() ?? 0),
        );
    final avgBasket =
        pickAmount(_summary, ['avgOrderValuePesewas']) ??
        (totalReceipts > 0 ? totalRevenue / totalReceipts : 0);
    final discounts = pickAmount(_summary, ['totalDiscountsPesewas']) ?? 0;
    final best = days.fold<Map<String, dynamic>?>(
      null,
      (top, row) =>
          top == null ||
              (pickAmount(row, ['revenue']) ?? 0) >
                  (pickAmount(top, ['revenue']) ?? 0)
          ? row
          : top,
    );

    final kpis = <ReportKpi>[
      ReportKpi(
        label: 'Revenue',
        cell: ReportCell.money(totalRevenue),
        caption: _period.label,
      ),
      ReportKpi(
        label: 'Receipts',
        cell: ReportCell.integer(totalReceipts),
        caption: 'till sales and paid online orders',
      ),
      ReportKpi(
        label: 'Average basket',
        cell: ReportCell.money(avgBasket),
        caption: 'revenue ÷ receipts',
      ),
      ReportKpi(
        label: 'Discounts',
        cell: ReportCell.money(discounts, tone: ReportTone.warning),
        caption: 'recorded on POS sales',
      ),
      ReportKpi(
        label: 'Days with trading',
        cell: ReportCell.integer(
          days.where((row) => (pickAmount(row, ['count']) ?? 0) > 0).length,
        ),
        caption: '${days.length} day${days.length == 1 ? '' : 's'} on report',
      ),
      if (best != null)
        ReportKpi(
          label: 'Best day',
          cell: ReportCell.money(pickAmount(best, ['revenue']) ?? 0),
          caption:
              '${dayLabel(best['date'])} · '
              '${(pickAmount(best, ['count'])?.round() ?? 0)} receipts',
        ),
    ];

    final tables = <ReportTable>[
      ReportTable(
        title: 'Daily snapshot',
        description:
            'Revenue, receipts and average basket for every day in '
            'the selected window.',
        headers: const [
          'Date',
          'Revenue (GH₵)',
          'Receipts',
          'Avg basket (GH₵)',
        ],
        rows: [
          for (final row in days)
            [
              ReportCell.date(row['date']),
              ReportCell.money(pickAmount(row, ['revenue']) ?? 0),
              ReportCell.integer(pickAmount(row, ['count']) ?? 0),
              ReportCell.money(pickAmount(row, ['avgOrder']) ?? 0),
            ],
        ],
        totals: [
          const ReportCell.text('Total'),
          ReportCell.money(totalRevenue),
          ReportCell.integer(totalReceipts),
          ReportCell.money(avgBasket.round()),
        ],
      ),
    ];

    return ReportDocument(
      title: 'Executive snapshot',
      subtitle: 'Revenue, receipts and daily trading pulse',
      periodLabel: _period.label,
      scopeLabel: _scopeTitle,
      generatedAt: DateTime.now(),
      kpis: kpis,
      tables: tables,
      notes: const [
        'Revenue combines completed and partially refunded POS sales with paid storefront orders.',
        'Open any report in the app for its full tables — stock, expenses, end-of-day reconciliation, procurement and profit & loss.',
      ],
    );
  }

  void _open(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    if (!_canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('Report centre')),
        body: const EmptyState(
          icon: Icons.lock_outline_rounded,
          title: 'Management access required',
          message: 'Reports are available to supervisors, managers and owners.',
        ),
      );
    }
    final colors = context.jadeColors;
    final revenue = pickAmount(_summary, ['totalRevenuePesewas']) ?? 0;
    final receipts = pickAmount(_summary, ['totalSales'])?.round() ?? 0;
    final avgBasket = pickAmount(_summary, ['avgOrderValuePesewas']) ?? 0;
    final discounts = pickAmount(_summary, ['totalDiscountsPesewas']) ?? 0;
    final exportEnabled = !_loading && _error == null;
    final canMultiBranch =
        (widget.session.staff?.canSwitchBranches ?? false) &&
        widget.session.branches.length > 1;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Report centre'),
        actions: [
          IconButton(
            tooltip: 'Export & share snapshot',
            onPressed: exportEnabled ? _openExport : null,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: 'Refresh snapshot',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: ResponsiveLayout.listPadding(context),
          children: [
            PageIntro(
              eyebrow: 'REPORT CENTRE',
              title: 'Every figure, ready to share.',
              subtitle:
                  'Sales, stock, finance and operations — export any report '
                  'to Excel or share it in a tap.',
            ),
            OfflineBanner(
              api: widget.session.api,
              margin: const EdgeInsets.only(top: 12),
            ),
            const SizedBox(height: 14),
            JadePeriodBar(
              value: _period,
              presets: reportingPresets,
              onChanged: (range) {
                setState(() => _period = range);
                _load();
              },
            ),
            ReportScopeToggle(
              session: widget.session,
              allBranches: _allBranches,
              onChanged: (value) {
                setState(() => _allBranches = value);
                _load();
              },
            ),
            if (_loading) ...[
              const SizedBox(height: 12),
              const ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(99)),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            ],
            const SizedBox(height: 18),
            if (_error != null)
              InlineError(message: _error!, onRetry: _load)
            else
              ReportHero(
                eyebrow: 'SNAPSHOT · ${_period.label}',
                amountPesewas: revenue,
                caption:
                    '$_scopeTitle · open a report below for its full '
                    'breakdown',
                stats: [
                  ReportHeroStat(label: 'Receipts', value: '$receipts'),
                  ReportHeroStat(label: 'Avg basket', amountPesewas: avgBasket),
                  ReportHeroStat(label: 'Discounts', amountPesewas: discounts),
                ],
                onExport: exportEnabled ? _openExport : null,
                exportLabel: 'Export & share snapshot',
              ),
            const SizedBox(height: 14),
            const ReportExportHint(),
            const SizedBox(height: 24),
            _ReportGroup(
              title: 'Sales & revenue',
              subtitle: 'Where the money comes from, day by day',
              children: [
                _ReportLink(
                  icon: Icons.analytics_outlined,
                  accent: colors.primary,
                  title: 'Sales & performance',
                  subtitle:
                      'Revenue trend, team leaderboard, top products, tender '
                      'mix and trading hours',
                  onTap: () => _open(
                    ReportsPage(
                      session: widget.session,
                      initialRange: _period,
                      initialAllBranches: _allBranches,
                      embedded: true,
                    ),
                  ),
                ),
                _ReportLink(
                  icon: Icons.show_chart_rounded,
                  accent: colors.primary,
                  title: 'Daily sales',
                  subtitle:
                      'Revenue, receipts and average basket for every day, '
                      'with POS units sold',
                  onTap: () => _open(
                    DailySalesReportPage(
                      session: widget.session,
                      initialRange: _period,
                      initialAllBranches: _allBranches,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            _ReportGroup(
              title: 'Stock & supply',
              subtitle: 'What is on the shelf and what is on order',
              children: [
                _ReportLink(
                  icon: Icons.inventory_2_outlined,
                  accent: colors.primary,
                  title: 'Inventory & expiry',
                  subtitle:
                      'Stock valuation, daily movement, units in and out and '
                      'batches expiring within 90 days',
                  onTap: () => _open(
                    InventoryReportPage(
                      session: widget.session,
                      initialRange: _period,
                      initialAllBranches: _allBranches,
                    ),
                  ),
                ),
                _ReportLink(
                  icon: Icons.local_shipping_outlined,
                  accent: JadeTheme.gold,
                  title: 'Procurement',
                  subtitle:
                      'Purchase orders, paid vs outstanding and supplier '
                      'exposure with overdue deliveries',
                  onTap: () => _open(
                    ProcurementReportPage(
                      session: widget.session,
                      initialRange: _period,
                      initialAllBranches: _allBranches,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            _ReportGroup(
              title: 'Finance',
              subtitle: 'Spending, margins and what is owed to the state',
              children: [
                _ReportLink(
                  icon: Icons.account_balance_wallet_outlined,
                  accent: JadeTheme.jade,
                  title: 'Profit & loss',
                  subtitle: _canSeeFinance
                      ? 'Revenue to net profit, tax collected and ledger cash '
                            'flow by day'
                      : 'Managers and owners only',
                  onTap: _canSeeFinance
                      ? () => _open(
                          ProfitLossReportPage(
                            session: widget.session,
                            initialRange: _period,
                            initialAllBranches: _allBranches,
                          ),
                        )
                      : null,
                ),
                _ReportLink(
                  icon: Icons.receipt_long_outlined,
                  accent: colors.warning,
                  title: 'Expenses',
                  subtitle:
                      'Operating spend by category with the full expense '
                      'register',
                  onTap: () => _open(
                    ExpensesReportPage(
                      session: widget.session,
                      initialRange: _period,
                      initialAllBranches: _allBranches,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            _ReportGroup(
              title: 'Operations',
              subtitle: 'Closing the day and reading the network',
              children: [
                _ReportLink(
                  icon: Icons.fact_check_outlined,
                  accent: colors.primaryStrong,
                  title: 'End of day',
                  subtitle:
                      'Daily cash, MoMo and card reconciliation with variances '
                      '— active branch only',
                  onTap: () => _open(
                    EodReportPage(
                      session: widget.session,
                      initialRange: _period,
                    ),
                  ),
                ),
                _ReportLink(
                  icon: Icons.storefront_outlined,
                  accent: JadeTheme.gold,
                  title: 'Branch network',
                  subtitle:
                      "Every branch's stock value, staffing and today's "
                      'trading side by side',
                  onTap: () => _open(BranchReportPage(session: widget.session)),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Builder(
              builder: (context) {
                final lines = <String>[
                  'The period and branch scope above carry into the reports '
                      'that support them.',
                  if (canMultiBranch && _allBranches)
                    'Stock movement, end-of-day reconciliation and POS unit '
                        'counts are recorded per branch, so those sections '
                        'use the active branch.',
                  if (canMultiBranch && !_allBranches)
                    'Switch to "All branches" to combine branch totals on '
                        'reports that support it.',
                  if (!_canSeeFinance)
                    'Profit & loss, tax and cash flow are limited to '
                        'managers and owners.',
                ];
                return ReportNoteCard(
                  text: lines.join(' '),
                  icon: Icons.info_outline_rounded,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// A titled group of report links that share one surface.
class _ReportGroup extends StatelessWidget {
  const _ReportGroup({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title, subtitle: subtitle),
        const SizedBox(height: 10),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 64),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ReportLink extends StatelessWidget {
  const _ReportLink({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;

  /// Null renders the row locked (role does not have access).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final locked = onTap == null;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
        child: Row(
          children: [
            JadeIconBox(
              locked ? Icons.lock_outline_rounded : icon,
              size: 40,
              color: locked ? colors.muted : accent,
              background: locked
                  ? colors.surfaceAlt
                  : accent.withValues(alpha: 0.11),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.3,
                      color: colors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              locked ? Icons.lock_outline_rounded : Icons.chevron_right_rounded,
              size: 20,
              color: colors.muted,
            ),
          ],
        ),
      ),
    );
  }
}
