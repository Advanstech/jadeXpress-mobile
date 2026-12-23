import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/visuals.dart';
import '../management/detail_sheets.dart';
import 'report_data.dart';
import 'report_export.dart';
import 'report_widgets.dart';

/// Operating spend report: totals and category mix from
/// `GET /expenses/summary` plus the full expense register from `GET /expenses`.
class ExpensesReportPage extends StatefulWidget {
  const ExpensesReportPage({
    super.key,
    required this.session,
    this.initialRange,
    this.initialAllBranches = false,
  });

  final SessionController session;
  final JadeDateRange? initialRange;
  final bool initialAllBranches;

  @override
  State<ExpensesReportPage> createState() => _ExpensesReportPageState();
}

class _ExpensesReportPageState extends State<ExpensesReportPage> {
  late JadeDateRange _period;
  bool _allBranches = false;
  bool _loading = true;
  String? _error;

  Map<String, dynamic> _summary = const {};
  List<Map<String, dynamic>> _rows = const [];
  bool _showAllCategories = false;
  bool _showAllRows = false;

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
        widget.session.api.get('expenses/summary', query: query),
        fetchPagedRows(widget.session.api, 'expenses', query),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = reportMap(results[0]);
        _rows = results[1] as List<Map<String, dynamic>>;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
          _summary = const {};
          _rows = const [];
        });
      }
    }
  }

  List<Map<String, dynamic>> get _categories {
    final rows = reportRows(_summary['byCategory']);
    return [...rows]..sort(
      (a, b) => (pickAmount(b, ['total']) ?? 0).compareTo(
        pickAmount(a, ['total']) ?? 0,
      ),
    );
  }

  List<Map<String, dynamic>> get _sortedRows {
    final rows = [..._rows];
    rows.sort((a, b) {
      final da = '${a['expenseDate'] ?? a['date'] ?? ''}';
      final db = '${b['expenseDate'] ?? b['date'] ?? ''}';
      return db.compareTo(da);
    });
    return rows;
  }

  num get _totalSpend =>
      pickAmount(_summary, ['totalAmountPesewas']) ??
      _categories.fold<num>(
        0,
        (sum, row) => sum + (pickAmount(row, ['total']) ?? 0),
      );

  num get _thisMonth => pickAmount(_summary, ['thisMonthPesewas']) ?? 0;

  String _categoryName(Map<String, dynamic> row) {
    final name = pickString(row, ['categoryName']);
    if (name != null && name.isNotEmpty) return name;
    final nested = row['category'];
    if (nested is Map) {
      final nestedName = pickString(Map<String, dynamic>.from(nested), [
        'name',
      ]);
      if (nestedName != null && nestedName.isNotEmpty) return nestedName;
    }
    return 'Uncategorised';
  }

  String _recordedBy(Map<String, dynamic> row) {
    final logged = row['loggedBy'];
    if (logged is Map) {
      final name = pickString(Map<String, dynamic>.from(logged), ['name']);
      if (name != null && name.isNotEmpty) return name;
    }
    return pickString(row, ['staffName']) ?? '';
  }

  Future<void> _openExport() =>
      showReportExportSheet(context, buildDocument: _buildDocument);

  /// Register rows are full expense records, so they open the same detail
  /// sheet used on the Team & access expenses module.
  Future<void> _openExpense(Map<String, dynamic> row) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) =>
          ExpenseDetailSheet(row: Map<String, dynamic>.from(row), session: widget.session),
    );
  }

  ReportDocument _buildDocument() {
    final total = _totalSpend;
    final categories = _categories;
    final rows = _sortedRows;
    final entryCount = rows.length;
    final avg = entryCount > 0 ? (total / entryCount).round() : 0;

    Map<String, dynamic>? largest;
    for (final row in rows) {
      final amount = pickAmount(row, ['amountPesewas']) ?? 0;
      if (amount > (pickAmount(largest ?? const {}, ['amountPesewas']) ?? -1)) {
        largest = row;
      }
    }
    final topCategory = categories.isNotEmpty ? categories.first : null;

    final categoryTotal = categories.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['total']) ?? 0),
    );
    final categoryCount = categories.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['count']) ?? 0),
    );

    final kpis = <ReportKpi>[
      ReportKpi(
        label: 'Total spend',
        cell: ReportCell.money(total),
        caption: _period.label,
      ),
      ReportKpi(
        label: 'Entries',
        cell: ReportCell.integer(entryCount),
        caption: 'expense records',
      ),
      ReportKpi(
        label: 'Average per entry',
        cell: ReportCell.money(avg),
        caption: 'total ÷ entries',
      ),
      ReportKpi(
        label: 'This calendar month',
        cell: ReportCell.money(_thisMonth),
        caption: 'live month-to-date',
      ),
      if (topCategory != null)
        ReportKpi(
          label: 'Top category',
          cell: ReportCell.text(_categoryName(topCategory)),
          caption:
              '${money(pickAmount(topCategory, ['total']) ?? 0)} · '
              '${pickAmount(topCategory, ['count'])?.toInt() ?? 0} entries',
        ),
      if (largest != null)
        ReportKpi(
          label: 'Largest expense',
          cell: ReportCell.money(pickAmount(largest, ['amountPesewas']) ?? 0),
          caption:
              '${pickString(largest, ['description']) ?? _categoryName(largest)} · '
              '${dayLabel(largest['expenseDate'] ?? largest['date'])}',
        ),
    ];

    final tables = <ReportTable>[
      if (categories.isNotEmpty)
        ReportTable(
          title: 'Spending by category',
          description: 'How operating spend splits across expense categories.',
          headers: const ['Category', 'Entries', 'Total (GH₵)', 'Share'],
          rows: [
            for (final row in categories)
              [
                ReportCell.text(_categoryName(row)),
                ReportCell.integer(pickAmount(row, ['count']) ?? 0),
                ReportCell.money(pickAmount(row, ['total']) ?? 0),
                ReportCell.percent(
                  categoryTotal > 0
                      ? (pickAmount(row, ['total']) ?? 0) / categoryTotal
                      : 0,
                ),
              ],
          ],
          totals: [
            const ReportCell.text('Total'),
            ReportCell.integer(categoryCount),
            ReportCell.money(categoryTotal),
            ReportCell.percent(categoryTotal > 0 ? 1 : 0),
          ],
        ),
      ReportTable(
        title: 'Expense register',
        description:
            'Every recorded expense in the selected window, newest first.',
        headers: const [
          'Date',
          'Category',
          'Description',
          'Vendor',
          'Recorded by',
          'Reference',
          'Approved',
          'Amount (GH₵)',
        ],
        rows: [
          for (final row in rows)
            [
              ReportCell.date(row['expenseDate'] ?? row['date']),
              ReportCell.text(_categoryName(row)),
              ReportCell.text(pickString(row, ['description']) ?? '—'),
              ReportCell.text(pickString(row, ['vendor']) ?? '—'),
              ReportCell.text(
                _recordedBy(row).isEmpty ? '—' : _recordedBy(row),
              ),
              ReportCell.text(pickString(row, ['referenceNumber']) ?? '—'),
              ReportCell.text(row['approvedById'] != null ? 'Yes' : 'No'),
              ReportCell.money(pickAmount(row, ['amountPesewas']) ?? 0),
            ],
        ],
        totals: [
          const ReportCell.text('Total'),
          const ReportCell.text(''),
          ReportCell.text('$entryCount entries'),
          const ReportCell.text(''),
          const ReportCell.text(''),
          const ReportCell.text(''),
          const ReportCell.text(''),
          ReportCell.money(total),
        ],
      ),
    ];

    return ReportDocument(
      title: 'Operating expenses report',
      subtitle: 'Spending by category with the full expense register',
      periodLabel: _period.label,
      scopeLabel: _scopeTitle,
      generatedAt: DateTime.now(),
      kpis: kpis,
      tables: tables,
      notes: const [
        "The total covers the selected period and scope. 'This calendar month' is a live month-to-date figure independent of the chosen window.",
        'Expenses are recorded against a branch; cross-branch totals sum every branch included in the scope.',
        'The register lists expenses visible to your role. Approved shows whether an approver is recorded on the entry.',
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final total = _totalSpend;
    final categories = _categories;
    final rows = _sortedRows;
    final entryCount = rows.length;
    final avg = entryCount > 0 ? (total / entryCount).round() : 0;
    final exportEnabled = !_loading && _error == null;
    final categoryTotal = categories.fold<num>(
      0,
      (sum, row) => sum + (pickAmount(row, ['total']) ?? 0),
    );
    final topCategory = categories.isNotEmpty ? categories.first : null;
    final topShare = topCategory != null && categoryTotal > 0
        ? (pickAmount(topCategory, ['total']) ?? 0) / categoryTotal
        : 0;
    final displayCategories = _showAllCategories
        ? categories
        : categories.take(10).toList();
    final displayRows = _showAllRows ? rows : rows.take(25).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Expenses'),
        actions: [
          IconButton(
            tooltip: 'Export & share report',
            onPressed: exportEnabled ? _openExport : null,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: 'Refresh expenses',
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
              eyebrow: 'SPENDING REPORT',
              title: 'Where the cedi goes.',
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
                eyebrow: 'OPERATING SPEND · ${_period.label}',
                amountPesewas: total,
                valueTone: ReportTone.gold,
                caption:
                    '$entryCount expense entr${entryCount == 1 ? 'y' : 'ies'} · this calendar month ${money(_thisMonth)}',
                stats: [
                  ReportHeroStat(label: 'Entries', value: '$entryCount'),
                  ReportHeroStat(label: 'Avg / entry', amountPesewas: avg),
                  ReportHeroStat(
                    label: 'Top category',
                    value: topCategory == null
                        ? '—'
                        : _shortName(_categoryName(topCategory)),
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
                    label: 'This month',
                    amountPesewas: _thisMonth,
                    caption: 'live month-to-date',
                  ),
                  ReportMetric(
                    label: 'Top category share',
                    value: topCategory == null
                        ? '—'
                        : '${(topShare * 100).toStringAsFixed(1)}%',
                    tone: ReportTone.warning,
                    caption: topCategory == null
                        ? 'no categories yet'
                        : _categoryName(topCategory),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Spending by category',
                subtitle: 'Share of period spend · highest first',
              ),
              const SizedBox(height: 10),
              if (categories.isEmpty)
                const ReportEmptyCard(
                  text: 'No recorded expenses in this period yet.',
                  icon: Icons.receipt_long_outlined,
                )
              else ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        for (var i = 0; i < displayCategories.length; i++) ...[
                          if (i > 0) const SizedBox(height: 14),
                          _CategoryBar(
                            row: displayCategories[i],
                            name: _categoryName(displayCategories[i]),
                            total: categoryTotal,
                            colors: colors,
                            highlight: i == 0,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (categories.length > displayCategories.length ||
                    _showAllCategories) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton.icon(
                      onPressed: () => setState(
                        () => _showAllCategories = !_showAllCategories,
                      ),
                      icon: Icon(
                        _showAllCategories
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                      ),
                      label: Text(
                        _showAllCategories
                            ? 'Show fewer categories'
                            : 'Show all ${categories.length} categories',
                      ),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 24),
              const SectionHeader(
                'Expense register',
                subtitle: 'Newest first · every entry is auditable',
              ),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                const ReportEmptyCard(
                  text: 'No expense entries in this period.',
                  icon: Icons.receipt_outlined,
                )
              else ...[
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < displayRows.length; i++) ...[
                        if (i > 0) const Divider(height: 1, indent: 68),
                        _ExpenseTile(
                          row: displayRows[i],
                          category: _categoryName(displayRows[i]),
                          recordedBy: _recordedBy(displayRows[i]),
                          onTap: () => _openExpense(displayRows[i]),
                        ),
                      ],
                    ],
                  ),
                ),
                if (rows.length > displayRows.length || _showAllRows) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton.icon(
                      onPressed: () =>
                          setState(() => _showAllRows = !_showAllRows),
                      icon: Icon(
                        _showAllRows
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                      ),
                      label: Text(
                        _showAllRows
                            ? 'Show fewer entries'
                            : 'Show all ${rows.length} entries',
                      ),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 12),
              const ReportNoteCard(
                text:
                    "This month's figure is live for the current calendar "
                    'month regardless of the selected period.',
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _shortName(String value) =>
      value.length <= 14 ? value : '${value.substring(0, 12)}…';
}

class _CategoryBar extends StatelessWidget {
  const _CategoryBar({
    required this.row,
    required this.name,
    required this.total,
    required this.colors,
    required this.highlight,
  });

  final Map<String, dynamic> row;
  final String name;
  final num total;
  final JadeColors colors;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final amount = pickAmount(row, ['total']) ?? 0;
    final count = pickAmount(row, ['count'])?.toInt() ?? 0;
    final share = total > 0 ? (amount / total).clamp(0.02, 1.0) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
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
              '$count entr${count == 1 ? 'y' : 'ies'} · ${money(amount)}',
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
          fraction: share.toDouble(),
          color: highlight ? JadeTheme.gold : colors.primary,
          backgroundColor: colors.surfaceAlt,
        ),
      ],
    );
  }
}

class _ExpenseTile extends StatelessWidget {
  const _ExpenseTile({
    required this.row,
    required this.category,
    required this.recordedBy,
    this.onTap,
  });

  final Map<String, dynamic> row;
  final String category;
  final String recordedBy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final description = pickString(row, ['description']);
    final vendor = pickString(row, ['vendor']);
    final reference = pickString(row, ['referenceNumber']);
    final amount = pickAmount(row, ['amountPesewas']) ?? 0;
    final date = dayLabel(row['expenseDate'] ?? row['date']);
    final approved = row['approvedById'] != null;
    final details = <String>[
      date,
      category,
      if (vendor != null && vendor.isNotEmpty) vendor,
    ];
    final meta = <String>[
      if (recordedBy.isNotEmpty) recordedBy,
      if (reference != null && reference.isNotEmpty) 'Ref $reference',
    ];
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: const JadeIconBox(
        Icons.receipt_long_outlined,
        size: 40,
        color: JadeTheme.jadeDeep,
        background: JadeTheme.goldSoft,
      ),
      title: Text(
        (description != null && description.isNotEmpty)
            ? description
            : category,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 2),
          Text(
            details.join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: colors.muted),
          ),
          if (meta.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                meta.join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: colors.muted),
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
            money(amount),
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14.5,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
          const SizedBox(height: 3),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                approved
                    ? Icons.verified_rounded
                    : Icons.hourglass_bottom_rounded,
                size: 12,
                color: approved ? colors.primary : colors.warning,
              ),
              const SizedBox(width: 3),
              Text(
                approved ? 'Approved' : 'Unapproved',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: approved ? colors.primary : colors.warning,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
