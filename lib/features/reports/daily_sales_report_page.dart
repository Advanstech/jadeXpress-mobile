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

/// Daily sales report: combined online + till revenue per day from
/// `GET /reporting/by-day` and `/reporting/summary`, enriched with POS
/// receipts and units from `GET /sales/daily-totals` when a single branch is
/// in scope (the daily-totals endpoint always reads the active branch).
class DailySalesReportPage extends StatefulWidget {
  const DailySalesReportPage({
    super.key,
    required this.session,
    this.initialRange,
    this.initialAllBranches = false,
  });

  final SessionController session;
  final JadeDateRange? initialRange;
  final bool initialAllBranches;

  @override
  State<DailySalesReportPage> createState() => _DailySalesReportPageState();
}

class _DaySales {
  const _DaySales({
    required this.date,
    required this.revenue,
    required this.receipts,
    required this.posSales,
    required this.posRevenue,
    required this.posUnits,
  });

  final String date;
  final num revenue;
  final int receipts;
  final int posSales;
  final num posRevenue;
  final int posUnits;

  num get avgOrder => receipts > 0 ? revenue / receipts : 0;
}

enum _DayMetric { revenue, receipts, basket }

class _DailySalesReportPageState extends State<DailySalesReportPage> {
  late JadeDateRange _period;
  bool _allBranches = false;
  bool _loading = true;
  String? _error;

  Map<String, dynamic> _summary = const {};
  List<Map<String, dynamic>> _byDay = const [];
  List<Map<String, dynamic>> _posDaily = const [];

  _DayMetric _metric = _DayMetric.revenue;

  /// How many day rows the "Trading days" list renders. All-time ranges can
  /// carry hundreds of days — the list pages in chunks instead of building
  /// every tile up front.
  static const _dayPageSize = 15;
  int _visibleDays = _dayPageSize;

  @override
  void initState() {
    super.initState();
    _period = reportInitialRange(widget.initialRange);
    _allBranches =
        widget.initialAllBranches &&
        (widget.session.staff?.canSwitchBranches ?? false) &&
        widget.session.branches.length > 1;
    _load();
  }

  String get _scopeTitle => reportScopeLabel(widget.session, _allBranches);

  Future<void> _load() async {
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
        if (!_allBranches)
          widget.session.api.get('sales/daily-totals', query: range.query)
        else
          Future<dynamic>.value(const <dynamic>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = reportMap(results[0]);
        _byDay = reportRows(results[1]);
        _posDaily = reportRows(results[2]);
        _visibleDays = _dayPageSize;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
          _summary = const {};
          _byDay = const [];
          _posDaily = const [];
        });
      }
    }
  }

  /// Merges the reporting day rows (online + till) with the branch-only POS
  /// daily totals. Chronological, oldest first.
  List<_DaySales> get _days {
    final revenue = <String, num>{};
    final receipts = <String, int>{};
    final posRevenue = <String, num>{};
    final posSales = <String, int>{};
    final posUnits = <String, int>{};

    void addDate(String date) {
      revenue.putIfAbsent(date, () => 0);
      receipts.putIfAbsent(date, () => 0);
    }

    for (final row in _byDay) {
      final date = '${row['date'] ?? ''}'.split('T').first;
      if (date.isEmpty) continue;
      addDate(date);
      revenue[date] = revenue[date]! + (pickAmount(row, ['revenue']) ?? 0);
      receipts[date] =
          receipts[date]! + (pickAmount(row, ['count'])?.round() ?? 0);
    }
    for (final row in _posDaily) {
      final date = '${row['day'] ?? ''}'.split('T').first;
      if (date.isEmpty) continue;
      addDate(date);
      posRevenue[date] =
          (posRevenue[date] ?? 0) + (pickAmount(row, ['revenuePesewas']) ?? 0);
      posSales[date] =
          (posSales[date] ?? 0) +
          (pickAmount(row, ['saleCount'])?.round() ?? 0);
      posUnits[date] =
          (posUnits[date] ?? 0) +
          (pickAmount(row, ['unitsSold'])?.round() ?? 0);
    }

    final dates = revenue.keys.toList()..sort();
    return [
      for (final date in dates)
        _DaySales(
          date: date,
          revenue: revenue[date] ?? 0,
          receipts: receipts[date] ?? 0,
          posSales: posSales[date] ?? 0,
          posRevenue: posRevenue[date] ?? 0,
          posUnits: posUnits[date] ?? 0,
        ),
    ];
  }

  List<Map<String, dynamic>> _seriesRows(List<_DaySales> days) => [
    for (final day in days)
      {
        'date': day.date,
        'revenue': day.revenue,
        'count': day.receipts,
        'avgOrder': day.avgOrder,
      },
  ];

  Future<void> _openExport() =>
      showReportExportSheet(context, buildDocument: _buildDocument);

  ReportDocument _buildDocument() {
    final days = _days;
    final totalRevenue =
        pickAmount(_summary, ['totalRevenuePesewas']) ??
        days.fold<num>(0, (sum, day) => sum + day.revenue);
    final totalReceipts =
        pickAmount(_summary, ['totalSales'])?.round() ??
        days.fold<int>(0, (sum, day) => sum + day.receipts);
    final avgBasket =
        pickAmount(_summary, ['avgOrderValuePesewas']) ??
        (totalReceipts > 0 ? totalRevenue / totalReceipts : 0);
    final discounts = pickAmount(_summary, ['totalDiscountsPesewas']) ?? 0;

    final best = days.fold<_DaySales?>(
      null,
      (top, day) => top == null || day.revenue > top.revenue ? day : top,
    );
    final totalPosSales = days.fold<int>(0, (sum, day) => sum + day.posSales);
    final totalPosRevenue = days.fold<num>(
      0,
      (sum, day) => sum + day.posRevenue,
    );
    final totalPosUnits = days.fold<int>(0, (sum, day) => sum + day.posUnits);
    final activeDays = days.where((day) => day.receipts > 0).length;

    final kpis = <ReportKpi>[
      ReportKpi(
        label: 'Period revenue',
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
        label: 'Trading days',
        cell: ReportCell.integer(activeDays),
        caption: '${days.length} day${days.length == 1 ? '' : 's'} on report',
      ),
      if (best != null)
        ReportKpi(
          label: 'Best day',
          cell: ReportCell.money(best.revenue),
          caption: '${dayLabel(best.date)} · ${best.receipts} receipts',
        ),
      if (!_allBranches)
        ReportKpi(
          label: 'POS units sold',
          cell: ReportCell.integer(totalPosUnits),
          caption: '$totalPosSales POS receipts · ${money(totalPosRevenue)}',
        ),
    ];

    final tables = <ReportTable>[
      ReportTable(
        title: 'Daily performance',
        description: _allBranches
            ? 'Combined revenue and receipts per day. POS unit counts are '
                  'recorded per branch and are omitted in the all-branches view.'
            : 'Revenue, receipts and average basket per day, with POS sales '
                  'and units sold for the active branch.',
        headers: [
          'Date',
          'Revenue (GH₵)',
          'Receipts',
          'Avg basket (GH₵)',
          if (!_allBranches) ...['POS sales', 'POS units'],
        ],
        rows: [
          for (final day in days)
            [
              ReportCell.date(day.date),
              ReportCell.money(day.revenue),
              ReportCell.integer(day.receipts),
              ReportCell.money(day.avgOrder.round()),
              if (!_allBranches) ...[
                ReportCell.integer(day.posSales),
                ReportCell.integer(day.posUnits),
              ],
            ],
        ],
        totals: [
          const ReportCell.text('Total'),
          ReportCell.money(totalRevenue),
          ReportCell.integer(totalReceipts),
          ReportCell.money(avgBasket.round()),
          if (!_allBranches) ...[
            ReportCell.integer(totalPosSales),
            ReportCell.integer(totalPosUnits),
          ],
        ],
      ),
    ];

    return ReportDocument(
      title: 'Daily sales report',
      subtitle: 'Revenue, receipts and average basket day by day',
      periodLabel: _period.label,
      scopeLabel: _scopeTitle,
      generatedAt: DateTime.now(),
      kpis: kpis,
      tables: tables,
      notes: [
        'Revenue combines completed and partially refunded POS sales with paid storefront orders.',
        'Receipts count completed POS sales and paid storefront orders. Discounts are recorded on POS sales.',
        if (!_allBranches)
          'POS sales and units come from the active branch only; online orders have no unit count in this report.'
        else
          'POS unit counts read the active branch only, so they are omitted when every branch is combined.',
        'Average basket is revenue divided by receipts for the day.',
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final days = _days;
    final totalRevenue =
        pickAmount(_summary, ['totalRevenuePesewas']) ??
        days.fold<num>(0, (sum, day) => sum + day.revenue);
    final totalReceipts =
        pickAmount(_summary, ['totalSales'])?.round() ??
        days.fold<int>(0, (sum, day) => sum + day.receipts);
    final avgBasket =
        pickAmount(_summary, ['avgOrderValuePesewas']) ??
        (totalReceipts > 0 ? totalRevenue / totalReceipts : 0);
    final discounts = pickAmount(_summary, ['totalDiscountsPesewas']) ?? 0;
    final best = days.fold<_DaySales?>(
      null,
      (top, day) => top == null || day.revenue > top.revenue ? day : top,
    );
    final avgDaily = days.isNotEmpty ? totalRevenue / days.length : 0;
    final totalPosSales = days.fold<int>(0, (sum, day) => sum + day.posSales);
    final totalPosUnits = days.fold<int>(0, (sum, day) => sum + day.posUnits);
    final exportEnabled = !_loading && _error == null;
    final range = reportRange(_period);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Daily sales'),
        actions: [
          IconButton(
            tooltip: 'Export & share report',
            onPressed: exportEnabled ? _openExport : null,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: 'Refresh daily sales',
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
              eyebrow: 'SALES REPORT',
              title: 'Every day, counted.',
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
                eyebrow: 'PERIOD REVENUE · ${_period.label}',
                amountPesewas: totalRevenue,
                caption:
                    '$totalReceipts receipt${totalReceipts == 1 ? '' : 's'} across '
                    '${days.length} day${days.length == 1 ? '' : 's'} · '
                    'avg basket ${money(avgBasket)}',
                stats: [
                  ReportHeroStat(label: 'Receipts', value: '$totalReceipts'),
                  ReportHeroStat(label: 'Avg basket', amountPesewas: avgBasket),
                  ReportHeroStat(label: 'Discounts', amountPesewas: discounts),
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
                    label: 'Best day',
                    amountPesewas: best?.revenue ?? 0,
                    tone: ReportTone.positive,
                    caption: best == null
                        ? 'no sales yet'
                        : dayLabel(best.date),
                  ),
                  ReportMetric(
                    label: 'Avg / day',
                    amountPesewas: avgDaily.round(),
                    caption: days.isEmpty
                        ? '—'
                        : '${days.length} days on report',
                  ),
                  ReportMetric(
                    label: 'Trading days',
                    value: '${days.where((day) => day.receipts > 0).length}',
                    caption: 'days with receipts',
                  ),
                ],
              ),
              if (!_allBranches) ...[
                const SizedBox(height: 12),
                JadeMetricRow(
                  children: [
                    ReportMetric(
                      label: 'POS receipts',
                      value: '$totalPosSales',
                      caption: 'completed till sales',
                    ),
                    ReportMetric(
                      label: 'POS units sold',
                      value: '$totalPosUnits',
                      tone: ReportTone.positive,
                      caption: 'units across POS receipts',
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              const SectionHeader(
                'Daily trend',
                subtitle: 'Drag across the line to inspect any day',
              ),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SegmentedButton<_DayMetric>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: const [
                          ButtonSegment(
                            value: _DayMetric.revenue,
                            label: Text('Revenue'),
                          ),
                          ButtonSegment(
                            value: _DayMetric.receipts,
                            label: Text('Receipts'),
                          ),
                          ButtonSegment(
                            value: _DayMetric.basket,
                            label: Text('Basket'),
                          ),
                        ],
                        selected: {_metric},
                        onSelectionChanged: (value) {
                          setState(() => _metric = value.first);
                        },
                      ),
                      const SizedBox(height: 14),
                      Builder(
                        builder: (context) {
                          final dense = denseDaily(
                            _seriesRows(days),
                            keys: const ['revenue', 'count', 'avgOrder'],
                            from: range.from,
                            to: range.to,
                          );
                          final (label, key, format, color) = switch (_metric) {
                            _DayMetric.revenue => (
                              'Revenue',
                              'revenue',
                              money,
                              colors.primary,
                            ),
                            _DayMetric.receipts => (
                              'Receipts',
                              'count',
                              (num v) => '${v.round()}',
                              JadeTheme.gold,
                            ),
                            _DayMetric.basket => (
                              'Avg basket',
                              'avgOrder',
                              money,
                              colors.primaryStrong,
                            ),
                          };
                          return JadeLineChart(
                            key: ValueKey(_metric),
                            dates: dense.dates,
                            height: 230,
                            emptyMessage:
                                'No sales recorded in this period yet.',
                            series: [
                              ChartSeries(
                                label: label,
                                color: color,
                                values: dense.values[key]!,
                                fill: true,
                                format: format,
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Trading days',
                subtitle: 'Newest first · revenue, receipts and POS units',
              ),
              const SizedBox(height: 10),
              if (days.isEmpty)
                const ReportEmptyCard(
                  text: 'No sales recorded in this period yet.',
                  icon: Icons.receipt_long_outlined,
                )
              else ...[
                Card(
                  child: Column(
                    children: [
                      for (
                        var i = days.length - 1;
                        i >= days.length - _visibleDays && i >= 0;
                        i--
                      ) ...[
                        if (i < days.length - 1)
                          const Divider(height: 1, indent: 60),
                        _DaySalesTile(
                          day: days[i],
                          showPos: !_allBranches,
                          maxRevenue: best?.revenue ?? 0,
                          colors: colors,
                        ),
                      ],
                      if (days.length > _visibleDays)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: TextButton.icon(
                            onPressed: () => setState(
                              () => _visibleDays += _dayPageSize,
                            ),
                            icon: const Icon(
                              Icons.expand_more_rounded,
                              size: 18,
                            ),
                            label: Text(
                              'Show ${(_visibleDays + _dayPageSize).clamp(0, days.length) - _visibleDays} older days '
                              '(${days.length - _visibleDays} remaining)',
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_allBranches) ...[
                  const SizedBox(height: 10),
                  const ReportNoteCard(
                    text:
                        'POS units sold are recorded for the active branch '
                        'only. Switch the scope back to your branch to see '
                        'units beside each day.',
                    icon: Icons.swap_horiz_rounded,
                  ),
                ],
              ],
              const SizedBox(height: 8),
              const ReportNoteCard(
                text:
                    'Revenue combines completed and partially refunded POS '
                    'sales with paid storefront orders. Export for the full '
                    'per-day table with totals.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DaySalesTile extends StatelessWidget {
  const _DaySalesTile({
    required this.day,
    required this.showPos,
    required this.maxRevenue,
    required this.colors,
  });

  final _DaySales day;
  final bool showPos;
  final num maxRevenue;
  final JadeColors colors;

  @override
  Widget build(BuildContext context) {
    final fraction = maxRevenue > 0
        ? (day.revenue / maxRevenue).toDouble().clamp(0.0, 1.0)
        : 0.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          JadeIconBox(
            Icons.calendar_today_rounded,
            size: 36,
            color: colors.primary,
            background: colors.primaryContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        dayLabel(day.date),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      money(day.revenue),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: colors.primaryStrong,
                        fontFeatures: JadeTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: fraction,
                    minHeight: 4,
                    backgroundColor: colors.surfaceAlt,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    '${day.receipts} receipt${day.receipts == 1 ? '' : 's'}',
                    'avg ${money(day.avgOrder.round())}',
                    if (showPos && (day.posSales > 0 || day.posUnits > 0))
                      'POS ${day.posSales} · ${day.posUnits} units',
                  ].join('  ·  '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: colors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
