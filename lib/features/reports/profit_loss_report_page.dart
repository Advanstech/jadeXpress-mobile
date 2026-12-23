import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/line_chart.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'report_data.dart';
import 'report_export.dart';
import 'report_widgets.dart';

/// Profit & loss report: revenue through to net profit, tax collected and
/// ledger cash flow from `GET /accounting/pl`, `/accounting/cash-flow` and
/// `/accounting/tax`. The API restricts these books to managers and owners
/// (`roleLevel >= 4`), so the page shows a lock explanation instead of a
/// failing request for anyone below that.
class ProfitLossReportPage extends StatefulWidget {
  const ProfitLossReportPage({
    super.key,
    required this.session,
    this.initialRange,
    this.initialAllBranches = false,
  });

  final SessionController session;
  final JadeDateRange? initialRange;
  final bool initialAllBranches;

  @override
  State<ProfitLossReportPage> createState() => _ProfitLossReportPageState();
}

class _ProfitLossReportPageState extends State<ProfitLossReportPage> {
  late JadeDateRange _period;
  bool _allBranches = false;
  bool _loading = true;
  String? _error;

  Map<String, dynamic> _pl = const {};
  List<Map<String, dynamic>> _cashFlow = const [];
  Map<String, dynamic> _tax = const {};

  bool get _canView => (widget.session.staff?.roleLevel ?? 0) >= 4;

  @override
  void initState() {
    super.initState();
    _period = reportInitialRange(widget.initialRange);
    _allBranches =
        widget.initialAllBranches &&
        (widget.session.staff?.canSwitchBranches ?? false) &&
        widget.session.branches.length > 1;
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
        widget.session.api.get(
          'accounting/pl',
          query: {'period': 'daily', ...query},
        ),
        widget.session.api.get('accounting/cash-flow', query: query),
        widget.session.api.get('accounting/tax', query: query),
      ]);
      if (!mounted) return;
      setState(() {
        _pl = reportMap(results[0]);
        _cashFlow = reportRows(results[1]);
        _tax = reportMap(results[2]);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
          _pl = const {};
          _cashFlow = const [];
          _tax = const {};
        });
      }
    }
  }

  num _plValue(String key) => pickAmount(_pl, [key]) ?? 0;

  num _taxValue(String key) => pickAmount(_tax, [key]) ?? 0;

  num _rate(String key) {
    final rates = _tax['rates'];
    if (rates is Map) {
      return pickAmount(Map<String, dynamic>.from(rates), [key]) ?? 0;
    }
    return 0;
  }

  static ReportTone _toneFor(num value) => value < 0
      ? ReportTone.danger
      : (value > 0 ? ReportTone.positive : ReportTone.neutral);

  static String _pct(num value) {
    final fixed = value.toStringAsFixed(1);
    final trimmed = fixed.endsWith('.0')
        ? fixed.substring(0, fixed.length - 2)
        : fixed;
    return '$trimmed%';
  }

  List<Map<String, dynamic>> get _sortedFlow {
    final rows = [..._cashFlow];
    rows.sort((a, b) => '${a['date'] ?? ''}'.compareTo('${b['date'] ?? ''}'));
    return rows;
  }

  Future<void> _openExport() =>
      showReportExportSheet(context, buildDocument: _buildDocument);

  ReportDocument _buildDocument() {
    final revenue = _plValue('revenuePesewas');
    final refunds = _plValue('refundsPesewas');
    final cogs = _plValue('cogsPesewas');
    final gross = _plValue('grossProfitPesewas');
    final expenses = _plValue('expensesPesewas');
    final net = _plValue('netProfitPesewas');
    final vat = _taxValue('vatTotalPesewas');
    final nhil = _taxValue('nhilTotalPesewas');
    final getfund = _taxValue('getfundTotalPesewas');
    final taxTotal = _taxValue('combinedTaxPesewas');
    num share(num value) => revenue > 0 ? value / revenue : 0;

    final flows = _sortedFlow;
    final inflow = flows.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['inflow']) ?? 0),
    );
    final outflow = flows.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['outflow']) ?? 0),
    );
    final netFlow = flows.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['net']) ?? 0),
    );
    final taxNote = pickString(_tax, ['note']) ?? 'Ghana VAT, NHIL and GETFund';

    final kpis = <ReportKpi>[
      ReportKpi(
        label: 'Revenue',
        cell: ReportCell.money(revenue),
        caption: 'POS sales · ${_period.label}',
      ),
      ReportKpi(
        label: 'Gross profit',
        cell: ReportCell.money(gross, tone: _toneFor(gross)),
        caption: revenue > 0
            ? '${(gross / revenue * 100).toStringAsFixed(1)}% gross margin'
            : 'revenue − refunds − COGS',
      ),
      ReportKpi(
        label: 'Operating expenses',
        cell: ReportCell.money(expenses, tone: ReportTone.warning),
        caption: 'recorded expenses in the window',
      ),
      ReportKpi(
        label: 'Net profit',
        cell: ReportCell.money(net, tone: _toneFor(net)),
        caption: revenue > 0
            ? '${(net / revenue * 100).toStringAsFixed(1)}% net margin'
            : 'gross profit − expenses',
      ),
      ReportKpi(
        label: 'Refunds',
        cell: ReportCell.money(refunds, tone: ReportTone.warning),
        caption: 'approved refund requests',
      ),
      ReportKpi(
        label: 'Cost of goods',
        cell: ReportCell.money(cogs),
        caption: 'cost of stock sold, net of returns',
      ),
      ReportKpi(
        label: 'Tax collected',
        cell: ReportCell.money(taxTotal, tone: ReportTone.gold),
        caption: taxNote,
      ),
      ReportKpi(
        label: 'Ledger net cash',
        cell: ReportCell.money(netFlow, tone: _toneFor(netFlow)),
        caption: 'money in ${money(inflow)} · out ${money(outflow)}',
      ),
    ];

    final tables = <ReportTable>[
      ReportTable(
        title: 'Profit & loss statement',
        description:
            'Revenue through to net profit for the window, with every line '
            'shown as a share of revenue.',
        headers: const ['Line item', 'Amount (GH₵)', '% of revenue'],
        rows: [
          [
            const ReportCell.text('Revenue'),
            ReportCell.money(revenue),
            ReportCell.percent(share(revenue)),
          ],
          [
            const ReportCell.text('Less: refunds'),
            ReportCell.money(refunds, tone: ReportTone.warning),
            ReportCell.percent(share(refunds)),
          ],
          [
            const ReportCell.text('Less: cost of goods sold'),
            ReportCell.money(cogs, tone: ReportTone.warning),
            ReportCell.percent(share(cogs)),
          ],
          [
            const ReportCell.text('Gross profit'),
            ReportCell.money(gross, tone: _toneFor(gross)),
            ReportCell.percent(share(gross)),
          ],
          [
            const ReportCell.text('Less: operating expenses'),
            ReportCell.money(expenses, tone: ReportTone.warning),
            ReportCell.percent(share(expenses)),
          ],
          [
            const ReportCell.text('Net profit'),
            ReportCell.money(net, tone: _toneFor(net)),
            ReportCell.percent(share(net)),
          ],
        ],
      ),
      ReportTable(
        title: 'Tax summary',
        description: taxNote,
        headers: const ['Tax', 'Rate', 'Amount (GH₵)'],
        rows: [
          [
            const ReportCell.text('VAT'),
            ReportCell.text(_pct(_rate('vatPct'))),
            ReportCell.money(vat),
          ],
          [
            const ReportCell.text('NHIL'),
            ReportCell.text(_pct(_rate('nhilPct'))),
            ReportCell.money(nhil),
          ],
          [
            const ReportCell.text('GETFund'),
            ReportCell.text(_pct(_rate('getfundPct'))),
            ReportCell.money(getfund),
          ],
        ],
        totals: [
          const ReportCell.text('Total tax collected'),
          const ReportCell.text(''),
          ReportCell.money(taxTotal),
        ],
      ),
      if (flows.isNotEmpty)
        ReportTable(
          title: 'Cash flow by day',
          description:
              'Ledger money in and money out per day. Non-cash cost of goods '
              'postings are excluded.',
          headers: const [
            'Date',
            'Money in (GH₵)',
            'Money out (GH₵)',
            'Net (GH₵)',
          ],
          rows: [
            for (final row in flows)
              [
                ReportCell.date(row['date']),
                ReportCell.money(
                  pickAmount(row, ['inflow']) ?? 0,
                  tone: ReportTone.positive,
                ),
                ReportCell.money(
                  pickAmount(row, ['outflow']) ?? 0,
                  tone: ReportTone.danger,
                ),
                ReportCell.money(
                  pickAmount(row, ['net']) ?? 0,
                  tone: _toneFor(pickAmount(row, ['net']) ?? 0),
                ),
              ],
          ],
          totals: [
            const ReportCell.text('Total'),
            ReportCell.money(inflow),
            ReportCell.money(outflow),
            ReportCell.money(netFlow, tone: _toneFor(netFlow)),
          ],
        ),
    ];

    return ReportDocument(
      title: 'Profit & loss report',
      subtitle: 'Revenue, margins, tax and cash flow',
      periodLabel: _period.label,
      scopeLabel: _scopeTitle,
      generatedAt: DateTime.now(),
      kpis: kpis,
      tables: tables,
      notes: const [
        'Revenue covers POS sales in the selected window; online storefront orders are reported in the Sales & performance report.',
        'Gross profit = revenue − refunds − cost of goods sold. Net profit = gross profit − operating expenses.',
        'Refunds count approved refund requests processed in the window; cost of goods follows stock movements for sales less returned stock.',
        'Cash flow reads the ledger credits and debits and excludes non-cash cost of goods postings.',
        'Tax figures are the VAT, NHIL and GETFund amounts recorded on POS sales, shown beside the configured rates.',
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    if (!_canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('Profit & loss')),
        body: const EmptyState(
          icon: Icons.lock_outline_rounded,
          title: 'Manager access required',
          message:
              'Profit & loss, tax and cash flow are limited to managers and '
              'owners.',
        ),
      );
    }
    final revenue = _plValue('revenuePesewas');
    final refunds = _plValue('refundsPesewas');
    final cogs = _plValue('cogsPesewas');
    final gross = _plValue('grossProfitPesewas');
    final expenses = _plValue('expensesPesewas');
    final net = _plValue('netProfitPesewas');
    final taxTotal = _taxValue('combinedTaxPesewas');
    final grossMargin = revenue > 0 ? gross / revenue : 0;
    final netMargin = revenue > 0 ? net / revenue : 0;
    final exportEnabled = !_loading && _error == null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profit & loss'),
        actions: [
          IconButton(
            tooltip: 'Export & share report',
            onPressed: exportEnabled ? _openExport : null,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: 'Refresh profit & loss',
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
              eyebrow: 'FINANCE REPORT',
              title: 'From revenue to net profit.',
              subtitle: '$_scopeTitle · ${_period.label}',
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
            else ...[
              ReportHero(
                eyebrow: 'NET PROFIT · ${_period.label}',
                amountPesewas: net,
                valueTone: _toneFor(net),
                caption: revenue > 0
                    ? 'Gross margin ${(grossMargin * 100).toStringAsFixed(1)}%'
                          ' · Net margin '
                          '${(netMargin * 100).toStringAsFixed(1)}% of revenue'
                    : 'No POS revenue recorded in this window.',
                stats: [
                  ReportHeroStat(label: 'Revenue', amountPesewas: revenue),
                  ReportHeroStat(
                    label: 'Gross profit',
                    amountPesewas: gross,
                    tone: _toneFor(gross),
                  ),
                  ReportHeroStat(
                    label: 'Net margin',
                    value: revenue > 0
                        ? '${(netMargin * 100).toStringAsFixed(1)}%'
                        : '—',
                    tone: _toneFor(net),
                  ),
                ],
                onExport: exportEnabled ? _openExport : null,
                exportLabel: 'Export & share report',
              ),
              const SizedBox(height: 14),
              const ReportExportHint(),
              const SizedBox(height: 16),
              JadeMetricRow(
                children: [
                  ReportMetric(
                    label: 'Revenue',
                    amountPesewas: revenue,
                    caption: 'POS sales',
                  ),
                  ReportMetric(
                    label: 'Cost of goods',
                    amountPesewas: cogs,
                    tone: ReportTone.warning,
                    caption: 'stock sold, net of returns',
                  ),
                  ReportMetric(
                    label: 'Refunds',
                    amountPesewas: refunds,
                    tone: refunds > 0 ? ReportTone.warning : ReportTone.neutral,
                    caption: 'approved requests',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              JadeMetricRow(
                children: [
                  ReportMetric(
                    label: 'Gross profit',
                    amountPesewas: gross,
                    tone: _toneFor(gross),
                    caption: revenue > 0
                        ? '${(grossMargin * 100).toStringAsFixed(1)}% margin'
                        : 'after refunds & COGS',
                  ),
                  ReportMetric(
                    label: 'Expenses',
                    amountPesewas: expenses,
                    tone: ReportTone.warning,
                    caption: 'operating spend',
                  ),
                  ReportMetric(
                    label: 'Net profit',
                    amountPesewas: net,
                    tone: _toneFor(net),
                    caption: revenue > 0
                        ? '${(netMargin * 100).toStringAsFixed(1)}% margin'
                        : 'bottom line',
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Profit bridge',
                subtitle: 'How revenue becomes net profit, line by line',
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: _PnlBridge(pl: _pl),
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Cash flow',
                subtitle: 'Money in vs money out per day, from the ledger',
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                  child: Builder(
                    builder: (context) {
                      final range = reportRange(_period);
                      final dense = denseDaily(
                        _cashFlow,
                        keys: const ['inflow', 'outflow'],
                        from: range.from,
                        to: range.to,
                      );
                      final inTotal = dense.values['inflow']!.fold<num>(
                        0,
                        (a, b) => a + b,
                      );
                      final outTotal = dense.values['outflow']!.fold<num>(
                        0,
                        (a, b) => a + b,
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          JadeLineChart(
                            dates: dense.dates,
                            height: 230,
                            emptyMessage: 'No cash moved in this period.',
                            series: [
                              ChartSeries(
                                label: 'In',
                                color: colors.primary,
                                values: dense.values['inflow']!,
                                fill: true,
                              ),
                              ChartSeries(
                                label: 'Out',
                                color: colors.danger,
                                values: dense.values['outflow']!,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _FlowTotal(
                                  label: 'Money in',
                                  amount: inTotal,
                                  color: colors.primary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _FlowTotal(
                                  label: 'Money out',
                                  amount: outTotal,
                                  color: colors.danger,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _FlowTotal(
                                  label: 'Net',
                                  amount: inTotal - outTotal,
                                  color: inTotal >= outTotal
                                      ? colors.primaryStrong
                                      : colors.danger,
                                ),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Tax collected',
                subtitle: 'VAT, NHIL and GETFund on POS sales',
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _TaxLine(
                        label: 'VAT',
                        rate: _pct(_rate('vatPct')),
                        amount: _taxValue('vatTotalPesewas'),
                        colors: colors,
                      ),
                      const Divider(height: 22),
                      _TaxLine(
                        label: 'NHIL',
                        rate: _pct(_rate('nhilPct')),
                        amount: _taxValue('nhilTotalPesewas'),
                        colors: colors,
                      ),
                      const Divider(height: 22),
                      _TaxLine(
                        label: 'GETFund',
                        rate: _pct(_rate('getfundPct')),
                        amount: _taxValue('getfundTotalPesewas'),
                        colors: colors,
                      ),
                      const Divider(height: 22),
                      _TaxLine(
                        label: 'Total tax collected',
                        rate: '',
                        amount: taxTotal,
                        colors: colors,
                        emphasised: true,
                      ),
                      if ((pickString(_tax, ['note']) ?? '').isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          pickString(_tax, ['note'])!,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.muted,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const ReportNoteCard(
                text:
                    'Revenue covers POS sales in this window; cash flow reads '
                    'ledger credits and debits (excluding non-cash cost of '
                    'goods postings). Export for the statement, tax and daily '
                    'cash-flow tables.',
                icon: Icons.account_balance_outlined,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TaxLine extends StatelessWidget {
  const _TaxLine({
    required this.label,
    required this.rate,
    required this.amount,
    required this.colors,
    this.emphasised = false,
  });

  final String label;
  final String rate;
  final num amount;
  final JadeColors colors;
  final bool emphasised;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: emphasised ? 14 : 13.5,
                    fontWeight: emphasised ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
              if (rate.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: JadeTheme.goldSoft,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    rate,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: JadeTheme.jadeDeep,
                      fontFeatures: JadeTheme.tabularFigures,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          money(amount),
          style: TextStyle(
            fontSize: emphasised ? 15 : 13.5,
            fontWeight: emphasised ? FontWeight.w800 : FontWeight.w700,
            color: emphasised ? colors.primaryStrong : colors.text,
            fontFeatures: JadeTheme.tabularFigures,
          ),
        ),
      ],
    );
  }
}

/// Revenue → refunds → cost of goods → gross → expenses → net, every figure
/// straight from `GET /accounting/pl`, so the cards above reconcile on screen.
class _PnlBridge extends StatelessWidget {
  const _PnlBridge({required this.pl});

  final Map<String, dynamic> pl;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    num v(String key) => pickAmount(pl, [key]) ?? 0;
    final revenue = v('revenuePesewas');
    final steps = <(String, num, Color, bool)>[
      ('Revenue', revenue, colors.primary, true),
      ('Refunds', -v('refundsPesewas'), colors.warning, false),
      ('Cost of goods', -v('cogsPesewas'), colors.warning, false),
      ('Gross profit', v('grossProfitPesewas'), colors.primaryStrong, true),
      ('Expenses', -v('expensesPesewas'), colors.danger, false),
      ('Net profit', v('netProfitPesewas'), JadeTheme.gold, true),
    ];
    if (revenue == 0 && steps.every((s) => s.$2 == 0)) {
      return Text(
        'No sales, refunds or expenses in this period.',
        style: TextStyle(color: colors.muted),
      );
    }
    final scale = steps.fold<num>(
      1,
      (max, step) => step.$2.abs() > max ? step.$2.abs() : max,
    );
    final reduce = MediaQuery.of(context).disableAnimations;
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 104,
                  child: Text(
                    steps[i].$1,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: steps[i].$4
                          ? FontWeight.w800
                          : FontWeight.w500,
                      color: steps[i].$4 ? null : colors.muted,
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => Align(
                      alignment: Alignment.centerLeft,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(
                          begin: reduce ? 1 : 0,
                          end: (steps[i].$2.abs() / scale).toDouble(),
                        ),
                        duration: Duration(milliseconds: 520 + i * 90),
                        curve: Curves.easeOutCubic,
                        builder: (context, fraction, _) => Container(
                          width: math.max(3, box.maxWidth * fraction),
                          height: steps[i].$4 ? 14 : 10,
                          decoration: BoxDecoration(
                            color: steps[i].$2 < 0 && steps[i].$4
                                ? colors.danger
                                : steps[i].$3.withValues(
                                    alpha: steps[i].$4 ? 0.9 : 0.55,
                                  ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 96,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      steps[i].$4
                          ? money(steps[i].$2)
                          : '− ${money(steps[i].$2.abs())}',
                      style: TextStyle(
                        fontWeight: steps[i].$4
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: steps[i].$4 && steps[i].$2 < 0
                            ? colors.danger
                            : null,
                        fontFeatures: JadeTheme.tabularFigures,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (revenue > 0) ...[
          const Divider(height: 18),
          Row(
            children: [
              Icon(Icons.percent_rounded, size: 16, color: colors.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Gross margin '
                  '${(v('grossProfitPesewas') / revenue * 100).toStringAsFixed(1)}%'
                  '  ·  Net margin '
                  '${(v('netProfitPesewas') / revenue * 100).toStringAsFixed(1)}%',
                  style: TextStyle(fontSize: 13, color: colors.muted),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _FlowTotal extends StatelessWidget {
  const _FlowTotal({
    required this.label,
    required this.amount,
    required this.color,
  });

  final String label;
  final num amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: colors.muted)),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              money(amount),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: color,
                fontFeatures: JadeTheme.tabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
