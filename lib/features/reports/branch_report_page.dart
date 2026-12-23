import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/visuals.dart';
import 'report_data.dart';
import 'report_export.dart';
import 'report_widgets.dart';

/// Network-wide branch snapshot (`GET /branches`): live stock valuation,
/// staffing and today's trading pulse per branch. Read-only and exportable.
class BranchReportPage extends StatefulWidget {
  const BranchReportPage({super.key, required this.session});

  final SessionController session;

  @override
  State<BranchReportPage> createState() => _BranchReportPageState();
}

class _BranchReportPageState extends State<BranchReportPage> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _branches = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.session.api.get('branches');
      if (!mounted) return;
      setState(() {
        _branches = reportRows(raw);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
          _branches = const [];
        });
      }
    }
  }

  num _sum(String key) =>
      _branches.fold<num>(0, (sum, row) => sum + (pickAmount(row, [key]) ?? 0));

  bool _isActiveStatus(Map<String, dynamic> row) =>
      '${row['status'] ?? 'active'}'.toLowerCase() == 'active';

  List<Map<String, dynamic>> get _activeBranches =>
      _branches.where(_isActiveStatus).toList();

  Future<void> _openExport() =>
      showReportExportSheet(context, buildDocument: _buildDocument);

  ReportDocument _buildDocument() {
    final todayRevenue = _sum('todaySalesRevenuePesewas');
    final todaySales = _sum('todaySalesCount');
    final activeCount = _activeBranches.length;
    final costValue = _sum('totalStockValuePesewas');
    final retailValue = _sum('totalRetailValuePesewas');
    final margin = retailValue - costValue;
    final units = _sum('totalStockUnits');
    final staff = _sum('staffCount');
    final skus = _sum('totalProducts');

    final rows = [..._branches]
      ..sort(
        (a, b) => (pickAmount(b, ['todaySalesRevenuePesewas']) ?? 0).compareTo(
          pickAmount(a, ['todaySalesRevenuePesewas']) ?? 0,
        ),
      );

    final totals = <ReportCell>[
      const ReportCell.text('Network'),
      const ReportCell.text(''),
      const ReportCell.text(''),
      const ReportCell.text(''),
      ReportCell.money(todayRevenue),
      ReportCell.integer(todaySales),
      ReportCell.integer(skus),
      ReportCell.integer(units),
      ReportCell.money(costValue),
      ReportCell.money(retailValue),
      ReportCell.money(margin),
      ReportCell.integer(staff),
      ReportCell.integer(_sum('activeInboundTransfers')),
      ReportCell.integer(_sum('activeOutboundTransfers')),
    ];

    return ReportDocument(
      title: 'Branch network report',
      subtitle: "Live stock valuation, staffing and today's trading pulse",
      periodLabel:
          'Live snapshot · ${dayLabel(DateTime.now().toIso8601String())}',
      scopeLabel: '${_branches.length} branches',
      generatedAt: DateTime.now(),
      kpis: [
        ReportKpi(
          label: "Today's network sales",
          cell: ReportCell.money(todayRevenue),
          caption: '$todaySales completed POS sales',
        ),
        ReportKpi(
          label: 'Active branches',
          cell: ReportCell.integer(activeCount),
          caption: '${_branches.length} on the register',
        ),
        ReportKpi(
          label: 'Stock at cost',
          cell: ReportCell.money(costValue),
          caption: '$units units on hand',
        ),
        ReportKpi(
          label: 'Retail stock value',
          cell: ReportCell.money(retailValue),
          caption: 'Potential margin ${money(margin)}',
        ),
        ReportKpi(
          label: 'Active SKUs',
          cell: ReportCell.integer(skus),
          caption: 'stocked listings across branches',
        ),
        ReportKpi(
          label: 'Active staff',
          cell: ReportCell.integer(staff),
          caption: 'assigned to branches',
        ),
      ],
      tables: [
        ReportTable(
          title: 'Branch performance',
          description:
              'Live snapshot per branch: completed POS sales since midnight, '
              'stock on hand and transfer activity.',
          headers: const [
            'Branch',
            'Code',
            'City',
            'Status',
            'Today revenue (GH₵)',
            'Today sales',
            'Active SKUs',
            'Stock units',
            'Stock cost (GH₵)',
            'Retail value (GH₵)',
            'Potential margin (GH₵)',
            'Staff',
            'Transfers in',
            'Transfers out',
          ],
          rows: [
            for (final row in rows)
              [
                ReportCell.text('${row['name'] ?? 'Branch'}'),
                ReportCell.text('${row['code'] ?? '—'}'),
                ReportCell.text('${row['city'] ?? '—'}'),
                ReportCell.text('${row['status'] ?? 'active'}'),
                ReportCell.money(
                  pickAmount(row, ['todaySalesRevenuePesewas']) ?? 0,
                ),
                ReportCell.integer(pickAmount(row, ['todaySalesCount']) ?? 0),
                ReportCell.integer(pickAmount(row, ['totalProducts']) ?? 0),
                ReportCell.integer(pickAmount(row, ['totalStockUnits']) ?? 0),
                ReportCell.money(
                  pickAmount(row, ['totalStockValuePesewas']) ?? 0,
                ),
                ReportCell.money(
                  pickAmount(row, ['totalRetailValuePesewas']) ?? 0,
                ),
                ReportCell.money(
                  (pickAmount(row, ['totalRetailValuePesewas']) ?? 0) -
                      (pickAmount(row, ['totalStockValuePesewas']) ?? 0),
                ),
                ReportCell.integer(pickAmount(row, ['staffCount']) ?? 0),
                ReportCell.integer(
                  pickAmount(row, ['activeInboundTransfers']) ?? 0,
                ),
                ReportCell.integer(
                  pickAmount(row, ['activeOutboundTransfers']) ?? 0,
                ),
              ],
          ],
          totals: totals,
        ),
      ],
      notes: const [
        "Today's sales count completed POS sales since midnight in local time; storefront orders are reported in the sales reports.",
        'Stock valuation = quantity on hand × product cost or selling price for active products only.',
        'Active SKUs count products with stock above zero in that branch; the same product can count in several branches.',
        'Transfers in/out count stock transfers currently pending approval or in transit.',
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final todayRevenue = _sum('todaySalesRevenuePesewas');
    final todaySales = _sum('todaySalesCount');
    final activeCount = _activeBranches.length;
    final costValue = _sum('totalStockValuePesewas');
    final retailValue = _sum('totalRetailValuePesewas');
    final margin = retailValue - costValue;
    final units = _sum('totalStockUnits');
    final staff = _sum('staffCount');
    final skus = _sum('totalProducts');
    final exportEnabled = !_loading && _error == null;

    final sorted = [..._branches]
      ..sort(
        (a, b) => (pickAmount(b, ['todaySalesRevenuePesewas']) ?? 0).compareTo(
          pickAmount(a, ['todaySalesRevenuePesewas']) ?? 0,
        ),
      );
    final maxToday = sorted.fold<num>(
      1,
      (m, row) => (pickAmount(row, ['todaySalesRevenuePesewas']) ?? 0) > m
          ? (pickAmount(row, ['todaySalesRevenuePesewas']) ?? 0)
          : m,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Branch network'),
        actions: [
          IconButton(
            tooltip: 'Export & share report',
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
            const PageIntro(
              eyebrow: 'NETWORK REPORT',
              title: 'Every branch, on one page.',
              subtitle: "Live stock valuation, staffing and today's trading pulse across the network.",
            ),
            OfflineBanner(
              api: widget.session.api,
              margin: const EdgeInsets.only(top: 12),
            ),
            if (_loading) ...[
              const SizedBox(height: 14),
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
                eyebrow: "TODAY'S NETWORK SALES",
                amountPesewas: todayRevenue,
                caption:
                    '$todaySales completed sale${todaySales == 1 ? '' : 's'} since midnight',
                stats: [
                  ReportHeroStat(
                    label: 'Active branches',
                    value: '$activeCount',
                  ),
                  ReportHeroStat(
                    label: 'Retail stock',
                    amountPesewas: retailValue,
                  ),
                  ReportHeroStat(
                    label: 'Stock units',
                    value: '${units.round()}',
                  ),
                ],
                onExport: exportEnabled ? _openExport : null,
                exportLabel: 'Export & share report',
              ),
              const SizedBox(height: 14),
              ReportExportHint(),
              const SizedBox(height: 16),
              JadeMetricRow(
                children: [
                  ReportMetric(
                    label: 'Stock at cost',
                    amountPesewas: costValue,
                    caption: '${skus.round()} active SKUs',
                  ),
                  ReportMetric(
                    label: 'Potential margin',
                    amountPesewas: margin,
                    tone: ReportTone.positive,
                    caption: retailValue > 0
                        ? '${(margin / retailValue * 100).toStringAsFixed(1)}% of retail'
                        : 'retail − cost',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              JadeMetricRow(
                children: [
                  ReportMetric(
                    label: 'Staff on register',
                    value: '${staff.round()}',
                    caption: 'active across branches',
                  ),
                  ReportMetric(
                    label: 'Transfers in flight',
                    value:
                        '${(_sum('activeInboundTransfers') + _sum('activeOutboundTransfers')).round()}',
                    tone: ReportTone.warning,
                    caption: 'pending approval or in transit',
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Branch performance',
                subtitle:
                    "Ranked by today's revenue · tap refresh for live figures",
              ),
              const SizedBox(height: 10),
              if (sorted.isEmpty)
                const ReportEmptyCard(
                  text: 'No branches are on the register yet.',
                  icon: Icons.storefront_outlined,
                )
              else
                for (final row in sorted) ...[
                  _BranchCard(
                    row: row,
                    isCurrent:
                        '${row['id'] ?? ''}' == widget.session.activeStoreId,
                    maxTodayRevenue: maxToday,
                    colors: colors,
                  ),
                  const SizedBox(height: 10),
                ],
              const SizedBox(height: 8),
              const ReportNoteCard(
                text:
                    "Today's figures only count completed POS sales since "
                    'midnight. Stock value uses active products and updates '
                    'live — export for the full reconciliation table.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BranchCard extends StatelessWidget {
  const _BranchCard({
    required this.row,
    required this.isCurrent,
    required this.maxTodayRevenue,
    required this.colors,
  });

  final Map<String, dynamic> row;
  final bool isCurrent;
  final num maxTodayRevenue;
  final JadeColors colors;

  @override
  Widget build(BuildContext context) {
    final name = '${row['name'] ?? 'Branch'}';
    final code = '${row['code'] ?? '—'}';
    final city = '${row['city'] ?? ''}'.trim();
    final status = '${row['status'] ?? 'active'}';
    final todayRevenue = pickAmount(row, ['todaySalesRevenuePesewas']) ?? 0;
    final todaySales = pickAmount(row, ['todaySalesCount'])?.toInt() ?? 0;
    final units = pickAmount(row, ['totalStockUnits'])?.toInt() ?? 0;
    final skus = pickAmount(row, ['totalProducts'])?.toInt() ?? 0;
    final retail = pickAmount(row, ['totalRetailValuePesewas']) ?? 0;
    final cost = pickAmount(row, ['totalStockValuePesewas']) ?? 0;
    final staff = pickAmount(row, ['staffCount'])?.toInt() ?? 0;
    final transfersIn =
        pickAmount(row, ['activeInboundTransfers'])?.toInt() ?? 0;
    final transfersOut =
        pickAmount(row, ['activeOutboundTransfers'])?.toInt() ?? 0;
    final fraction = maxTodayRevenue > 0
        ? (todayRevenue / maxTodayRevenue).toDouble().clamp(0.0, 1.0)
        : 0.0;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: JadeTheme.goldSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    code,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 11.5,
                      color: JadeTheme.jadeDeep,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                        ),
                      ),
                      if (city.isNotEmpty)
                        Text(
                          city,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: colors.muted),
                        ),
                    ],
                  ),
                ),
                if (isCurrent) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      'CURRENT',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                StatusChip(status: status, compact: true),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _BranchStat(
                    label: 'Today',
                    amountPesewas: todayRevenue,
                    color: colors.primaryStrong,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _BranchStat(label: 'Receipts', value: '$todaySales'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _BranchStat(label: 'Staff', value: '$staff'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            HorizontalBar(
              fraction: fraction,
              color: todayRevenue > 0 ? colors.primary : colors.line,
              height: 6,
              backgroundColor: colors.surfaceAlt,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _InfoPill(label: '$skus SKUs'),
                _InfoPill(label: '$units units'),
                _InfoPill(label: 'Retail ${compactMoney(retail)}'),
                _InfoPill(label: 'Cost ${compactMoney(cost)}'),
                if (transfersIn + transfersOut > 0)
                  _InfoPill(
                    label: '↔ $transfersIn in · $transfersOut out',
                    highlight: true,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BranchStat extends StatelessWidget {
  const _BranchStat({
    required this.label,
    this.value,
    this.amountPesewas,
    this.color,
  });

  final String label;
  final String? value;
  final num? amountPesewas;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final style = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w800,
      color: color ?? colors.text,
      fontFeatures: JadeTheme.tabularFigures,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
            color: colors.muted,
          ),
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: amountPesewas != null
              ? Text(money(amountPesewas), style: style)
              : Text(value ?? '—', style: style),
        ),
      ],
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.label, this.highlight = false});

  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: highlight ? colors.attentionSurface : colors.surfaceAlt,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: highlight ? colors.attentionBorder : colors.line,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: highlight ? colors.warning : colors.muted,
        ),
      ),
    );
  }
}
