import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'report_data.dart';
import 'report_export.dart';
import 'report_widgets.dart';

/// End-of-day reconciliation report for the active branch (`GET /eod`).
/// The API keeps EOD records per branch, so this report never widens scope.
class EodReportPage extends StatefulWidget {
  const EodReportPage({super.key, required this.session, this.initialRange});

  final SessionController session;
  final JadeDateRange? initialRange;

  @override
  State<EodReportPage> createState() => _EodReportPageState();
}

class _EodReportPageState extends State<EodReportPage> {
  late JadeDateRange _period;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _records = const [];

  @override
  void initState() {
    super.initState();
    _period = reportInitialRange(widget.initialRange);
    _load();
  }

  String get _scopeTitle => widget.session.activeStoreName ?? 'Active branch';

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await fetchPagedRows(widget.session.api, 'eod', const {});
      if (!mounted) return;
      setState(() {
        _records = rows;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
          _records = const [];
        });
      }
    }
  }

  List<Map<String, dynamic>> get _filtered {
    final range = reportRange(_period);
    final rows = _records
        .where((row) => withinPeriod(row['businessDate'], range.from, range.to))
        .toList();
    rows.sort(
      (a, b) =>
          '${b['businessDate'] ?? ''}'.compareTo('${a['businessDate'] ?? ''}'),
    );
    return rows;
  }

  static String _status(Map<String, dynamic> row) =>
      '${row['status'] ?? 'in_progress'}'.toLowerCase();

  static bool _isOpen(Map<String, dynamic> row) =>
      _status(row) == 'in_progress';

  static num _cashVariance(Map<String, dynamic> row) =>
      pickAmount(row, ['cashVariance']) ?? 0;

  static num _momoVariance(Map<String, dynamic> row) =>
      pickAmount(row, ['momoVariance']) ?? 0;

  static num? _terminalVariance(Map<String, dynamic> row) =>
      pickAmount(row, ['terminalVariance']);

  static ReportCell _terminalCell(Map<String, dynamic> row) {
    final variance = _terminalVariance(row);
    if (variance == null) return const ReportCell.text('—');
    return ReportCell.money(
      variance,
      tone: variance == 0
          ? ReportTone.neutral
          : (variance < 0 ? ReportTone.danger : ReportTone.warning),
    );
  }

  static bool _hasVariance(Map<String, dynamic> row) {
    if (_isOpen(row)) return false;
    final status = _status(row);
    if (status == 'discrepancy' || status == 'rejected') return true;
    return _cashVariance(row) != 0 ||
        _momoVariance(row) != 0 ||
        (_terminalVariance(row) ?? 0) != 0;
  }

  static String _briefName(dynamic brief) {
    if (brief is Map) {
      final first = '${brief['firstName'] ?? ''}'.trim();
      final last = '${brief['lastName'] ?? ''}'.trim();
      return '$first $last'.trim();
    }
    return '';
  }

  static String _closedBy(Map<String, dynamic> row) {
    final closed = _briefName(row['closedBy']);
    if (closed.isNotEmpty) return closed;
    final initiated = _briefName(row['initiatedBy']);
    return initiated.isEmpty ? '—' : initiated;
  }

  static String _approvedBy(Map<String, dynamic> row) {
    final approved = _briefName(row['approvedBy']);
    return approved.isEmpty ? '—' : approved;
  }

  static num _sum(List<Map<String, dynamic>> rows, String key) =>
      rows.fold<num>(0, (sum, row) => sum + (pickAmount(row, [key]) ?? 0));

  Future<void> _openExport() =>
      showReportExportSheet(context, buildDocument: _buildDocument);

  ReportDocument _buildDocument() {
    final rows = [..._filtered]
      ..sort(
        (a, b) => '${a['businessDate'] ?? ''}'.compareTo(
          '${b['businessDate'] ?? ''}',
        ),
      );
    final systemTotal = _sum(rows, 'systemTotal');
    final cashTotal = _sum(rows, 'systemCashTotal');
    final momoTotal = _sum(rows, 'systemMomoTotal');
    final cardTotal = _sum(rows, 'systemCardTotal');
    final salesCount = _sum(rows, 'systemSaleCount');
    final refunds = _sum(rows, 'systemRefundTotal');
    final expenses = _sum(rows, 'systemExpenseTotal');
    final cashVar = _sum(rows, 'cashVariance');
    final momoVar = _sum(rows, 'momoVariance');
    final terminalRows = rows
        .where((row) => _terminalVariance(row) != null)
        .toList();
    final terminalVar = terminalRows.fold<num>(
      0,
      (sum, row) => sum + (_terminalVariance(row) ?? 0),
    );
    final completed = rows.where((row) => _status(row) == 'completed').length;
    final pending = rows
        .where((row) => _status(row) == 'pending_approval')
        .length;
    final flagged = rows.where(_hasVariance).length;
    final unreconciledTerminal = rows
        .where((row) => !_isOpen(row) && _terminalVariance(row) == null)
        .length;

    final kpis = <ReportKpi>[
      ReportKpi(
        label: 'Days on report',
        cell: ReportCell.integer(rows.length),
        caption: _period.label,
      ),
      ReportKpi(
        label: 'System sales total',
        cell: ReportCell.money(systemTotal),
        caption: '${salesCount.round()} sales · ${money(cashTotal)} cash',
      ),
      ReportKpi(
        label: 'Completed days',
        cell: ReportCell.integer(completed),
        caption: '$pending pending manager approval',
      ),
      ReportKpi(
        label: 'Flagged days',
        cell: ReportCell.integer(flagged),
        caption: 'rejected, discrepancy or a non-zero variance',
      ),
      ReportKpi(
        label: 'Cash variance',
        cell: ReportCell.money(cashVar),
        caption: 'counted cash − expected cash',
      ),
      ReportKpi(
        label: 'MoMo variance',
        cell: ReportCell.money(momoVar),
        caption: 'confirmed MoMo − expected MoMo',
      ),
      ReportKpi(
        label: 'Terminal variance',
        cell: ReportCell.money(terminalVar),
        caption:
            '${terminalRows.length} day${terminalRows.length == 1 ? '' : 's'} reconciled'
            '${unreconciledTerminal > 0 ? ' · $unreconciledTerminal without a terminal figure' : ''}',
      ),
      ReportKpi(
        label: 'Refunds & expenses',
        cell: ReportCell.money(refunds + expenses),
        caption: 'refunds ${money(refunds)} · expenses ${money(expenses)}',
      ),
    ];

    final notesRows = rows
        .where(
          (row) => (pickString(row, ['varianceNotes']) ?? '').trim().isNotEmpty,
        )
        .toList();

    final tables = <ReportTable>[
      ReportTable(
        title: 'Daily reconciliation',
        description:
            'System totals, counted figures and variances for every recorded '
            'business day in the window.',
        headers: const [
          'Date',
          'Status',
          'System total (GH₵)',
          'Cash (GH₵)',
          'MoMo (GH₵)',
          'Card (GH₵)',
          'Sales',
          'Refunds (GH₵)',
          'Expenses (GH₵)',
          'Cash variance (GH₵)',
          'MoMo variance (GH₵)',
          'Terminal variance (GH₵)',
          'Closed by',
          'Approved by',
        ],
        rows: [
          for (final row in rows)
            [
              ReportCell.date(row['businessDate']),
              ReportCell.text(_status(row).replaceAll('_', ' ')),
              ReportCell.money(pickAmount(row, ['systemTotal']) ?? 0),
              ReportCell.money(pickAmount(row, ['systemCashTotal']) ?? 0),
              ReportCell.money(pickAmount(row, ['systemMomoTotal']) ?? 0),
              ReportCell.money(pickAmount(row, ['systemCardTotal']) ?? 0),
              ReportCell.integer(pickAmount(row, ['systemSaleCount']) ?? 0),
              ReportCell.money(pickAmount(row, ['systemRefundTotal']) ?? 0),
              ReportCell.money(pickAmount(row, ['systemExpenseTotal']) ?? 0),
              ReportCell.money(
                _cashVariance(row),
                tone: _isOpen(row) || _cashVariance(row) == 0
                    ? ReportTone.neutral
                    : (_cashVariance(row) < 0
                          ? ReportTone.danger
                          : ReportTone.warning),
              ),
              ReportCell.money(
                _momoVariance(row),
                tone: _isOpen(row) || _momoVariance(row) == 0
                    ? ReportTone.neutral
                    : (_momoVariance(row) < 0
                          ? ReportTone.danger
                          : ReportTone.warning),
              ),
              _terminalCell(row),
              ReportCell.text(_closedBy(row)),
              ReportCell.text(_approvedBy(row)),
            ],
        ],
        totals: [
          const ReportCell.text('Total'),
          const ReportCell.text(''),
          ReportCell.money(systemTotal),
          ReportCell.money(cashTotal),
          ReportCell.money(momoTotal),
          ReportCell.money(cardTotal),
          ReportCell.integer(salesCount),
          ReportCell.money(refunds),
          ReportCell.money(expenses),
          ReportCell.money(cashVar),
          ReportCell.money(momoVar),
          ReportCell.money(terminalVar),
          const ReportCell.text(''),
          const ReportCell.text(''),
        ],
      ),
      if (notesRows.isNotEmpty)
        ReportTable(
          title: 'Variance notes',
          description: 'Explanations recorded when a day was closed.',
          headers: const ['Date', 'Status', 'Closed by', 'Variance notes'],
          rows: [
            for (final row in notesRows)
              [
                ReportCell.date(row['businessDate']),
                ReportCell.text(_status(row).replaceAll('_', ' ')),
                ReportCell.text(_closedBy(row)),
                ReportCell.text(pickString(row, ['varianceNotes']) ?? ''),
              ],
          ],
        ),
    ];

    return ReportDocument(
      title: 'End-of-day reconciliation report',
      subtitle: 'Daily cash, MoMo and card reconciliation with sign-off',
      periodLabel: _period.label,
      scopeLabel: _scopeTitle,
      generatedAt: DateTime.now(),
      kpis: kpis,
      tables: tables,
      notes: const [
        'System totals come from completed POS sales for the business day; split tenders are counted under their cash, MoMo or card component.',
        'Cash variance = physical cash count − expected cash (system cash + opening float − cash refunds − cash expenses).',
        'MoMo variance = confirmed MoMo − expected MoMo; terminal variance = bank terminal settlement − system card total.',
        'Terminal variance is blank (—) when the day was closed without a terminal settlement figure.',
        'End-of-day records are stored per branch, so this report covers the active branch only.',
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final rows = _filtered;
    final exportEnabled = !_loading && _error == null;
    final systemTotal = _sum(rows, 'systemTotal');
    final salesCount = _sum(rows, 'systemSaleCount');
    final cashVar = _sum(rows, 'cashVariance');
    final momoVar = _sum(rows, 'momoVariance');
    final terminalRows = rows
        .where((row) => _terminalVariance(row) != null)
        .toList();
    final terminalVar = terminalRows.fold<num>(
      0,
      (sum, row) => sum + (_terminalVariance(row) ?? 0),
    );
    final completed = rows.where((row) => _status(row) == 'completed').length;
    final pending = rows
        .where((row) => _status(row) == 'pending_approval')
        .length;
    final flagged = rows.where(_hasVariance).length;
    final openDays = rows.where(_isOpen).length;
    final unreconciledTerminal = rows
        .where((row) => !_isOpen(row) && _terminalVariance(row) == null)
        .length;

    ReportTone varianceTone(num value) => value == 0
        ? ReportTone.positive
        : (value < 0 ? ReportTone.danger : ReportTone.warning);

    return Scaffold(
      appBar: AppBar(
        title: const Text('End of day'),
        actions: [
          IconButton(
            tooltip: 'Export & share report',
            onPressed: exportEnabled ? _openExport : null,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: 'Refresh end-of-day records',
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
              eyebrow: 'END-OF-DAY REPORT',
              title: 'Every day closed, counted and signed off.',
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
                eyebrow: 'SYSTEM SALES · ${_period.label}',
                amountPesewas: systemTotal,
                caption:
                    '${rows.length} day${rows.length == 1 ? '' : 's'} on report · '
                    '${salesCount.round()} sale${salesCount == 1 ? '' : 's'}',
                stats: [
                  ReportHeroStat(
                    label: 'Cash variance',
                    amountPesewas: cashVar,
                    tone: varianceTone(cashVar),
                  ),
                  ReportHeroStat(
                    label: 'MoMo variance',
                    amountPesewas: momoVar,
                    tone: varianceTone(momoVar),
                  ),
                  ReportHeroStat(
                    label: 'Flagged days',
                    value: '$flagged',
                    tone: flagged == 0
                        ? ReportTone.positive
                        : ReportTone.warning,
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
                    label: 'Completed',
                    value: '$completed',
                    tone: ReportTone.positive,
                    caption: 'closed & approved',
                  ),
                  ReportMetric(
                    label: 'Pending approval',
                    value: '$pending',
                    tone: pending > 0 ? ReportTone.warning : ReportTone.neutral,
                    caption: 'waiting for a manager',
                  ),
                  ReportMetric(
                    label: 'Flagged',
                    value: '$flagged',
                    tone: flagged > 0 ? ReportTone.danger : ReportTone.neutral,
                    caption: openDays > 0
                        ? '$openDays still open'
                        : 'variances or rejections',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              JadeMetricRow(
                children: [
                  ReportMetric(
                    label: 'Cash variance',
                    amountPesewas: cashVar,
                    tone: varianceTone(cashVar),
                    caption: 'counted − expected',
                  ),
                  ReportMetric(
                    label: 'MoMo variance',
                    amountPesewas: momoVar,
                    tone: varianceTone(momoVar),
                    caption: 'confirmed − expected',
                  ),
                  ReportMetric(
                    label: 'Terminal variance',
                    value: terminalRows.isEmpty ? '—' : money(terminalVar),
                    tone: terminalRows.isEmpty
                        ? ReportTone.neutral
                        : varianceTone(terminalVar),
                    caption: unreconciledTerminal > 0
                        ? '$unreconciledTerminal day${unreconciledTerminal == 1 ? '' : 's'} without a figure'
                        : '${terminalRows.length} reconciled',
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Daily reconciliation',
                subtitle:
                    'Newest business day first · tap refresh for live records',
              ),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                const ReportEmptyCard(
                  text: 'No end-of-day records in this period yet.',
                  icon: Icons.fact_check_outlined,
                )
              else
                for (final row in rows) ...[
                  _EodCard(row: row, colors: colors),
                  const SizedBox(height: 10),
                ],
              const SizedBox(height: 8),
              const ReportNoteCard(
                text:
                    'End-of-day records are kept per branch — switch branches '
                    'to report another store. Cash variance compares counted '
                    'cash with expected cash (system cash + opening float − '
                    'cash refunds − cash expenses).',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EodCard extends StatelessWidget {
  const _EodCard({required this.row, required this.colors});

  final Map<String, dynamic> row;
  final JadeColors colors;

  @override
  Widget build(BuildContext context) {
    final status = '${row['status'] ?? 'in_progress'}'.toLowerCase();
    final open = status == 'in_progress';
    final flagged = _EodReportPageState._hasVariance(row);
    final total = pickAmount(row, ['systemTotal']) ?? 0;
    final cash = pickAmount(row, ['systemCashTotal']) ?? 0;
    final momo = pickAmount(row, ['systemMomoTotal']) ?? 0;
    final card = pickAmount(row, ['systemCardTotal']) ?? 0;
    final sales = pickAmount(row, ['systemSaleCount'])?.toInt() ?? 0;
    final refunds = pickAmount(row, ['systemRefundTotal']) ?? 0;
    final expenses = pickAmount(row, ['systemExpenseTotal']) ?? 0;
    final cashVar = _EodReportPageState._cashVariance(row);
    final momoVar = _EodReportPageState._momoVariance(row);
    final terminalVar = _EodReportPageState._terminalVariance(row);
    final notes = pickString(row, ['varianceNotes']);
    final closedBy = _EodReportPageState._briefName(row['closedBy']);
    final initiatedBy = _EodReportPageState._briefName(row['initiatedBy']);
    final approvedBy = _EodReportPageState._briefName(row['approvedBy']);
    final staffLine = <String>[
      if (initiatedBy.isNotEmpty) 'Opened $initiatedBy',
      if (closedBy.isNotEmpty) 'Closed $closedBy',
      if (approvedBy.isNotEmpty) 'Approved $approvedBy',
    ];
    final closedAt = row['closedAt'];
    final approvedAt = row['approvedAt'];

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dayLabel(row['businessDate']),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$sales sale${sales == 1 ? '' : 's'} · ${money(total)} system total',
                        style: TextStyle(fontSize: 12.5, color: colors.muted),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    StatusChip(status: status, compact: true),
                    if (flagged) ...[
                      const SizedBox(height: 5),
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
                          'VARIANCE',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                            color: colors.danger,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _MoneyPill(
                    label: 'Cash',
                    amount: cash,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MoneyPill(
                    label: 'MoMo',
                    amount: momo,
                    color: JadeTheme.gold,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MoneyPill(
                    label: 'Card',
                    amount: card,
                    color: const Color(0xFF1A56DB),
                  ),
                ),
              ],
            ),
            if (!open) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _VarianceCell(
                      label: 'Cash var.',
                      amount: cashVar,
                      colors: colors,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _VarianceCell(
                      label: 'MoMo var.',
                      amount: momoVar,
                      colors: colors,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _VarianceCell(
                      label: 'Terminal var.',
                      amount: terminalVar,
                      colors: colors,
                    ),
                  ),
                ],
              ),
            ],
            if (refunds > 0 || expenses > 0) ...[
              const SizedBox(height: 10),
              Text(
                'Refunds ${money(refunds)} · Expenses ${money(expenses)}'
                ' · Float ${money(pickAmount(row, ['openingFloat']) ?? 0)}',
                style: TextStyle(fontSize: 12, color: colors.muted),
              ),
            ],
            if (staffLine.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.badge_outlined, size: 14, color: colors.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      staffLine.join(' · '),
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  ),
                ],
              ),
            ],
            if (closedAt != null || approvedAt != null) ...[
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.schedule_rounded, size: 14, color: colors.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      [
                        if (closedAt != null)
                          'Closed ${dateTimeLabel('$closedAt')}',
                        if (approvedAt != null)
                          'Approved ${dateTimeLabel('$approvedAt')}',
                      ].join(' · '),
                      style: TextStyle(fontSize: 12, color: colors.muted),
                    ),
                  ),
                ],
              ),
            ],
            if (open) ...[
              const SizedBox(height: 8),
              _NoteLine(
                text: 'Day still open — physical counts are not submitted yet.',
                colors: colors,
              ),
            ],
            if (notes != null && notes.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceAlt,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.line),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.sticky_note_2_outlined,
                      size: 15,
                      color: colors.muted,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        notes.trim(),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.text,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Tiny warning-coloured line inside an EOD card.
class _NoteLine extends StatelessWidget {
  const _NoteLine({required this.text, required this.colors});

  final String text;
  final JadeColors colors;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded, size: 14, color: colors.warning),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 12, color: colors.warning),
          ),
        ),
      ],
    );
  }
}

class _MoneyPill extends StatelessWidget {
  const _MoneyPill({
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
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

class _VarianceCell extends StatelessWidget {
  const _VarianceCell({
    required this.label,
    required this.amount,
    required this.colors,
  });

  final String label;
  final num? amount;
  final JadeColors colors;

  @override
  Widget build(BuildContext context) {
    final value = amount;
    final color = value == null || value == 0
        ? colors.primaryStrong
        : (value < 0 ? colors.danger : colors.warning);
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
            value == null ? '—' : money(value),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}
