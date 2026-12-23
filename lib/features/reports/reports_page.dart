import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';

import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/line_chart.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/visuals.dart';
import 'report_export.dart';
import 'report_widgets.dart';

/// Executive sales & performance analytics for Owners, Managers, and
/// Supervisors (`GET /reporting/*`). Owners can toggle between the active
/// branch and all branches (`storeId=all`). Every section also exports as a
/// branded Excel workbook, CSV or shareable summary.
class ReportsPage extends StatefulWidget {
  const ReportsPage({
    super.key,
    required this.session,
    this.initialPeriod,
    this.initialRange,
    this.initialAllBranches = false,
    this.embedded = false,
  });

  final SessionController session;

  /// Lets the Reports hub open straight into a chosen window/scope.
  final JadePeriodPreset? initialPeriod;
  final JadeDateRange? initialRange;
  final bool initialAllBranches;

  /// True when pushed from the hub — keeps the app bar title short.
  final bool embedded;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  /// Reporting needs a bounded window on every call, so the bar here never
  /// offers "all time" and the state starts on the familiar 7 days.
  static const _reportPresets = [
    JadePeriodPreset.today,
    JadePeriodPreset.last7,
    JadePeriodPreset.last30,
    JadePeriodPreset.thisMonth,
  ];

  late JadeDateRange _period;
  bool _allBranches = false;
  bool _loading = true;
  String? _error;

  Map<String, dynamic> _summary = const {};
  List<Map<String, dynamic>> _byDay = const [];
  List<Map<String, dynamic>> _topProducts = const [];
  List<Map<String, dynamic>> _byCashier = const [];
  List<Map<String, dynamic>> _byCategory = const [];
  List<Map<String, dynamic>> _byTender = const [];
  List<Map<String, dynamic>> _heatmap = const [];

  _TrendMetric _metric = _TrendMetric.revenue;

  @override
  void initState() {
    super.initState();
    _period = reportInitialRange(
      widget.initialRange,
      fallback: widget.initialPeriod ?? JadePeriodPreset.last7,
    );
    _allBranches =
        widget.initialAllBranches &&
        (widget.session.staff?.canSwitchBranches ?? false) &&
        widget.session.branches.length > 1;
    _load();
  }

  String get _scopeTitle => _allBranches
      ? 'All branches combined'
      : (widget.session.activeStoreName ?? 'Active branch');

  Widget _salesHistoryChart(JadeColors colors) {
    final range = _period.from == null
        ? JadeDateRange.forPreset(JadePeriodPreset.last7)
        : _period;
    final dense = denseDaily(
      _byDay,
      keys: const ['revenue', 'count', 'avgOrder'],
      from: range.from,
      to: range.to,
    );
    final (label, key, format, color) = switch (_metric) {
      _TrendMetric.revenue => ('Revenue', 'revenue', money, colors.primary),
      _TrendMetric.receipts => (
        'Receipts',
        'count',
        (num v) => '${v.round()}',
        JadeTheme.gold,
      ),
      _TrendMetric.basket => (
        'Avg basket',
        'avgOrder',
        money,
        colors.primaryStrong,
      ),
    };
    return JadeLineChart(
      // Keyed so switching metric replays the draw-in.
      key: ValueKey(_metric),
      dates: dense.dates,
      height: 240,
      emptyMessage: 'No sales recorded in this period yet.',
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
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final range = _period.from == null
        ? JadeDateRange.forPreset(JadePeriodPreset.last7)
        : _period;
    final query = <String, dynamic>{
      ...range.query,
      if (_allBranches) 'storeId': 'all',
    };
    try {
      final results = await Future.wait<dynamic>([
        widget.session.api.get('reporting/summary', query: query),
        widget.session.api.get('reporting/by-day', query: query),
        widget.session.api.get(
          'reporting/top-products',
          query: {...query, 'limit': 50},
        ),
        widget.session.api.get('reporting/by-cashier', query: query),
        widget.session.api.get('reporting/by-category', query: query),
        widget.session.api.get('reporting/by-tender', query: query),
        widget.session.api.get('reporting/heatmap', query: query),
      ]);
      if (!mounted) return;
      List<Map<String, dynamic>> listOf(dynamic raw) => raw is List
          ? raw
                .whereType<Map>()
                .map((r) => Map<String, dynamic>.from(r))
                .toList()
          : const [];
      setState(() {
        _summary = results[0] is Map
            ? Map<String, dynamic>.from(results[0] as Map)
            : const {};
        _byDay = listOf(results[1]);
        _topProducts = listOf(results[2]);
        _byCashier = listOf(results[3]);
        _byCategory = listOf(results[4]);
        _byTender = listOf(results[5]);
        _heatmap = listOf(results[6]);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
          // Never leave the previous period's figures under the new label —
          // an uncached window offline must read as a failure, not as zeros.
          _summary = const {};
          _byDay = const [];
          _topProducts = const [];
          _byCashier = const [];
          _byCategory = const [];
          _byTender = const [];
          _heatmap = const [];
        });
      }
    }
  }

  Future<void> _openExport() =>
      showReportExportSheet(context, buildDocument: _buildDocument);

  /// ABC stock classes over the listed products: A takes the first 80% of
  /// revenue, B the next 15%, C the long tail.
  List<String> _abcClasses(List<Map<String, dynamic>> products) {
    final revenues = [
      for (final row in products) pickAmount(row, ['totalRevenuePesewas']) ?? 0,
    ];
    final total = revenues.fold<num>(0, (sum, value) => sum + value);
    if (total <= 0) return List.filled(products.length, 'C');
    var cumulative = 0.0;
    final classes = <String>[];
    for (final revenue in revenues) {
      final before = cumulative / total;
      classes.add(before < 0.80 ? 'A' : (before < 0.95 ? 'B' : 'C'));
      cumulative += revenue;
    }
    return classes;
  }

  static const _weekdays = [
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];

  static String _weekdayName(dynamic dow) {
    final index = dow is num ? dow.toInt() : int.tryParse('${dow ?? ''}') ?? 0;
    return _weekdays[index % 7];
  }

  static String _hourRange(dynamic hour) {
    final raw = hour is num ? hour.toInt() : int.tryParse('${hour ?? ''}') ?? 0;
    final start = raw % 24;
    final end = (start + 1) % 24;
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(start)}:00 – ${two(end)}:00';
  }

  List<ReportCell> _productReportRow(
    int index,
    List<String> abc,
    num totalRevenue,
  ) {
    final row = _topProducts[index];
    final revenue = pickAmount(row, ['totalRevenuePesewas']) ?? 0;
    final cls = index < abc.length ? abc[index] : 'C';
    final tone = cls == 'A'
        ? ReportTone.gold
        : (cls == 'B' ? ReportTone.positive : ReportTone.neutral);
    return [
      ReportCell.integer(index + 1),
      ReportCell.text('${row['productName'] ?? 'Product'}'),
      ReportCell.text('${row['productSku'] ?? '—'}'),
      ReportCell.integer(pickAmount(row, ['totalQtySold']) ?? 0),
      ReportCell.money(revenue),
      ReportCell.percent(totalRevenue > 0 ? revenue / totalRevenue : 0),
      ReportCell.text(cls, tone: tone),
    ];
  }

  List<ReportCell> _cashierReportRow(
    int rank,
    Map<String, dynamic> row,
    num totalRevenue,
  ) {
    final first = '${row['firstName'] ?? ''}'.trim();
    final last = '${row['lastName'] ?? ''}'.trim();
    final name = '$first $last'.trim();
    final revenue = pickAmount(row, ['totalRevenuePesewas']) ?? 0;
    return [
      ReportCell.integer(rank),
      ReportCell.text(name.isEmpty ? 'Staff #$rank' : name),
      ReportCell.integer(pickAmount(row, ['saleCount']) ?? 0),
      ReportCell.money(revenue),
      ReportCell.money(pickAmount(row, ['avgOrderValuePesewas']) ?? 0),
      ReportCell.percent(totalRevenue > 0 ? revenue / totalRevenue : 0),
    ];
  }

  ReportDocument _buildDocument() {
    final revenue = pickAmount(_summary, ['totalRevenuePesewas']) ?? 0;
    final salesCount = pickAmount(_summary, ['totalSales'])?.toInt() ?? 0;
    final avgBasket = pickAmount(_summary, ['avgOrderValuePesewas']) ?? 0;
    final discounts = pickAmount(_summary, ['totalDiscountsPesewas']) ?? 0;
    final abc = _abcClasses(_topProducts);

    final dailyRows = [..._byDay]
      ..sort((a, b) => '${a['date'] ?? ''}'.compareTo('${b['date'] ?? ''}'));
    final dayRevenueTotal = dailyRows.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['revenue']) ?? 0),
    );
    final dayCountTotal = dailyRows.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['count']) ?? 0),
    );

    Map<String, dynamic>? bestDay;
    for (final row in dailyRows) {
      if ((pickAmount(row, ['revenue']) ?? 0) >
          (pickAmount(bestDay ?? const {}, ['revenue']) ?? -1)) {
        bestDay = row;
      }
    }

    Map<String, dynamic>? peakRow;
    for (final row in _heatmap) {
      if ((pickAmount(row, ['revenue']) ?? 0) >
          (pickAmount(peakRow ?? const {}, ['revenue']) ?? -1)) {
        peakRow = row;
      }
    }

    final productRevenueTotal = _topProducts.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['totalRevenuePesewas']) ?? 0),
    );
    final productQtyTotal = _topProducts.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['totalQtySold']) ?? 0),
    );

    final cashierRevenueTotal = _byCashier.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['totalRevenuePesewas']) ?? 0),
    );
    final cashierCountTotal = _byCashier.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['saleCount']) ?? 0),
    );

    final tenders = _TenderMix.bucketsFor(_byTender);
    final tenderTotal = tenders.fold<num>(0, (sum, row) => sum + row.value);
    final tenderCountTotal = tenders.fold<int>(
      0,
      (sum, row) => sum + row.count,
    );

    final categories = [..._byCategory]
      ..sort(
        (a, b) => (pickAmount(b, ['totalRevenuePesewas']) ?? 0).compareTo(
          pickAmount(a, ['totalRevenuePesewas']) ?? 0,
        ),
      );
    final categoryTotal = categories.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['totalRevenuePesewas']) ?? 0),
    );
    final categoryQtyTotal = categories.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['totalQtySold']) ?? 0),
    );

    final heatmap = [..._heatmap]
      ..sort((a, b) {
        final dayA = (pickAmount(a, ['dayOfWeek']) ?? 0).toInt();
        final dayB = (pickAmount(b, ['dayOfWeek']) ?? 0).toInt();
        if (dayA != dayB) return dayA.compareTo(dayB);
        return (pickAmount(a, ['hour']) ?? 0).toInt().compareTo(
          (pickAmount(b, ['hour']) ?? 0).toInt(),
        );
      });
    final heatCountTotal = heatmap.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['count']) ?? 0),
    );
    final heatRevenueTotal = heatmap.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['revenue']) ?? 0),
    );

    final kpis = <ReportKpi>[
      ReportKpi(
        label: 'Period revenue',
        cell: ReportCell.money(revenue),
        caption: _period.label,
      ),
      ReportKpi(
        label: 'Receipts',
        cell: ReportCell.integer(salesCount),
        caption: 'sales & paid orders',
      ),
      ReportKpi(
        label: 'Average basket',
        cell: ReportCell.money(avgBasket.round()),
        caption: 'per receipt',
      ),
      ReportKpi(
        label: 'Discounts given',
        cell: ReportCell.money(discounts),
        caption: 'POS discounts',
      ),
      if (_topProducts.isNotEmpty)
        ReportKpi(
          label: 'Top product',
          cell: ReportCell.text(
            '${_topProducts.first['productName'] ?? 'Product'}',
          ),
          caption:
              '${pickAmount(_topProducts.first, ['totalQtySold'])?.toInt() ?? 0} '
              'units · ${money(pickAmount(_topProducts.first, ['totalRevenuePesewas']) ?? 0)}',
        ),
      if (bestDay != null)
        ReportKpi(
          label: 'Best trading day',
          cell: ReportCell.date(bestDay['date']),
          caption: money(pickAmount(bestDay, ['revenue']) ?? 0),
        ),
      if (peakRow != null)
        ReportKpi(
          label: 'Peak trading hour',
          cell: ReportCell.text(
            '${_weekdayName(peakRow['dayOfWeek'])} · ${_hourRange(peakRow['hour'])}',
          ),
          caption: money(pickAmount(peakRow, ['revenue']) ?? 0),
        ),
    ];

    final tables = <ReportTable>[
      if (dailyRows.isNotEmpty)
        ReportTable(
          title: 'Daily performance',
          description:
              'Revenue, receipts and average basket for every trading day.',
          headers: const [
            'Date',
            'Revenue (GH₵)',
            'Receipts',
            'Avg basket (GH₵)',
          ],
          rows: [
            for (final row in dailyRows)
              [
                ReportCell.date(row['date']),
                ReportCell.money(pickAmount(row, ['revenue']) ?? 0),
                ReportCell.integer(pickAmount(row, ['count']) ?? 0),
                ReportCell.money(pickAmount(row, ['avgOrder']) ?? 0),
              ],
          ],
          totals: [
            const ReportCell.text('Total'),
            ReportCell.money(dayRevenueTotal),
            ReportCell.integer(dayCountTotal),
            ReportCell.money(
              dayCountTotal > 0 ? (dayRevenueTotal / dayCountTotal).round() : 0,
            ),
          ],
        ),
      if (_topProducts.isNotEmpty)
        ReportTable(
          title: 'Top selling products',
          description:
              'Ranked by revenue. ABC class: A = first 80% of listed product '
              'revenue, B = next 15%, C = long tail.',
          headers: const [
            'Rank',
            'Product',
            'SKU',
            'Units sold',
            'Revenue (GH₵)',
            'Share',
            'ABC class',
          ],
          rows: [
            for (var i = 0; i < _topProducts.length; i++)
              _productReportRow(i, abc, productRevenueTotal),
          ],
          totals: [
            const ReportCell.text(''),
            ReportCell.text('${_topProducts.length} products'),
            const ReportCell.text(''),
            ReportCell.integer(productQtyTotal),
            ReportCell.money(productRevenueTotal),
            ReportCell.percent(productRevenueTotal > 0 ? 1 : 0),
            const ReportCell.text(''),
          ],
        ),
      if (_byCashier.isNotEmpty)
        ReportTable(
          title: 'Team leaderboard',
          description: 'Revenue and average ticket per cashier.',
          headers: const [
            'Rank',
            'Cashier',
            'Sales',
            'Revenue (GH₵)',
            'Avg basket (GH₵)',
            'Share',
          ],
          rows: [
            for (var i = 0; i < _byCashier.length; i++)
              _cashierReportRow(i + 1, _byCashier[i], cashierRevenueTotal),
          ],
          totals: [
            const ReportCell.text(''),
            const ReportCell.text('Team'),
            ReportCell.integer(cashierCountTotal),
            ReportCell.money(cashierRevenueTotal),
            ReportCell.money(
              cashierCountTotal > 0
                  ? (cashierRevenueTotal / cashierCountTotal).round()
                  : 0,
            ),
            ReportCell.percent(cashierRevenueTotal > 0 ? 1 : 0),
          ],
        ),
      if (tenders.isNotEmpty)
        ReportTable(
          title: 'Tender mix',
          description:
              'How customers paid across till sales and paid storefront '
              'orders. Split tenders are expanded into their components.',
          headers: const ['Tender', 'Payments', 'Revenue (GH₵)', 'Share'],
          rows: [
            for (final tender in tenders)
              [
                ReportCell.text(tender.label),
                ReportCell.integer(tender.count),
                ReportCell.money(tender.value),
                ReportCell.percent(
                  tenderTotal > 0 ? tender.value / tenderTotal : 0,
                ),
              ],
          ],
          totals: [
            const ReportCell.text('Total'),
            ReportCell.integer(tenderCountTotal),
            ReportCell.money(tenderTotal),
            ReportCell.percent(tenderTotal > 0 ? 1 : 0),
          ],
        ),
      if (categories.isNotEmpty)
        ReportTable(
          title: 'Category mix',
          description: 'Share of POS revenue by product category.',
          headers: const ['Category', 'Units sold', 'Revenue (GH₵)', 'Share'],
          rows: [
            for (final row in categories)
              [
                ReportCell.text('${row['categoryName'] ?? 'Uncategorised'}'),
                ReportCell.integer(pickAmount(row, ['totalQtySold']) ?? 0),
                ReportCell.money(pickAmount(row, ['totalRevenuePesewas']) ?? 0),
                ReportCell.percent(
                  categoryTotal > 0
                      ? (pickAmount(row, ['totalRevenuePesewas']) ?? 0) /
                            categoryTotal
                      : 0,
                ),
              ],
          ],
          totals: [
            const ReportCell.text('Total'),
            ReportCell.integer(categoryQtyTotal),
            ReportCell.money(categoryTotal),
            ReportCell.percent(categoryTotal > 0 ? 1 : 0),
          ],
        ),
      if (heatmap.isNotEmpty)
        ReportTable(
          title: 'Trading hours',
          description:
              'Receipts and revenue grouped by weekday and hour of sale.',
          headers: const ['Day', 'Hour', 'Receipts', 'Revenue (GH₵)'],
          rows: [
            for (final row in heatmap)
              [
                ReportCell.text(_weekdayName(row['dayOfWeek'])),
                ReportCell.text(_hourRange(row['hour'])),
                ReportCell.integer(pickAmount(row, ['count']) ?? 0),
                ReportCell.money(pickAmount(row, ['revenue']) ?? 0),
              ],
          ],
          totals: [
            const ReportCell.text('Total'),
            const ReportCell.text(''),
            ReportCell.integer(heatCountTotal),
            ReportCell.money(heatRevenueTotal),
          ],
        ),
    ];

    return ReportDocument(
      title: 'Sales & performance report',
      subtitle: 'Revenue, products, team and tender performance',
      periodLabel: _period.label,
      scopeLabel: _scopeTitle,
      generatedAt: DateTime.now(),
      kpis: kpis,
      tables: tables,
      notes: const [
        'Revenue combines completed and partially refunded POS sales with paid storefront orders.',
        'Receipts count completed sales and paid storefront orders. Discounts are recorded on POS sales.',
        'ABC class: A = first 80% of listed product revenue, B = next up to 95%, C = long tail.',
        'Trading hours group receipts by weekday and hour of sale.',
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final revenue = pickAmount(_summary, ['totalRevenuePesewas']) ?? 0;
    final salesCount = pickAmount(_summary, ['totalSales'])?.toInt() ?? 0;
    final avgBasket = pickAmount(_summary, ['avgOrderValuePesewas']) ?? 0;
    final discounts = pickAmount(_summary, ['totalDiscountsPesewas']) ?? 0;
    final exportEnabled = !_loading && _error == null;
    final abc = _abcClasses(_topProducts);
    final displayProducts = _topProducts.take(8).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.embedded ? 'Sales & performance' : 'Executive analytics',
        ),
        actions: [
          IconButton(
            tooltip: 'Export & share report',
            onPressed: exportEnabled ? _openExport : null,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: 'Refresh analytics',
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
              eyebrow: 'LEADERSHIP INSIGHT',
              title: 'Performance at a glance.',
              subtitle: '$_scopeTitle · ${_period.label}',
            ),
            OfflineBanner(
              api: widget.session.api,
              margin: const EdgeInsets.only(top: 12),
            ),
            const SizedBox(height: 16),
            JadePeriodBar(
              value: _period,
              presets: _reportPresets,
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
                amountPesewas: revenue,
                stats: [
                  ReportHeroStat(label: 'Receipts', value: '$salesCount'),
                  ReportHeroStat(
                    label: 'Avg basket',
                    amountPesewas: avgBasket.round(),
                  ),
                  ReportHeroStat(label: 'Discounts', amountPesewas: discounts),
                ],
                onExport: exportEnabled ? _openExport : null,
                exportLabel: 'Export & share report',
              ),
              const SizedBox(height: 22),
              const SectionHeader(
                'Sales history',
                subtitle: 'Drag across the line to inspect any day',
              ),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SegmentedButton<_TrendMetric>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: const [
                          ButtonSegment(
                            value: _TrendMetric.revenue,
                            label: Text('Revenue'),
                          ),
                          ButtonSegment(
                            value: _TrendMetric.receipts,
                            label: Text('Receipts'),
                          ),
                          ButtonSegment(
                            value: _TrendMetric.basket,
                            label: Text('Basket'),
                          ),
                        ],
                        selected: {_metric},
                        onSelectionChanged: (v) {
                          HapticFeedback.selectionClick();
                          setState(() => _metric = v.first);
                        },
                      ),
                      const SizedBox(height: 14),
                      _salesHistoryChart(colors),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Team sales leaderboard',
                subtitle: 'Revenue and average ticket per cashier',
              ),
              const SizedBox(height: 10),
              if (_byCashier.isEmpty)
                _EmptySection(text: 'No cashier sales recorded in this period.')
              else
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < _byCashier.length; i++) ...[
                        if (i > 0) const Divider(height: 1, indent: 68),
                        _CashierTile(row: _byCashier[i], rank: i + 1),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Top selling products',
                subtitle: 'Ranked by revenue · ABC stock class',
              ),
              const SizedBox(height: 10),
              if (_topProducts.isEmpty)
                _EmptySection(text: 'No product movement recorded yet.')
              else ...[
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < displayProducts.length; i++) ...[
                        if (i > 0) const Divider(height: 1, indent: 62),
                        _TopProductTile(
                          row: displayProducts[i],
                          rank: i + 1,
                          abcClass: i < abc.length ? abc[i] : null,
                        ),
                      ],
                    ],
                  ),
                ),
                if (_topProducts.length > displayProducts.length) ...[
                  const SizedBox(height: 8),
                  ReportNoteCard(
                    text:
                        'Showing the top ${displayProducts.length} of '
                        '${_topProducts.length} products — export for the full '
                        'ranked list with ABC classes.',
                  ),
                ],
              ],
              const SizedBox(height: 24),
              const SectionHeader(
                'Tender mix',
                subtitle: 'How customers paid — till and online orders',
              ),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: _TenderMix(rows: _byTender, colors: colors),
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Trading hours',
                subtitle: 'When receipts are rung up, hour by hour',
              ),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: JadeHeatmap(rows: _heatmap),
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Category mix',
                subtitle: 'Share of revenue by product category',
              ),
              const SizedBox(height: 10),
              if (_byCategory.isEmpty)
                _EmptySection(text: 'No category breakdown available.')
              else
                _CategoryCard(rows: _byCategory, colors: colors),
            ],
          ],
        ),
      ),
    );
  }
}

class _TopProductTile extends StatelessWidget {
  const _TopProductTile({required this.row, required this.rank, this.abcClass});
  final Map<String, dynamic> row;
  final int rank;
  final String? abcClass;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final name = '${row['productName'] ?? 'Product'}';
    final sku = '${row['productSku'] ?? ''}';
    final qty = pickAmount(row, ['totalQtySold'])?.toInt() ?? 0;
    final rev = pickAmount(row, ['totalRevenuePesewas']) ?? 0;
    final abcLabel = abcClass == null ? '' : ' · Class $abcClass';
    final abcColor = switch (abcClass) {
      'A' => JadeTheme.gold,
      'B' => colors.primaryStrong,
      _ => colors.muted,
    };
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: rank <= 3 ? JadeTheme.goldSoft : colors.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Text(
          '$rank',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 14,
            color: rank <= 3 ? JadeTheme.jadeDeep : colors.muted,
            fontFeatures: JadeTheme.tabularFigures,
          ),
        ),
      ),
      title: Text(
        name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
      ),
      subtitle: Text.rich(
        TextSpan(
          text:
              '${sku.isEmpty ? 'SKU' : sku} · $qty unit${qty == 1 ? '' : 's'} sold',
          style: TextStyle(fontSize: 12.5, color: colors.muted),
          children: [
            if (abcLabel.isNotEmpty)
              TextSpan(
                text: abcLabel,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: abcColor,
                ),
              ),
          ],
        ),
      ),
      trailing: Text(
        money(rev),
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 14.5,
          fontFeatures: JadeTheme.tabularFigures,
        ),
      ),
    );
  }
}

class _CashierTile extends StatelessWidget {
  const _CashierTile({required this.row, required this.rank});
  final Map<String, dynamic> row;
  final int rank;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final first = '${row['firstName'] ?? ''}';
    final last = '${row['lastName'] ?? ''}';
    final name = '$first $last'.trim();
    final count = pickAmount(row, ['saleCount'])?.toInt() ?? 0;
    final avg = pickAmount(row, ['avgOrderValuePesewas']) ?? 0;
    final rev = pickAmount(row, ['totalRevenuePesewas']) ?? 0;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: InitialsAvatar(firstName: first, lastName: last, radius: 20),
      title: Text(
        name.isEmpty ? 'Staff #$rank' : name,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
      ),
      subtitle: Text(
        '$count sale${count == 1 ? '' : 's'} · avg ${money(avg.round())}',
        style: TextStyle(fontSize: 13, color: colors.muted),
      ),
      trailing: Text(
        money(rev),
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 15,
          color: colors.primaryStrong,
          fontFeatures: JadeTheme.tabularFigures,
        ),
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.rows, required this.colors});
  final List<Map<String, dynamic>> rows;
  final JadeColors colors;

  @override
  Widget build(BuildContext context) {
    final total = rows.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['totalRevenuePesewas']) ?? 0),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const SizedBox(height: 14),
              Builder(
                builder: (context) {
                  final row = rows[i];
                  final name =
                      pickString(row, ['categoryName']) ?? 'Uncategorised';
                  final rev = pickAmount(row, ['totalRevenuePesewas']) ?? 0;
                  final qty = pickAmount(row, ['totalQtySold'])?.toInt() ?? 0;
                  final share = total > 0
                      ? (rev / total).clamp(0.02, 1.0)
                      : 0.0;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
                              ),
                            ),
                          ),
                          Text(
                            '${money(rev)} · $qty u',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.muted,
                              fontFeatures: JadeTheme.tabularFigures,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      HorizontalBar(
                        fraction: share.toDouble(),
                        color: i == 0 ? JadeTheme.gold : colors.primary,
                        height: 7,
                        backgroundColor: colors.surfaceAlt,
                      ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptySection extends StatelessWidget {
  const _EmptySection({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(text, style: TextStyle(color: context.jadeColors.muted)),
      ),
    );
  }
}

enum _TrendMetric { revenue, receipts, basket }

// ─── Tender mix donut ────────────────────────────────────────────────────────

class _TenderMix extends StatelessWidget {
  const _TenderMix({required this.rows, required this.colors});

  final List<Map<String, dynamic>> rows;
  final JadeColors colors;

  static const _palette = {
    'cash': JadeTheme.jade,
    'momo': JadeTheme.gold,
    'visa': Color(0xFF1A56DB),
    'mastercard': Color(0xFFE1523D),
    'card': Color(0xFF7C6AF4),
    'store_credit': Color(0xFF2DBCBF),
    'split': Color(0xFF2DBCBF),
    'other': JadeTheme.muted,
  };

  static const _labels = {
    'cash': 'Cash',
    'momo': 'MoMo',
    'visa': 'Visa',
    'mastercard': 'Mastercard',
    'card': 'Card',
    'store_credit': 'Store credit',
    'split': 'Split',
    'other': 'Other',
  };

  /// The API already expands split tenders into their real components and
  /// classifies gateway cards by network (Visa / Mastercard). Merge by label
  /// again so a display kind can never appear twice, ordered by value.
  static List<({String label, Color color, num value, int count})> bucketsFor(
    List<Map<String, dynamic>> rows,
  ) {
    final buckets =
        <String, ({String label, Color color, num value, int count})>{};
    for (final row in rows) {
      final rawType = '${row['type'] ?? 'other'}'.trim().toLowerCase();
      final type = _labels.containsKey(rawType) ? rawType : 'other';
      final label = _labels[type]!;
      final color = _palette[type] ?? _palette['other']!;
      final rev = pickAmount(row, ['revenue']) ?? 0;
      final count = pickAmount(row, ['count'])?.toInt() ?? 0;
      final prev = buckets[label];
      buckets[label] = (
        label: label,
        color: color,
        value: (prev?.value ?? 0) + rev,
        count: (prev?.count ?? 0) + count,
      );
    }
    return buckets.values.toList()..sort((a, b) => b.value.compareTo(a.value));
  }

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return Text(
        'Tender breakdown will appear here after sales are recorded.',
        style: TextStyle(color: colors.muted, fontSize: 13),
      );
    }

    final ordered = bucketsFor(rows);
    final total = ordered.fold<num>(0, (sum, bucket) => sum + bucket.value);

    final slices = <DonutSlice>[
      for (final bucket in ordered)
        DonutSlice(
          label: bucket.label,
          value: bucket.value,
          color: bucket.color,
          valueLabel: compactMoney(bucket.value),
          detail:
              '${money(bucket.value)} · '
              '${bucket.count} payment${bucket.count == 1 ? '' : 's'} · '
              '${total > 0 ? (bucket.value / total * 100).round() : 0}%',
        ),
    ];

    return DonutChart(
      slices: slices,
      centreValue: compactMoney(total),
      centreLabel: 'TOTAL',
      size: 148,
    );
  }
}
