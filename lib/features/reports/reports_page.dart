import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';

import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/line_chart.dart';
import '../../core/money_text.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/visuals.dart';

/// Executive sales & performance analytics for Owners, Managers, and
/// Supervisors (`GET /reporting/*`). Owners can toggle between the active
/// branch and all branches (`storeId=all`).
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.session});

  final SessionController session;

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

  JadeDateRange _period = JadeDateRange.forPreset(JadePeriodPreset.last7);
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
    _load();
  }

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
          query: {...query, 'limit': 8},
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

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final staff = widget.session.staff;
    final canMultiBranch =
        (staff?.canSwitchBranches ?? false) &&
        widget.session.branches.length > 1;
    final scopeTitle = _allBranches
        ? 'All branches combined'
        : (widget.session.activeStoreName ?? 'Active branch');

    final revenue = pickAmount(_summary, ['totalRevenuePesewas']) ?? 0;
    final salesCount = pickAmount(_summary, ['totalSales'])?.toInt() ?? 0;
    final avgBasket = pickAmount(_summary, ['avgOrderValuePesewas']) ?? 0;
    final discounts = pickAmount(_summary, ['totalDiscountsPesewas']) ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Executive analytics'),
        actions: [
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
              subtitle: '$scopeTitle · ${_period.label}',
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
            if (canMultiBranch) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: false,
                      icon: const Icon(Icons.storefront_outlined, size: 17),
                      label: Text(widget.session.activeStoreName ?? 'Branch'),
                    ),
                    const ButtonSegment(
                      value: true,
                      icon: Icon(Icons.hub_outlined, size: 17),
                      label: Text('All branches'),
                    ),
                  ],
                  selected: {_allBranches},
                  onSelectionChanged: (value) {
                    setState(() => _allBranches = value.first);
                    _load();
                  },
                ),
              ),
            ],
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
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: JadeTheme.executiveGradient,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PERIOD REVENUE · ${_period.label.toUpperCase()}',
                      style: const TextStyle(
                        color: JadeTheme.goldSoft,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 6),
                    MoneyText(
                      revenue,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        fontFeatures: JadeTheme.tabularFigures,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        _HeroStat(label: 'Receipts', value: '$salesCount'),
                        _HeroStat(
                          label: 'Avg basket',
                          amountPesewas: avgBasket.round(),
                        ),
                        _HeroStat(label: 'Discounts', amountPesewas: discounts),
                      ],
                    ),
                  ],
                ),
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
                subtitle: 'Ranked by revenue generated',
              ),
              const SizedBox(height: 10),
              if (_topProducts.isEmpty)
                _EmptySection(text: 'No product movement recorded yet.')
              else
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < _topProducts.length; i++) ...[
                        if (i > 0) const Divider(height: 1, indent: 62),
                        _TopProductTile(row: _topProducts[i], rank: i + 1),
                      ],
                    ],
                  ),
                ),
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

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, this.value = '', this.amountPesewas});
  final String label;
  final String value;
  final num? amountPesewas;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      color: Colors.white,
      fontSize: 16,
      fontWeight: FontWeight.w800,
      fontFeatures: JadeTheme.tabularFigures,
    );
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.65),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          if (amountPesewas != null)
            MoneyText(amountPesewas, style: style)
          else
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: style),
            ),
        ],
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

class _TopProductTile extends StatelessWidget {
  const _TopProductTile({required this.row, required this.rank});
  final Map<String, dynamic> row;
  final int rank;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final name = '${row['productName'] ?? 'Product'}';
    final sku = '${row['productSku'] ?? ''}';
    final qty = pickAmount(row, ['totalQtySold'])?.toInt() ?? 0;
    final rev = pickAmount(row, ['totalRevenuePesewas']) ?? 0;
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
      subtitle: Text(
        '${sku.isEmpty ? 'SKU' : sku} · $qty unit${qty == 1 ? '' : 's'} sold',
        style: TextStyle(fontSize: 12.5, color: colors.muted),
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

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return Text(
        'Tender breakdown will appear here after sales are recorded.',
        style: TextStyle(color: colors.muted, fontSize: 13),
      );
    }

    // The API already expands split tenders into their real components and
    // classifies gateway cards by network (Visa / Mastercard). Merge by label
    // again so a display kind can never appear twice.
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

    final ordered = buckets.values.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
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
