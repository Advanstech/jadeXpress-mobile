import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/line_chart.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/visuals.dart';
import '../management/detail_sheets.dart';
import 'report_data.dart';
import 'report_export.dart';
import 'report_widgets.dart';

/// Inventory report: live stock valuation per branch, daily product movement
/// and opening/closing stock (`GET /inventory/reports/daily`) and expiry risk
/// within 90 days (`GET /stock-intelligence/expiry-risk`).
///
/// Daily movement is recorded per branch, so it is only read for the active
/// branch; valuation and expiry risk can widen to all branches.
class InventoryReportPage extends StatefulWidget {
  const InventoryReportPage({
    super.key,
    required this.session,
    this.initialRange,
    this.initialAllBranches = false,
  });

  final SessionController session;
  final JadeDateRange? initialRange;
  final bool initialAllBranches;

  @override
  State<InventoryReportPage> createState() => _InventoryReportPageState();
}

class _DayMove {
  const _DayMove({
    required this.date,
    required this.opening,
    required this.qtyIn,
    required this.qtyOut,
    required this.unitsSold,
    required this.net,
    required this.closing,
    required this.products,
  });

  final String date;
  final num opening;
  final num qtyIn;
  final num qtyOut;
  final num unitsSold;
  final num net;
  final num closing;
  final int products;
}

class _ProductMove {
  const _ProductMove({
    required this.name,
    required this.sku,
    required this.opening,
    required this.qtyIn,
    required this.qtyOut,
    required this.unitsSold,
    required this.net,
    required this.closing,
  });

  final String name;
  final String sku;
  final num opening;
  final num qtyIn;
  final num qtyOut;
  final num unitsSold;
  final num net;
  final num closing;
}

class _InventoryReportPageState extends State<InventoryReportPage> {
  static const _actionLabels = {
    'apply_discount_20pct': 'Apply 20% discount',
    'bundle_deal': 'Bundle deal',
    'return_to_supplier': 'Return to supplier',
    'apply_discount_10pct': 'Apply 10% discount',
    'feature_in_promotions': 'Feature in promotions',
  };

  late JadeDateRange _period;
  bool _allBranches = false;
  bool _loading = true;
  String? _error;

  List<Map<String, dynamic>> _movementRows = const [];
  List<Map<String, dynamic>> _expiryRows = const [];
  List<Map<String, dynamic>> _branchRows = const [];
  bool _showAllExpiry = false;
  bool _showAllDays = false;
  bool _showAllProducts = false;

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
    final scopeQuery = <String, dynamic>{if (_allBranches) 'storeId': 'all'};
    try {
      final results = await Future.wait<dynamic>([
        if (!_allBranches)
          widget.session.api.get(
            'inventory/reports/daily',
            query: {'from': dayStamp(range.from!), 'to': dayStamp(range.to!)},
          )
        else
          Future<dynamic>.value(const <dynamic>[]),
        widget.session.api.get(
          'stock-intelligence/expiry-risk',
          query: scopeQuery,
        ),
        widget.session.api.get('branches').catchError((_) => const <dynamic>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _movementRows = reportRows(results[0]);
        _expiryRows = reportRows(results[1]);
        _branchRows = reportRows(results[2]);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
          _movementRows = const [];
          _expiryRows = const [];
          _branchRows = const [];
        });
      }
    }
  }

  // ── Valuation ──────────────────────────────────────────────────────────────

  List<Map<String, dynamic>> get _valuationBranches {
    if (_allBranches) return _branchRows;
    final active = widget.session.activeStoreId;
    if (active == null) return _branchRows;
    return _branchRows.where((row) => '${row['id'] ?? ''}' == active).toList();
  }

  static num _branchSum(List<Map<String, dynamic>> rows, String key) =>
      rows.fold<num>(0, (sum, row) => sum + (pickAmount(row, [key]) ?? 0));

  // ── Movement ───────────────────────────────────────────────────────────────

  /// Chronological daily movements, oldest first (used by the chart and
  /// export); the on-screen list reverses it.
  List<_DayMove> get _dailyMoves {
    final byDate =
        <
          String,
          ({
            num opening,
            num qtyIn,
            num qtyOut,
            num unitsSold,
            num net,
            num closing,
            int products,
          })
        >{};
    for (final row in _movementRows) {
      final date = '${row['date'] ?? ''}'.split('T').first;
      if (date.isEmpty) continue;
      final prev = byDate[date];
      byDate[date] = (
        opening: (prev?.opening ?? 0) + (pickAmount(row, ['opening']) ?? 0),
        qtyIn: (prev?.qtyIn ?? 0) + (pickAmount(row, ['qty_in']) ?? 0),
        qtyOut: (prev?.qtyOut ?? 0) + (pickAmount(row, ['qty_out']) ?? 0),
        unitsSold:
            (prev?.unitsSold ?? 0) + (pickAmount(row, ['units_sold']) ?? 0),
        net: (prev?.net ?? 0) + (pickAmount(row, ['net']) ?? 0),
        closing: (prev?.closing ?? 0) + (pickAmount(row, ['closing']) ?? 0),
        products: (prev?.products ?? 0) + 1,
      );
    }
    final dates = byDate.keys.toList()..sort();
    return [
      for (final date in dates)
        _DayMove(
          date: date,
          opening: byDate[date]!.opening,
          qtyIn: byDate[date]!.qtyIn,
          qtyOut: byDate[date]!.qtyOut,
          unitsSold: byDate[date]!.unitsSold,
          net: byDate[date]!.net,
          closing: byDate[date]!.closing,
          products: byDate[date]!.products,
        ),
    ];
  }

  List<_ProductMove> get _productMoves {
    final rows = [..._movementRows]
      ..sort((a, b) => '${a['date'] ?? ''}'.compareTo('${b['date'] ?? ''}'));
    final byProduct =
        <
          String,
          ({
            String name,
            String sku,
            num opening,
            num qtyIn,
            num qtyOut,
            num unitsSold,
            num net,
            num closing,
          })
        >{};
    for (final row in rows) {
      final id = '${row['product_id'] ?? row['sku'] ?? row['name'] ?? ''}';
      if (id.isEmpty) continue;
      final prev = byProduct[id];
      byProduct[id] = (
        name: '${row['name'] ?? 'Product'}',
        sku: '${row['sku'] ?? '—'}',
        opening: prev?.opening ?? (pickAmount(row, ['opening']) ?? 0),
        qtyIn: (prev?.qtyIn ?? 0) + (pickAmount(row, ['qty_in']) ?? 0),
        qtyOut: (prev?.qtyOut ?? 0) + (pickAmount(row, ['qty_out']) ?? 0),
        unitsSold:
            (prev?.unitsSold ?? 0) + (pickAmount(row, ['units_sold']) ?? 0),
        net: (prev?.net ?? 0) + (pickAmount(row, ['net']) ?? 0),
        // Rows are chronological, so the last closing seen is period-end stock.
        closing: pickAmount(row, ['closing']) ?? (prev?.closing ?? 0),
      );
    }
    final list = byProduct.values.toList()
      ..sort((a, b) {
        final bySold = b.unitsSold.compareTo(a.unitsSold);
        if (bySold != 0) return bySold;
        return b.net.abs().compareTo(a.net.abs());
      });
    return [
      for (final row in list)
        _ProductMove(
          name: row.name,
          sku: row.sku,
          opening: row.opening,
          qtyIn: row.qtyIn,
          qtyOut: row.qtyOut,
          unitsSold: row.unitsSold,
          net: row.net,
          closing: row.closing,
        ),
    ];
  }

  // ── Expiry ─────────────────────────────────────────────────────────────────

  List<Map<String, dynamic>> get _sortedExpiry {
    final rows = [..._expiryRows];
    rows.sort(
      (a, b) => (pickAmount(a, ['daysToExpiry']) ?? 0).compareTo(
        pickAmount(b, ['daysToExpiry']) ?? 0,
      ),
    );
    return rows;
  }

  static bool _isCritical(Map<String, dynamic> row) =>
      '${row['severity'] ?? ''}'.toLowerCase() == 'critical';

  static String _daysLabel(dynamic raw) {
    final days = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}') ?? 0;
    if (days < 0) return 'Expired ${-days} day${days == -1 ? '' : 's'} ago';
    if (days == 0) return 'Expires today';
    return 'In $days day${days == 1 ? '' : 's'}';
  }

  static String _actionsLabel(dynamic raw) {
    if (raw is! List) return '—';
    final labels = <String>[];
    for (final item in raw) {
      final key = '$item';
      labels.add(_actionLabels[key] ?? key.replaceAll('_', ' '));
    }
    return labels.isEmpty ? '—' : labels.join(' · ');
  }

  /// Shared "show all / show fewer" affordance for the capped report lists —
  /// the export still carries the complete table either way.
  Widget _showAllToggle({
    required bool expanded,
    required int shown,
    required int total,
    required String noun,
    required VoidCallback onTap,
  }) {
    return Center(
      child: TextButton.icon(
        onPressed: onTap,
        icon: Icon(
          expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
          size: 18,
        ),
        label: Text(
          expanded ? 'Show fewer $noun' : 'Show all $total $noun',
        ),
      ),
    );
  }

  /// Expiry rows open a detail sheet with the batch facts flattened for
  /// display — suggested actions arrive as a list, so they are joined first.
  Future<void> _openExpiry(Map<String, dynamic> row) {
    final flat = Map<String, dynamic>.from(row)
      ..['name'] = '${row['productName'] ?? 'Product'}'
      ..['suggestedActions'] = _actionsLabel(row['suggestedActions']);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) =>
          GenericDetailSheet(row: flat, session: widget.session),
    );
  }

  Future<void> _openExport() =>
      showReportExportSheet(context, buildDocument: _buildDocument);

  ReportDocument _buildDocument() {
    final valuation = _valuationBranches;
    final valUnits = _branchSum(valuation, 'totalStockUnits');
    final valCost = _branchSum(valuation, 'totalStockValuePesewas');
    final valRetail = _branchSum(valuation, 'totalRetailValuePesewas');
    final valSkus = _branchSum(valuation, 'totalProducts');
    final valMargin = valRetail - valCost;

    final daily = _dailyMoves;
    final products = _productMoves;
    final latest = daily.isEmpty ? null : daily.last;
    final totalsIn = daily.fold<num>(0, (s, d) => s + d.qtyIn);
    final totalsOut = daily.fold<num>(0, (s, d) => s + d.qtyOut);
    final totalsSold = daily.fold<num>(0, (s, d) => s + d.unitsSold);
    final totalsNet = daily.fold<num>(0, (s, d) => s + d.net);
    final productOpening = products.fold<num>(0, (s, p) => s + p.opening);
    final productClosing = products.fold<num>(0, (s, p) => s + p.closing);

    final expiry = _sortedExpiry;
    final critical = expiry.where(_isCritical).toList();
    final warning = expiry.where((row) => !_isCritical(row)).toList();
    final expiryQty = expiry.fold<num>(
      0,
      (s, row) => s + (pickAmount(row, ['quantityAtRisk']) ?? 0),
    );

    final kpis = <ReportKpi>[
      ReportKpi(
        label: 'Stock on hand',
        cell: ReportCell.integer(latest?.closing ?? valUnits),
        caption: latest == null
            ? 'live branch valuation'
            : 'units at ${dayLabel(latest.date)}',
      ),
      ReportKpi(
        label: 'Retail stock value',
        cell: ReportCell.money(valRetail),
        caption: '${valSkus.round()} active SKUs',
      ),
      ReportKpi(
        label: 'Stock at cost',
        cell: ReportCell.money(valCost),
        caption: 'potential margin ${money(valMargin)}',
      ),
      ReportKpi(
        label: 'Units received in',
        cell: ReportCell.integer(totalsIn),
        caption: _period.label,
      ),
      ReportKpi(
        label: 'Units issued out',
        cell: ReportCell.integer(totalsOut),
        caption: _period.label,
      ),
      ReportKpi(
        label: 'Units sold',
        cell: ReportCell.integer(totalsSold),
        caption: 'completed POS sales',
      ),
      ReportKpi(
        label: 'Net movement',
        cell: ReportCell.integer(totalsNet),
        caption: 'in − out',
      ),
      ReportKpi(
        label: 'Batches expiring ≤ 90 days',
        cell: ReportCell.integer(expiry.length),
        caption:
            '${critical.length} critical (≤ 30 days) · '
            '${expiryQty.round()} units at risk',
      ),
      if (latest != null)
        ReportKpi(
          label: 'Closing stock',
          cell: ReportCell.integer(latest.closing),
          caption:
              '${latest.products} product lines on ${dayLabel(latest.date)}',
        ),
    ];

    final tables = <ReportTable>[
      if (daily.isNotEmpty)
        ReportTable(
          title: 'Stock movement by day',
          description:
              'Opening stock, inbound and outbound movements, units sold and '
              'closing stock per trading day.',
          headers: const [
            'Date',
            'Opening',
            'In',
            'Out',
            'Units sold',
            'Net',
            'Closing',
          ],
          rows: [
            for (final day in daily)
              [
                ReportCell.date(day.date),
                ReportCell.integer(day.opening),
                ReportCell.integer(day.qtyIn),
                ReportCell.integer(day.qtyOut),
                ReportCell.integer(day.unitsSold),
                ReportCell.integer(
                  day.net,
                  tone: day.net < 0
                      ? ReportTone.warning
                      : (day.net > 0
                            ? ReportTone.positive
                            : ReportTone.neutral),
                ),
                ReportCell.integer(day.closing),
              ],
          ],
          totals: [
            const ReportCell.text('Total'),
            ReportCell.integer(daily.first.opening),
            ReportCell.integer(totalsIn),
            ReportCell.integer(totalsOut),
            ReportCell.integer(totalsSold),
            ReportCell.integer(totalsNet),
            ReportCell.integer(latest?.closing ?? 0),
          ],
        ),
      if (products.isNotEmpty)
        ReportTable(
          title: 'Stock movement by product',
          description:
              'Per-product opening, movements, units sold and closing stock '
              'for the selected window.',
          headers: const [
            'Product',
            'SKU',
            'Opening',
            'In',
            'Out',
            'Units sold',
            'Net',
            'Closing',
          ],
          rows: [
            for (final product in products)
              [
                ReportCell.text(product.name),
                ReportCell.text(product.sku),
                ReportCell.integer(product.opening),
                ReportCell.integer(product.qtyIn),
                ReportCell.integer(product.qtyOut),
                ReportCell.integer(product.unitsSold),
                ReportCell.integer(
                  product.net,
                  tone: product.net < 0
                      ? ReportTone.warning
                      : (product.net > 0
                            ? ReportTone.positive
                            : ReportTone.neutral),
                ),
                ReportCell.integer(product.closing),
              ],
          ],
          totals: [
            ReportCell.text('${products.length} products'),
            const ReportCell.text(''),
            ReportCell.integer(productOpening),
            ReportCell.integer(totalsIn),
            ReportCell.integer(totalsOut),
            ReportCell.integer(totalsSold),
            ReportCell.integer(totalsNet),
            ReportCell.integer(productClosing),
          ],
        ),
      if (expiry.isNotEmpty)
        ReportTable(
          title: 'Expiry risk',
          description:
              'Active batches expiring within 90 days. Critical ≤ 30 days.',
          headers: const [
            'Product',
            'Batch',
            'Expiry date',
            'Days to expiry',
            'Qty at risk',
            'Severity',
            'Suggested action',
          ],
          rows: [
            for (final row in expiry)
              [
                ReportCell.text('${row['productName'] ?? 'Product'}'),
                ReportCell.text('${row['batchNumber'] ?? '—'}'),
                ReportCell.date(row['expiryDate']),
                ReportCell.integer(
                  pickAmount(row, ['daysToExpiry']) ?? 0,
                  tone: _isCritical(row)
                      ? ReportTone.danger
                      : ReportTone.warning,
                ),
                ReportCell.integer(pickAmount(row, ['quantityAtRisk']) ?? 0),
                ReportCell.text(
                  _isCritical(row) ? 'Critical' : 'Warning',
                  tone: _isCritical(row)
                      ? ReportTone.danger
                      : ReportTone.warning,
                ),
                ReportCell.text(_actionsLabel(row['suggestedActions'])),
              ],
          ],
          totals: [
            ReportCell.text('${expiry.length} batches'),
            const ReportCell.text(''),
            const ReportCell.text(''),
            const ReportCell.text(''),
            ReportCell.integer(expiryQty),
            ReportCell.text(
              '${critical.length} critical · ${warning.length} warning',
            ),
            const ReportCell.text(''),
          ],
        ),
      if (valuation.isNotEmpty)
        ReportTable(
          title: 'Branch valuation',
          description: 'Live stock valuation snapshot per branch.',
          headers: const [
            'Branch',
            'Code',
            'Active SKUs',
            'Units',
            'Cost value (GH₵)',
            'Retail value (GH₵)',
            'Potential margin (GH₵)',
          ],
          rows: [
            for (final branch in valuation)
              [
                ReportCell.text('${branch['name'] ?? 'Branch'}'),
                ReportCell.text('${branch['code'] ?? '—'}'),
                ReportCell.integer(pickAmount(branch, ['totalProducts']) ?? 0),
                ReportCell.integer(
                  pickAmount(branch, ['totalStockUnits']) ?? 0,
                ),
                ReportCell.money(
                  pickAmount(branch, ['totalStockValuePesewas']) ?? 0,
                ),
                ReportCell.money(
                  pickAmount(branch, ['totalRetailValuePesewas']) ?? 0,
                ),
                ReportCell.money(
                  (pickAmount(branch, ['totalRetailValuePesewas']) ?? 0) -
                      (pickAmount(branch, ['totalStockValuePesewas']) ?? 0),
                ),
              ],
          ],
          totals: [
            ReportCell.text(_allBranches ? 'All branches' : 'Branch total'),
            const ReportCell.text(''),
            ReportCell.integer(valSkus),
            ReportCell.integer(valUnits),
            ReportCell.money(valCost),
            ReportCell.money(valRetail),
            ReportCell.money(valMargin),
          ],
        ),
    ];

    return ReportDocument(
      title: 'Inventory & expiry report',
      subtitle: 'Stock movement, valuation and expiry risk',
      periodLabel: _period.label,
      scopeLabel: _scopeTitle,
      generatedAt: DateTime.now(),
      kpis: kpis,
      tables: tables,
      notes: const [
        'Daily stock movement is recorded per branch; it is only included when the report scopes to the active branch.',
        'Opening stock is the quantity at the start of the day; closing = opening + net movement. Units sold count completed POS sales.',
        'Expiry risk lists active batches expiring within 90 days; critical batches expire within 30 days.',
        'Stock valuation is a live snapshot using active products: quantity on hand × cost price or selling price.',
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final valuation = _valuationBranches;
    final valUnits = _branchSum(valuation, 'totalStockUnits');
    final valCost = _branchSum(valuation, 'totalStockValuePesewas');
    final valRetail = _branchSum(valuation, 'totalRetailValuePesewas');
    final valSkus = _branchSum(valuation, 'totalProducts');
    final valMargin = valRetail - valCost;
    final maxRetail = valuation.fold<num>(
      1,
      (m, row) => (pickAmount(row, ['totalRetailValuePesewas']) ?? 0) > m
          ? (pickAmount(row, ['totalRetailValuePesewas']) ?? 0)
          : m,
    );

    final daily = _dailyMoves;
    final products = _productMoves;
    final totalsIn = daily.fold<num>(0, (s, d) => s + d.qtyIn);
    final totalsOut = daily.fold<num>(0, (s, d) => s + d.qtyOut);
    final totalsSold = daily.fold<num>(0, (s, d) => s + d.unitsSold);
    final totalsNet = daily.fold<num>(0, (s, d) => s + d.net);

    final expiry = _sortedExpiry;
    final criticalCount = expiry.where(_isCritical).length;
    final warningCount = expiry.length - criticalCount;
    final expiryQty = expiry.fold<num>(
      0,
      (s, row) => s + (pickAmount(row, ['quantityAtRisk']) ?? 0),
    );
    final displayExpiry = _showAllExpiry
        ? expiry
        : expiry.take(12).toList();
    final displayProducts = _showAllProducts
        ? products
        : products.take(10).toList();
    final displayDays = _showAllDays
        ? daily.reversed.toList()
        : daily.reversed.take(10).toList();
    final exportEnabled = !_loading && _error == null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Inventory & expiry'),
        actions: [
          IconButton(
            tooltip: 'Export & share report',
            onPressed: exportEnabled ? _openExport : null,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: 'Refresh inventory report',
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
              eyebrow: 'STOCK REPORT',
              title: "What moved, what's left, what expires next.",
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
                eyebrow: 'STOCK ON HAND · RETAIL VALUE',
                amountPesewas: valRetail,
                caption: '$_scopeTitle · live valuation snapshot',
                stats: [
                  ReportHeroStat(label: 'Units', value: '${valUnits.round()}'),
                  ReportHeroStat(label: 'At cost', amountPesewas: valCost),
                  ReportHeroStat(
                    label: 'Expiring',
                    value: '${expiry.length}',
                    tone: criticalCount > 0
                        ? ReportTone.danger
                        : (expiry.isNotEmpty
                              ? ReportTone.warning
                              : ReportTone.positive),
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
                    label: 'Potential margin',
                    amountPesewas: valMargin,
                    tone: ReportTone.positive,
                    caption: valRetail > 0
                        ? '${(valMargin / valRetail * 100).toStringAsFixed(1)}% of retail'
                        : 'retail − cost',
                  ),
                  ReportMetric(
                    label: 'Active SKUs',
                    value: '${valSkus.round()}',
                    caption: 'with stock on hand',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              JadeMetricRow(
                children: [
                  ReportMetric(
                    label: 'Batches expiring',
                    value: '${expiry.length}',
                    tone: criticalCount > 0
                        ? ReportTone.danger
                        : (expiry.isNotEmpty
                              ? ReportTone.warning
                              : ReportTone.neutral),
                    caption: '$criticalCount critical · $warningCount warning',
                  ),
                  ReportMetric(
                    label: 'Units at risk',
                    value: '${expiryQty.round()}',
                    tone: expiryQty > 0
                        ? ReportTone.warning
                        : ReportTone.neutral,
                    caption: 'within 90 days',
                  ),
                ],
              ),
              if (!_allBranches) ...[
                const SizedBox(height: 12),
                JadeMetricRow(
                  children: [
                    ReportMetric(
                      label: 'Units in',
                      value: '+${totalsIn.round()}',
                      tone: ReportTone.positive,
                      caption: _period.label,
                    ),
                    ReportMetric(
                      label: 'Units out',
                      value: '−${totalsOut.round()}',
                      tone: ReportTone.warning,
                      caption:
                          '${totalsSold.round()} sold · net ${totalsNet >= 0 ? '+' : ''}${totalsNet.round()}',
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              const SectionHeader(
                'Expiry risk · next 90 days',
                subtitle: 'Critical batches expire within 30 days',
              ),
              const SizedBox(height: 10),
              if (expiry.isEmpty)
                const ReportEmptyCard(
                  text: 'No active batches are expiring in the next 90 days.',
                  icon: Icons.verified_outlined,
                )
              else ...[
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < displayExpiry.length; i++) ...[
                        if (i > 0) const Divider(height: 1, indent: 68),
                        _ExpiryTile(
                          row: displayExpiry[i],
                          onTap: () => _openExpiry(displayExpiry[i]),
                        ),
                      ],
                    ],
                  ),
                ),
                if (expiry.length > 12 || _showAllExpiry) ...[
                  const SizedBox(height: 8),
                  _showAllToggle(
                    expanded: _showAllExpiry,
                    shown: 12,
                    total: expiry.length,
                    noun: 'batches',
                    onTap: () =>
                        setState(() => _showAllExpiry = !_showAllExpiry),
                  ),
                ],
              ],
              const SizedBox(height: 24),
              const SectionHeader(
                'Stock movement',
                subtitle: 'Opening, in, out, sold and closing stock',
              ),
              const SizedBox(height: 10),
              if (_allBranches)
                const ReportEmptyCard(
                  text:
                      'Daily stock movement is recorded per branch. Switch the '
                      'scope back to your active branch to see product-level '
                      'movement here.',
                  icon: Icons.swap_horiz_rounded,
                )
              else if (daily.isEmpty)
                const ReportEmptyCard(
                  text: 'No stock movements recorded in this period yet.',
                  icon: Icons.inventory_2_outlined,
                )
              else ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                    child: Builder(
                      builder: (context) {
                        final range = reportRange(_period);
                        final dense = denseDaily(
                          [
                            for (final day in daily)
                              {
                                'date': day.date,
                                'qty_in': day.qtyIn,
                                'qty_out': day.qtyOut,
                                'units_sold': day.unitsSold,
                              },
                          ],
                          keys: const ['qty_in', 'qty_out', 'units_sold'],
                          from: range.from,
                          to: range.to,
                        );
                        return JadeLineChart(
                          dates: dense.dates,
                          height: 210,
                          emptyMessage: 'No stock movements in this period.',
                          series: [
                            ChartSeries(
                              label: 'Stock in',
                              color: colors.primary,
                              values: dense.values['qty_in']!,
                              fill: true,
                              format: (v) => '${v.round()}',
                            ),
                            ChartSeries(
                              label: 'Stock out',
                              color: colors.danger,
                              values: dense.values['qty_out']!,
                              format: (v) => '${v.round()}',
                            ),
                            ChartSeries(
                              label: 'Units sold',
                              color: JadeTheme.gold,
                              values: dense.values['units_sold']!,
                              format: (v) => '${v.round()}',
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < displayDays.length; i++) ...[
                        if (i > 0) const Divider(height: 1, indent: 62),
                        _DayMoveTile(day: displayDays[i]),
                      ],
                    ],
                  ),
                ),
                if (daily.length > 10 || _showAllDays) ...[
                  const SizedBox(height: 8),
                  _showAllToggle(
                    expanded: _showAllDays,
                    shown: 10,
                    total: daily.length,
                    noun: 'trading days',
                    onTap: () => setState(() => _showAllDays = !_showAllDays),
                  ),
                ],
                const SizedBox(height: 16),
                const SectionHeader(
                  'Product movement',
                  subtitle: 'Top products by units sold in this period',
                ),
                const SizedBox(height: 10),
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < displayProducts.length; i++) ...[
                        if (i > 0) const Divider(height: 1, indent: 62),
                        _ProductMoveTile(product: displayProducts[i]),
                      ],
                    ],
                  ),
                ),
                if (products.length > 10 || _showAllProducts) ...[
                  const SizedBox(height: 8),
                  _showAllToggle(
                    expanded: _showAllProducts,
                    shown: 10,
                    total: products.length,
                    noun: 'products',
                    onTap: () =>
                        setState(() => _showAllProducts = !_showAllProducts),
                  ),
                ],
              ],
              const SizedBox(height: 24),
              const SectionHeader(
                'Stock valuation by branch',
                subtitle: 'Live snapshot · cost, retail and potential margin',
              ),
              const SizedBox(height: 10),
              if (valuation.isEmpty)
                const ReportEmptyCard(
                  text: 'Branch valuation is not available right now.',
                  icon: Icons.storefront_outlined,
                )
              else
                for (final branch in valuation) ...[
                  _ValuationCard(branch: branch, maxRetail: maxRetail),
                  const SizedBox(height: 10),
                ],
              const SizedBox(height: 8),
              const ReportNoteCard(
                text:
                    'Opening and closing stock come from the stock ledger. '
                    'Expiry risk covers active batches expiring within 90 days. '
                    'Valuation is a live snapshot using active product cost and '
                    'selling prices.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ExpiryTile extends StatelessWidget {
  const _ExpiryTile({required this.row, this.onTap});

  final Map<String, dynamic> row;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final critical = _InventoryReportPageState._isCritical(row);
    final color = critical ? colors.danger : colors.warning;
    final qty = pickAmount(row, ['quantityAtRisk'])?.toInt() ?? 0;
    final batch = '${row['batchNumber'] ?? '—'}';
    final actions = _InventoryReportPageState._actionsLabel(
      row['suggestedActions'],
    );
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: JadeIconBox(
        critical ? Icons.priority_high_rounded : Icons.hourglass_bottom_rounded,
        size: 40,
        color: color,
        background: color.withValues(alpha: 0.1),
      ),
      title: Text(
        '${row['productName'] ?? 'Product'}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 2),
          Text(
            'Batch $batch · ${dayLabel(row['expiryDate'])} · '
            '${_InventoryReportPageState._daysLabel(row['daysToExpiry'])}',
            style: TextStyle(fontSize: 12.5, color: colors.muted),
          ),
          const SizedBox(height: 2),
          Text(
            actions,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '$qty u',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14,
              color: color,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            critical ? 'CRITICAL' : 'WARNING',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.4,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayMoveTile extends StatelessWidget {
  const _DayMoveTile({required this.day});

  final _DayMove day;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: colors.surfaceAlt,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Text(
          day.date.length >= 10 ? day.date.substring(8, 10) : '—',
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 15,
            color: JadeTheme.jadeDeep,
            fontFeatures: JadeTheme.tabularFigures,
          ),
        ),
      ),
      title: Text(
        dayLabel(day.date),
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
      ),
      subtitle: Text(
        'In ${day.qtyIn.round()} · Out ${day.qtyOut.round()} · '
        'Sold ${day.unitsSold.round()} · ${day.products} lines',
        style: TextStyle(fontSize: 12.5, color: colors.muted),
      ),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${day.closing.round()}',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
          Text(
            'closing',
            style: TextStyle(fontSize: 10.5, color: colors.muted),
          ),
        ],
      ),
    );
  }
}

class _ProductMoveTile extends StatelessWidget {
  const _ProductMoveTile({required this.product});

  final _ProductMove product;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      title: Text(
        product.name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
      ),
      subtitle: Text(
        '${product.sku} · In ${product.qtyIn.round()} · '
        'Out ${product.qtyOut.round()} · Sold ${product.unitsSold.round()}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12.5, color: colors.muted),
      ),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${product.closing.round()}',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
          Text(
            'closing',
            style: TextStyle(fontSize: 10.5, color: colors.muted),
          ),
        ],
      ),
    );
  }
}

class _ValuationCard extends StatelessWidget {
  const _ValuationCard({required this.branch, required this.maxRetail});

  final Map<String, dynamic> branch;
  final num maxRetail;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final code = '${branch['code'] ?? '—'}';
    final name = '${branch['name'] ?? 'Branch'}';
    final status = '${branch['status'] ?? 'active'}';
    final retail = pickAmount(branch, ['totalRetailValuePesewas']) ?? 0;
    final cost = pickAmount(branch, ['totalStockValuePesewas']) ?? 0;
    final units = pickAmount(branch, ['totalStockUnits'])?.toInt() ?? 0;
    final skus = pickAmount(branch, ['totalProducts'])?.toInt() ?? 0;
    final fraction = maxRetail > 0
        ? (retail / maxRetail).toDouble().clamp(0.02, 1.0)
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
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
                StatusChip(status: status, compact: true),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _ValStat(label: 'Retail value', amount: retail),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ValStat(label: 'Cost value', amount: cost),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ValStat(
                    label: 'Margin',
                    amount: retail - cost,
                    color: colors.primaryStrong,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            HorizontalBar(
              fraction: fraction,
              color: colors.primary,
              height: 6,
              backgroundColor: colors.surfaceAlt,
            ),
            const SizedBox(height: 8),
            Text(
              '$units units · $skus active SKUs',
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _ValStat extends StatelessWidget {
  const _ValStat({required this.label, required this.amount, this.color});

  final String label;
  final num amount;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
            color: colors.muted,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            money(amount),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
              color: color ?? colors.text,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}
