import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/visuals.dart';
import '../management/purchase_order_sheet.dart';
import 'report_data.dart';
import 'report_export.dart';
import 'report_widgets.dart';

/// Procurement report: purchase orders raised in the window, what is paid vs
/// still owed, overdue deliveries and supplier exposure. Tapping a purchase
/// order opens the same drill-down sheet the management workspace uses.
class ProcurementReportPage extends StatefulWidget {
  const ProcurementReportPage({
    super.key,
    required this.session,
    this.initialRange,
    this.initialAllBranches = false,
  });

  final SessionController session;
  final JadeDateRange? initialRange;
  final bool initialAllBranches;

  @override
  State<ProcurementReportPage> createState() => _ProcurementReportPageState();
}

class _ProcurementReportPageState extends State<ProcurementReportPage> {
  static const _settledStatuses = {'received', 'invoiced', 'paid', 'cancelled'};

  late JadeDateRange _period;
  bool _allBranches = false;
  bool _loading = true;
  String? _error;

  List<Map<String, dynamic>> _orders = const [];
  Map<String, String> _supplierNames = const {};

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

  Future<List<Map<String, dynamic>>> _loadSuppliers() async {
    try {
      return await fetchPagedRows(widget.session.api, 'suppliers', const {
        'includeInactive': 'true',
      });
    } catch (_) {
      // Supplier names are a nicety; a failed directory read must never hide
      // the purchase orders themselves.
      return const [];
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        fetchPagedRows(
          widget.session.api,
          'suppliers/purchase-orders/store',
          <String, dynamic>{if (_allBranches) 'storeId': 'all'},
        ),
        _loadSuppliers(),
      ]);
      if (!mounted) return;
      final orders = results[0] as List<Map<String, dynamic>>;
      final suppliers = results[1] as List<Map<String, dynamic>>;
      setState(() {
        _orders = orders;
        _supplierNames = {
          for (final row in suppliers)
            if (row['id'] != null && row['name'] != null)
              '${row['id']}': '${row['name']}',
        };
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
          _orders = const [];
        });
      }
    }
  }

  List<Map<String, dynamic>> get _filtered {
    final range = reportRange(_period);
    final rows = _orders
        .where((row) => withinPeriod(row['orderDate'], range.from, range.to))
        .toList();
    rows.sort(
      (a, b) => '${b['orderDate'] ?? ''}'.compareTo('${a['orderDate'] ?? ''}'),
    );
    return rows;
  }

  static String _status(Map<String, dynamic> row) =>
      '${row['status'] ?? 'draft'}'.toLowerCase();

  static bool _isCancelled(Map<String, dynamic> row) =>
      _status(row) == 'cancelled';

  static num _total(Map<String, dynamic> row) =>
      pickAmount(row, ['totalPesewas']) ?? 0;

  static num _paid(Map<String, dynamic> row) =>
      pickAmount(row, ['paidAmountPesewas']) ?? 0;

  static num _balance(Map<String, dynamic> row) =>
      pickAmount(row, ['balancePesewas']) ?? (_total(row) - _paid(row));

  static bool _isOverdue(Map<String, dynamic> row) {
    if (_settledStatuses.contains(_status(row))) return false;
    final expected = reportDate(row['expectedDeliveryDate']);
    if (expected == null) return false;
    final now = DateTime.now();
    return expected.isBefore(DateTime(now.year, now.month, now.day));
  }

  String _supplierName(Map<String, dynamic> row) {
    final id = '${row['supplierId'] ?? ''}';
    final name = _supplierNames[id];
    if (name != null && name.isNotEmpty) return name;
    return id.length >= 8 ? 'Supplier ${id.substring(0, 8)}' : 'Supplier';
  }

  List<
    ({
      String id,
      String name,
      int orders,
      num total,
      num paid,
      num balance,
      int open,
    })
  >
  get _exposure {
    final buckets =
        <
          String,
          ({
            String id,
            String name,
            int orders,
            num total,
            num paid,
            num balance,
            int open,
          })
        >{};
    for (final row in _filtered) {
      if (_isCancelled(row)) continue;
      final id = '${row['supplierId'] ?? _supplierName(row)}';
      final name = _supplierName(row);
      final prev = buckets[id];
      final balance = _balance(row);
      buckets[id] = (
        id: id,
        name: name,
        orders: (prev?.orders ?? 0) + 1,
        total: (prev?.total ?? 0) + _total(row),
        paid: (prev?.paid ?? 0) + _paid(row),
        balance: (prev?.balance ?? 0) + balance,
        open: (prev?.open ?? 0) + (balance > 0 ? 1 : 0),
      );
    }
    final list = buckets.values.toList()
      ..sort((a, b) {
        final byBalance = b.balance.compareTo(a.balance);
        return byBalance != 0 ? byBalance : b.total.compareTo(a.total);
      });
    return list;
  }

  Future<void> _openOrder(Map<String, dynamic> row) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => PurchaseOrderSheet(
        session: widget.session,
        purchaseOrder: row,
        supplierName: _supplierName(row),
        onChanged: _load,
      ),
    );
  }

  Future<void> _openExport() =>
      showReportExportSheet(context, buildDocument: _buildDocument);

  ReportDocument _buildDocument() {
    final rows = [..._filtered]
      ..sort(
        (a, b) =>
            '${b['orderDate'] ?? ''}'.compareTo('${a['orderDate'] ?? ''}'),
      );
    final active = rows.where((row) => !_isCancelled(row)).toList();
    final totalValue = active.fold<num>(0, (s, r) => s + _total(r));
    final paid = active.fold<num>(0, (s, r) => s + _paid(r));
    final balance = active.fold<num>(0, (s, r) => s + _balance(r));
    final openCount = active.where((row) => _balance(row) > 0).length;
    final overdue = active.where(_isOverdue).toList();
    final cancelled = rows.where(_isCancelled).toList();
    final exposure = _exposure;
    final exposureBalance = exposure.fold<num>(0, (s, e) => s + e.balance);
    final topSupplier = exposure.isNotEmpty ? exposure.first : null;

    final kpis = <ReportKpi>[
      ReportKpi(
        label: 'Purchase order value',
        cell: ReportCell.money(totalValue),
        caption:
            '${active.length} active order${active.length == 1 ? '' : 's'} · ${_period.label}',
      ),
      ReportKpi(
        label: 'Paid to suppliers',
        cell: ReportCell.money(paid),
        caption: totalValue > 0
            ? '${(paid / totalValue * 100).toStringAsFixed(1)}% settled'
            : 'nothing settled yet',
      ),
      ReportKpi(
        label: 'Outstanding balance',
        cell: ReportCell.money(balance),
        caption: '$openCount order${openCount == 1 ? '' : 's'} with a balance',
      ),
      ReportKpi(
        label: 'Overdue deliveries',
        cell: ReportCell.integer(overdue.length),
        caption: 'past expected date, not yet received',
      ),
      ReportKpi(
        label: 'Cancelled orders',
        cell: ReportCell.integer(cancelled.length),
        caption: cancelled.isEmpty
            ? 'none in this window'
            : "${money(cancelled.fold<num>(0, (s, r) => s + _total(r)))} cancelled",
      ),
      if (topSupplier != null)
        ReportKpi(
          label: 'Top exposure',
          cell: ReportCell.text(topSupplier.name),
          caption:
              '${money(topSupplier.balance)} outstanding across '
              '${topSupplier.orders} order${topSupplier.orders == 1 ? '' : 's'}',
        ),
    ];

    final tables = <ReportTable>[
      if (exposure.isNotEmpty)
        ReportTable(
          title: 'Supplier exposure',
          description:
              'Active purchase orders in the window grouped by supplier, '
              'ordered by outstanding balance.',
          headers: const [
            'Supplier',
            'Orders',
            'Open orders',
            'Total ordered (GH₵)',
            'Paid (GH₵)',
            'Balance (GH₵)',
            'Share of balance',
          ],
          rows: [
            for (final entry in exposure)
              [
                ReportCell.text(entry.name),
                ReportCell.integer(entry.orders),
                ReportCell.integer(entry.open),
                ReportCell.money(entry.total),
                ReportCell.money(entry.paid),
                ReportCell.money(
                  entry.balance,
                  tone: entry.balance > 0
                      ? ReportTone.warning
                      : ReportTone.positive,
                ),
                ReportCell.percent(
                  exposureBalance > 0 ? entry.balance / exposureBalance : 0,
                ),
              ],
          ],
          totals: [
            const ReportCell.text('Total'),
            ReportCell.integer(active.length),
            ReportCell.integer(openCount),
            ReportCell.money(totalValue),
            ReportCell.money(paid),
            ReportCell.money(balance),
            ReportCell.percent(exposureBalance > 0 ? 1 : 0),
          ],
        ),
      ReportTable(
        title: 'Purchase orders',
        description: 'Purchase orders raised in the selected window.',
        headers: const [
          'PO number',
          'Supplier',
          'Branch',
          'Status',
          'Order date',
          'Expected delivery',
          'Total (GH₵)',
          'Paid (GH₵)',
          'Balance (GH₵)',
          'Approved by',
        ],
        rows: [
          for (final row in rows)
            [
              ReportCell.text('${row['poNumber'] ?? 'PO'}'),
              ReportCell.text(_supplierName(row)),
              ReportCell.text('${row['storeCode'] ?? row['storeName'] ?? '—'}'),
              ReportCell.text(_status(row).replaceAll('_', ' ')),
              ReportCell.date(row['orderDate']),
              row['expectedDeliveryDate'] == null
                  ? const ReportCell.text('—')
                  : ReportCell.date(row['expectedDeliveryDate']),
              ReportCell.money(_total(row)),
              ReportCell.money(_paid(row)),
              ReportCell.money(
                _balance(row),
                tone: _isCancelled(row)
                    ? ReportTone.neutral
                    : (_balance(row) > 0
                          ? ReportTone.warning
                          : ReportTone.positive),
              ),
              ReportCell.text(pickString(row, ['approverName']) ?? '—'),
            ],
        ],
        totals: [
          const ReportCell.text('Total'),
          ReportCell.text('${rows.length} order${rows.length == 1 ? '' : 's'}'),
          const ReportCell.text(''),
          const ReportCell.text(''),
          const ReportCell.text(''),
          const ReportCell.text(''),
          ReportCell.money(rows.fold<num>(0, (s, r) => s + _total(r))),
          ReportCell.money(rows.fold<num>(0, (s, r) => s + _paid(r))),
          ReportCell.money(rows.fold<num>(0, (s, r) => s + _balance(r))),
          const ReportCell.text(''),
        ],
      ),
    ];

    return ReportDocument(
      title: 'Procurement report',
      subtitle: 'Purchase orders, supplier exposure and outstanding balances',
      periodLabel: _period.label,
      scopeLabel: _scopeTitle,
      generatedAt: DateTime.now(),
      kpis: kpis,
      tables: tables,
      notes: const [
        'Orders are included when their order date falls inside the selected window. Cancelled orders are excluded from value, exposure and balance totals.',
        'Outstanding balance is the unpaid portion of each order as recorded by supplier payments.',
        'Overdue deliveries are orders past their expected delivery date that are not yet received, invoiced, paid or cancelled.',
        'Supplier exposure groups active orders by supplier and orders them by outstanding balance.',
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final rows = _filtered;
    final exportEnabled = !_loading && _error == null;
    final active = rows.where((row) => !_isCancelled(row)).toList();
    final totalValue = active.fold<num>(0, (s, r) => s + _total(r));
    final paid = active.fold<num>(0, (s, r) => s + _paid(r));
    final balance = active.fold<num>(0, (s, r) => s + _balance(r));
    final openCount = active.where((row) => _balance(row) > 0).length;
    final overdue = active.where(_isOverdue).length;
    final exposure = _exposure;
    final exposureBalance = exposure.fold<num>(0, (s, e) => s + e.balance);
    final maxBalance = exposure.fold<num>(
      1,
      (m, e) => e.balance > m ? e.balance : m,
    );
    final displayExposure = exposure.take(8).toList();
    final displayOrders = rows.take(25).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Procurement'),
        actions: [
          IconButton(
            tooltip: 'Export & share report',
            onPressed: exportEnabled ? _openExport : null,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: 'Refresh purchase orders',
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
              eyebrow: 'PROCUREMENT REPORT',
              title: 'What we ordered, owe and await.',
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
                eyebrow: 'PURCHASE ORDER VALUE · ${_period.label}',
                amountPesewas: totalValue,
                caption:
                    '${active.length} active order${active.length == 1 ? '' : 's'} · '
                    '$openCount with an outstanding balance',
                stats: [
                  ReportHeroStat(label: 'Paid', amountPesewas: paid),
                  ReportHeroStat(
                    label: 'Outstanding',
                    amountPesewas: balance,
                    tone: balance > 0
                        ? ReportTone.warning
                        : ReportTone.positive,
                  ),
                  ReportHeroStat(
                    label: 'Overdue',
                    value: '$overdue',
                    tone: overdue > 0 ? ReportTone.danger : ReportTone.positive,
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
                    label: 'Purchase orders',
                    value: '${active.length}',
                    caption: _period.label,
                  ),
                  ReportMetric(
                    label: 'Open commitments',
                    amountPesewas: balance,
                    tone: balance > 0
                        ? ReportTone.warning
                        : ReportTone.positive,
                    caption:
                        '$openCount order${openCount == 1 ? '' : 's'} with balance',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              JadeMetricRow(
                children: [
                  ReportMetric(
                    label: 'Paid to suppliers',
                    amountPesewas: paid,
                    tone: ReportTone.positive,
                    caption: totalValue > 0
                        ? '${(paid / totalValue * 100).toStringAsFixed(1)}% settled'
                        : 'nothing settled yet',
                  ),
                  ReportMetric(
                    label: 'Overdue deliveries',
                    value: '$overdue',
                    tone: overdue > 0 ? ReportTone.danger : ReportTone.neutral,
                    caption: 'past expected date',
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Supplier exposure',
                subtitle: 'Outstanding balance by supplier · highest first',
              ),
              const SizedBox(height: 10),
              if (exposure.isEmpty)
                const ReportEmptyCard(
                  text: 'No active purchase orders in this period.',
                  icon: Icons.local_shipping_outlined,
                )
              else ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        for (var i = 0; i < displayExposure.length; i++) ...[
                          if (i > 0) const SizedBox(height: 14),
                          _ExposureBar(
                            entry: displayExposure[i],
                            exposureTotal: exposureBalance,
                            maxBalance: maxBalance,
                            colors: colors,
                            highlight: i == 0,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (exposure.length > displayExposure.length) ...[
                  const SizedBox(height: 8),
                  ReportNoteCard(
                    text:
                        'Showing the top ${displayExposure.length} of '
                        '${exposure.length} suppliers — export for the full '
                        'exposure table.',
                  ),
                ],
              ],
              const SizedBox(height: 24),
              const SectionHeader(
                'Purchase orders',
                subtitle: 'Newest order date first · tap one to inspect it',
              ),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                const ReportEmptyCard(
                  text: 'No purchase orders raised in this period.',
                  icon: Icons.receipt_long_outlined,
                )
              else ...[
                for (final row in displayOrders) ...[
                  _PoCard(
                    row: row,
                    supplierName: _supplierName(row),
                    showStore: _allBranches,
                    overdue: _isOverdue(row),
                    onTap: () => _openOrder(row),
                  ),
                  const SizedBox(height: 9),
                ],
                if (rows.length > displayOrders.length) ...[
                  const SizedBox(height: 2),
                  ReportNoteCard(
                    text:
                        'Showing the latest ${displayOrders.length} of '
                        '${rows.length} orders — export for every purchase '
                        'order in the window.',
                  ),
                ],
              ],
              const SizedBox(height: 12),
              const ReportNoteCard(
                text:
                    'Cancelled orders are excluded from value, exposure and '
                    'balance totals. Overdue counts orders past their expected '
                    'delivery date that are not yet received, invoiced or paid.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ExposureBar extends StatelessWidget {
  const _ExposureBar({
    required this.entry,
    required this.exposureTotal,
    required this.maxBalance,
    required this.colors,
    required this.highlight,
  });

  final ({
    String id,
    String name,
    int orders,
    num total,
    num paid,
    num balance,
    int open,
  })
  entry;
  final num exposureTotal;
  final num maxBalance;
  final JadeColors colors;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final share = exposureTotal > 0 ? entry.balance / exposureTotal : 0.0;
    final fraction = maxBalance > 0
        ? (entry.balance / maxBalance).clamp(0.02, 1.0)
        : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                entry.name,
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
              '${entry.orders} PO${entry.orders == 1 ? '' : 's'} · '
              'bal ${money(entry.balance)}',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: colors.muted,
                fontFeatures: JadeTheme.tabularFigures,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        HorizontalBar(
          fraction: fraction.toDouble(),
          color: highlight ? JadeTheme.gold : colors.primary,
          backgroundColor: colors.surfaceAlt,
        ),
        const SizedBox(height: 4),
        Text(
          'Ordered ${money(entry.total)} · Paid ${money(entry.paid)} · '
          '${(share * 100).toStringAsFixed(1)}% of outstanding',
          style: TextStyle(fontSize: 11.5, color: colors.muted),
        ),
      ],
    );
  }
}

class _PoCard extends StatelessWidget {
  const _PoCard({
    required this.row,
    required this.supplierName,
    required this.showStore,
    required this.overdue,
    required this.onTap,
  });

  final Map<String, dynamic> row;
  final String supplierName;
  final bool showStore;
  final bool overdue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final status = '${row['status'] ?? 'draft'}';
    final total = pickAmount(row, ['totalPesewas']) ?? 0;
    final balance = pickAmount(row, ['balancePesewas']) ?? 0;
    final expected = row['expectedDeliveryDate'];
    final store = [
      pickString(row, ['storeCode']),
      pickString(row, ['storeName']),
    ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    final meta = <String>[
      dayLabel(row['orderDate']),
      if (showStore && store.isNotEmpty) store,
      if (expected != null) 'Due ${dayLabel(expected)}',
    ];

    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  JadeIconBox(
                    Icons.local_shipping_outlined,
                    size: 40,
                    color: overdue ? colors.danger : JadeTheme.jadeDeep,
                    background: overdue
                        ? colors.danger.withValues(alpha: 0.1)
                        : JadeTheme.jadeSoft,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${row['poNumber'] ?? 'Purchase order'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          supplierName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        money(total),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                          fontFeatures: JadeTheme.tabularFigures,
                        ),
                      ),
                      if (balance > 0 && status.toLowerCase() != 'cancelled')
                        Text(
                          'bal ${money(balance)}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: colors.warning,
                            fontFeatures: JadeTheme.tabularFigures,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  StatusChip(status: status, compact: true),
                  if (overdue) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colors.danger.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        'OVERDUE',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.4,
                          color: colors.danger,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      meta.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: colors.muted,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
