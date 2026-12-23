import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/money_text.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../management/detail_sheets.dart';
import '../../core/line_chart.dart';
import '../approvals/approvals_repository.dart';

class FinanceWorkspace extends StatelessWidget {
  const FinanceWorkspace({super.key, required this.session});

  final SessionController session;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Finance & payments'),
          bottom: TabBar(
            labelColor: colors.primary,
            indicatorColor: colors.primary,
            dividerColor: Colors.transparent,
            tabs: const [
              Tab(
                icon: Icon(Icons.account_balance_wallet_outlined, size: 18),
                text: 'Financing',
              ),
              Tab(
                icon: Icon(Icons.menu_book_outlined, size: 18),
                text: 'Accounting',
              ),
              Tab(
                icon: Icon(Icons.payments_outlined, size: 18),
                text: 'Payments',
              ),
            ],
          ),
        ),
        body: Column(
          children: [
            OfflineBanner(api: session.api),
            Expanded(
              child: TabBarView(
                children: [
                  FinancingTab(session: session),
                  AccountingTab(session: session),
                  PaymentsTab(session: session),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FinancingTab extends StatefulWidget {
  const FinancingTab({super.key, required this.session});
  final SessionController session;

  @override
  State<FinancingTab> createState() => _FinancingTabState();
}

class _FinancingTabState extends State<FinancingTab>
    with AutomaticKeepAliveClientMixin {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _kpis = const {};
  List<ApprovalItem> _requests = const [];
  bool _requestsIncomplete = false;

  @override
  bool get wantKeepAlive => true;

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
      final results = await Future.wait<dynamic>([
        widget.session.api.get('dashboard/kpis'),
        ApprovalsRepository(widget.session.api).loadPendingResult(),
      ]);
      if (!mounted) return;
      final approvals = results[1] as ApprovalsResult;
      setState(() {
        _kpis = results[0] is Map
            ? Map<String, dynamic>.from(results[0] as Map)
            : const {};
        _requests = approvals.items
            .where((item) => item.kind == ApprovalKind.authorization)
            .toList();
        _requestsIncomplete = approvals.incomplete;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = context.jadeColors;
    final finance = _kpis['finance'] is Map
        ? Map<String, dynamic>.from(_kpis['finance'] as Map)
        : const <String, dynamic>{};
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ResponsiveLayout.listPadding(context),
        children: [
          const PageIntro(
            eyebrow: 'FINANCING',
            title: 'Money owed, requested and moving.',
            subtitle: 'Supplier commitments and payment authorisations from the live branch ledger.',
          ),
          const SizedBox(height: 18),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_error != null)
            InlineError(message: _error!, onRetry: _load)
          else ...[
            JadeMetricRow(
              children: [
                _FinanceMetric(
                  label: 'Accounts payable',
                  amountPesewas: finance['accountsPayablePesewas'] ?? 0,
                  caption:
                      '${finance['overduePayablesCount'] ?? 0} overdue balances',
                  color: colors.warning,
                ),
                _FinanceMetric(
                  label: 'Payment requests',
                  value: _requestsIncomplete
                      ? '${_requests.length}+'
                      : '${_requests.length}',
                  caption: _requestsIncomplete
                      ? 'queues not fully read'
                      : 'awaiting owner or manager action',
                ),
              ],
            ),
            const SizedBox(height: 24),
            const SectionHeader(
              'Payment authorisation queue',
              subtitle: 'Approve or reject from the Approvals tab — every action is audited',
            ),
            const SizedBox(height: 10),
            if (_requestsIncomplete)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InlineWarning(
                  title: 'Payment requests not fully checked',
                  message: _requests.isEmpty
                      ? 'Offline or the server did not answer — this queue could not be read, so it is not confirmed empty.'
                      : 'Offline or the server did not answer — some requests may be missing from the list below.',
                ),
              ),
            if (_requests.isEmpty && !_requestsIncomplete)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Text(
                    'No payment authorisations are waiting.',
                    style: TextStyle(color: colors.muted),
                  ),
                ),
              )
            else if (_requests.isEmpty)
              const SizedBox.shrink()
            else
              for (final item in _requests)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    onTap: () => _openFinanceDetail(
                      context,
                      title: item.title,
                      amountPesewas: item.amountPesewas,
                      subtitle: item.subtitle,
                      icon: Icons.payments_outlined,
                      fields: {
                        'kind': '${item.kind}'.split('.').last,
                        'reference': item.id,
                        'status': item.status ?? 'pending',
                        'raised': item.createdAt ?? '',
                        'summary': item.subtitle,
                      },
                    ),
                    leading: const JadeIconBox(
                      Icons.payments_outlined,
                      size: 40,
                    ),
                    title: Text(
                      item.title,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(item.subtitle),
                    trailing: Text(
                      money(item.amountPesewas ?? 0),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontFeatures: JadeTheme.tabularFigures,
                      ),
                    ),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

class AccountingTab extends StatefulWidget {
  const AccountingTab({super.key, required this.session});
  final SessionController session;

  @override
  State<AccountingTab> createState() => _AccountingTabState();
}

class _AccountingTabState extends State<AccountingTab>
    with AutomaticKeepAliveClientMixin {
  /// Same rule as reporting: every accounting call needs a bounded window, so
  /// the bar offers no "all time" preset and the tab opens on 30 days.
  static const _periodPresets = [
    JadePeriodPreset.today,
    JadePeriodPreset.last7,
    JadePeriodPreset.last30,
    JadePeriodPreset.thisMonth,
  ];

  bool _loading = true;
  String? _error;
  JadeDateRange _range = JadeDateRange.forPreset(JadePeriodPreset.last30);
  Map<String, dynamic> _pl = const {};
  Map<String, dynamic> _tax = const {};
  List<Map<String, dynamic>> _cashFlow = const [];
  List<Map<String, dynamic>> _ledger = const [];

  // Ledger pagination
  static const _ledgerPageSize = 15;
  int _ledgerPage = 1;
  int _ledgerTotalPages = 1;
  int _ledgerTotal = 0;
  bool _loadingMoreLedger = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Never empty: if a caller somehow clears the range, the books fall back to
  /// the 30-day window they have always shown instead of querying everything.
  JadeDateRange get _activeRange => _range.from == null
      ? JadeDateRange.forPreset(JadePeriodPreset.last30)
      : _range;

  Map<String, String> get _period => _activeRange.query;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        widget.session.api.get(
          'accounting/pl',
          query: {'period': 'daily', ..._period},
        ),
        widget.session.api.get('accounting/cash-flow', query: _period),
        widget.session.api.get('accounting/tax', query: _period),
        widget.session.api.get(
          'accounting/ledger',
          query: {'page': 1, 'limit': _ledgerPageSize, ..._period},
        ),
      ]);
      if (!mounted) return;
      final ledgerRaw = results[3];
      final ledgerRows = ledgerRaw is Map ? ledgerRaw['data'] : ledgerRaw;
      final ledgerMeta = ledgerRaw is Map && ledgerRaw['meta'] is Map
          ? Map<String, dynamic>.from(ledgerRaw['meta'] as Map)
          : const <String, dynamic>{};
      setState(() {
        _pl = results[0] is Map
            ? Map<String, dynamic>.from(results[0] as Map)
            : const {};
        _cashFlow = results[1] is List
            ? (results[1] as List)
                  .whereType<Map>()
                  .map((r) => Map<String, dynamic>.from(r))
                  .toList()
            : const [];
        _tax = results[2] is Map
            ? Map<String, dynamic>.from(results[2] as Map)
            : const {};
        _ledger = ledgerRows is List
            ? ledgerRows
                  .whereType<Map>()
                  .map((r) => Map<String, dynamic>.from(r))
                  .toList()
            : const [];
        _ledgerPage = (ledgerMeta['page'] as num?)?.toInt() ?? 1;
        _ledgerTotalPages = (ledgerMeta['totalPages'] as num?)?.toInt() ?? 1;
        _ledgerTotal = (ledgerMeta['total'] as num?)?.toInt() ?? _ledger.length;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = context.jadeColors;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ResponsiveLayout.listPadding(context),
        children: [
          PageIntro(
            eyebrow: 'ACCOUNTING · ${_activeRange.label.toUpperCase()}',
            title: 'The books behind the till.',
            subtitle:
                'Revenue, margins, tax, cash flow and manual journal entries.',
            trailing: IconButton.filledTonal(
              onPressed: () => _journalSheet(context),
              icon: const Icon(Icons.add),
              tooltip: 'Manual journal',
            ),
          ),
          const SizedBox(height: 14),
          JadePeriodBar(
            value: _activeRange,
            presets: _periodPresets,
            onChanged: (range) {
              setState(() => _range = range);
              _load();
            },
          ),
          const SizedBox(height: 18),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_error != null)
            InlineError(message: _error!, onRetry: _load)
          else ...[
            JadeMetricRow(
              children: [
                _FinanceMetric(
                  label: 'Revenue',
                  amountPesewas: _pl['revenuePesewas'] ?? 0,
                  caption: 'gross sales before refunds',
                ),
                _FinanceMetric(
                  label: 'Net profit',
                  amountPesewas: _pl['netProfitPesewas'] ?? 0,
                  caption: 'after COGS and expenses',
                  color: (_pl['netProfitPesewas'] as num? ?? 0) < 0
                      ? colors.danger
                      : colors.primary,
                ),
              ],
            ),
            const SizedBox(height: 12),
            JadeMetricRow(
              children: [
                _FinanceMetric(
                  label: 'Gross margin',
                  amountPesewas: _pl['grossProfitPesewas'] ?? 0,
                  caption: 'after cost of goods',
                ),
                _FinanceMetric(
                  label: 'Taxes collected',
                  amountPesewas: _tax['combinedTaxPesewas'] ?? 0,
                  caption: '${_tax['note'] ?? 'Ghana tax summary'}',
                  color: colors.warning,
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
                    final dense = denseDaily(
                      _cashFlow,
                      keys: const ['inflow', 'outflow'],
                      from: _activeRange.from,
                      to: _activeRange.to,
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
              'Recent ledger entries',
              subtitle: 'Auditable debit and credit movements',
            ),
            const SizedBox(height: 10),
            if (_ledger.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'No ledger entries in this period.',
                    style: TextStyle(color: colors.muted),
                  ),
                ),
              )
            else ...[
              for (final row in _ledger)
                Card(
                  margin: const EdgeInsets.only(bottom: 9),
                  child: ListTile(
                    onTap: () => _openFinanceDetail(
                      context,
                      title:
                          '${row['description'] ?? row['category'] ?? 'Ledger entry'}',
                      amountPesewas: row['amountPesewas'],
                      subtitle:
                          '${row['entryType'] ?? ''} · ${row['category'] ?? ''}',
                      icon: row['entryType'] == 'credit'
                          ? Icons.south_west_rounded
                          : Icons.north_east_rounded,
                      fields: row,
                    ),
                    leading: JadeIconBox(
                      row['entryType'] == 'credit'
                          ? Icons.south_west_rounded
                          : Icons.north_east_rounded,
                      size: 38,
                      color: row['entryType'] == 'credit'
                          ? colors.primary
                          : colors.warning,
                    ),
                    title: Text(
                      '${row['description'] ?? row['category'] ?? 'Ledger entry'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${row['entryType'] ?? ''} · ${row['category'] ?? ''}',
                    ),
                    trailing: Text(
                      money(row['amountPesewas'] ?? 0),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontFeatures: JadeTheme.tabularFigures,
                      ),
                    ),
                  ),
                ),
              if (_ledgerPage < _ledgerTotalPages)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: OutlinedButton(
                    onPressed: _loadingMoreLedger ? null : _loadMoreLedger,
                    child: _loadingMoreLedger
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            'Load more  ·  '
                            '${_ledger.length} of $_ledgerTotal entries',
                          ),
                  ),
                )
              else if (_ledgerTotalPages > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Center(
                    child: Text(
                      'All $_ledgerTotal entries loaded',
                      style: TextStyle(fontSize: 13, color: colors.muted),
                    ),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _loadMoreLedger() async {
    if (_loadingMoreLedger || _ledgerPage >= _ledgerTotalPages) return;
    setState(() => _loadingMoreLedger = true);
    try {
      final raw = await widget.session.api.get(
        'accounting/ledger',
        query: {'page': _ledgerPage + 1, 'limit': _ledgerPageSize, ..._period},
      );
      if (!mounted) return;
      final rows = raw is Map ? raw['data'] : raw;
      final meta = raw is Map && raw['meta'] is Map
          ? Map<String, dynamic>.from(raw['meta'] as Map)
          : const <String, dynamic>{};
      setState(() {
        _ledger = [
          ..._ledger,
          if (rows is List)
            ...rows.whereType<Map>().map((r) => Map<String, dynamic>.from(r)),
        ];
        _ledgerPage = (meta['page'] as num?)?.toInt() ?? (_ledgerPage + 1);
        _ledgerTotalPages =
            (meta['totalPages'] as num?)?.toInt() ?? _ledgerTotalPages;
        _ledgerTotal = (meta['total'] as num?)?.toInt() ?? _ledgerTotal;
      });
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _loadingMoreLedger = false);
    }
  }

  Future<void> _journalSheet(BuildContext context) async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => JournalEntrySheet(session: widget.session),
    );
    if (created == true) _load();
  }
}

class JournalEntrySheet extends StatefulWidget {
  const JournalEntrySheet({super.key, required this.session});
  final SessionController session;

  @override
  State<JournalEntrySheet> createState() => _JournalEntrySheetState();
}

class _JournalEntrySheetState extends State<JournalEntrySheet> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _description = TextEditingController();
  final _reference = TextEditingController();
  String _entryType = 'debit';
  String _category = 'expense';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final journalBody = <String, dynamic>{
        'entryType': _entryType,
        'category': _category,
        'amountPesewas': (double.parse(_amount.text) * 100).round(),
        'description': _description.text.trim(),
        if (_reference.text.trim().isNotEmpty)
          'reference': _reference.text.trim(),
      };
      final result = await widget.session.api.postWithDraft(
        'accounting/ledger',
        body: journalBody,
        kind: 'Journal entry — ${_description.text.trim()}',
      );
      if (!mounted) return;
      if (result == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Offline — journal entry saved as draft.'),
          ),
        );
      }
      Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Manual journal entry',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Use this only for genuine accounting corrections. It is written to the audit ledger.',
                    style: TextStyle(color: colors.muted),
                  ),
                  const SizedBox(height: 20),
                  if (_error != null) ...[
                    InlineError(message: _error!),
                    const SizedBox(height: 14),
                  ],
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'debit', label: Text('Debit / out')),
                      ButtonSegment(
                        value: 'credit',
                        label: Text('Credit / in'),
                      ),
                    ],
                    selected: {_entryType},
                    onSelectionChanged: (value) =>
                        setState(() => _entryType = value.first),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: _category,
                    decoration: const InputDecoration(
                      labelText: 'Ledger category',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'expense',
                        child: Text('Expense'),
                      ),
                      DropdownMenuItem(
                        value: 'revenue',
                        child: Text('Revenue'),
                      ),
                      DropdownMenuItem(value: 'tax', child: Text('Tax')),
                      DropdownMenuItem(value: 'refund', child: Text('Refund')),
                      DropdownMenuItem(
                        value: 'opening balance',
                        child: Text('Opening balance'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _category = value ?? 'expense'),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.next,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                    ],
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    decoration: const InputDecoration(
                      labelText: 'Amount (GH₵)',
                    ),
                    validator: (value) =>
                        double.tryParse(value ?? '') == null ||
                            double.parse(value!) <= 0
                        ? 'Enter a positive amount'
                        : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _description,
                    textInputAction: TextInputAction.next,
                    textCapitalization: TextCapitalization.sentences,
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    decoration: const InputDecoration(labelText: 'Description'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Required'
                        : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _reference,
                    textInputAction: TextInputAction.done,
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    onFieldSubmitted: (_) => _saving ? null : _save(),
                    decoration: const InputDecoration(
                      labelText: 'Reference (optional)',
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Theme.of(context).colorScheme.onPrimary,
                            ),
                          )
                        : const Text('Post journal entry'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PaymentsTab extends StatefulWidget {
  const PaymentsTab({super.key, required this.session});
  final SessionController session;

  @override
  State<PaymentsTab> createState() => _PaymentsTabState();
}

class _PaymentsTabState extends State<PaymentsTab>
    with AutomaticKeepAliveClientMixin {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _phone = TextEditingController();
  final _label = TextEditingController();
  final _lookup = TextEditingController();
  String _channel = 'momo';
  String _network = 'MTN';
  bool _loading = true;
  bool _creating = false;
  String? _error;
  Map<String, dynamic> _capabilities = const {};
  Map<String, dynamic>? _intent;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _phone.dispose();
    _label.dispose();
    _lookup.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.session.api.get('payments/gateway/capabilities');
      if (!mounted) return;
      setState(() {
        _capabilities = raw is Map ? Map<String, dynamic>.from(raw) : const {};
        _loading = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _create() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final amount = double.parse(_amount.text.trim());
    setState(() => _creating = true);
    try {
      final raw = await widget.session.api.post(
        'payments/intents',
        body: {
          'channel': _channel,
          'amountPesewas': (amount * 100).round(),
          if (_phone.text.trim().isNotEmpty) 'phone': _phone.text.trim(),
          if (_channel == 'momo') 'network': _network,
          if (_label.text.trim().isNotEmpty) 'label': _label.text.trim(),
        },
      );
      if (!mounted) return;
      setState(() {
        _intent = raw is Map ? Map<String, dynamic>.from(raw) : null;
        _creating = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _creating = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _refreshIntent([String? id]) async {
    final target = id ?? _lookup.text.trim();
    if (target.isEmpty) return;
    FocusScope.of(context).unfocus();
    try {
      final raw = await widget.session.api.get('payments/intents/$target');
      if (!mounted) return;
      setState(
        () => _intent = raw is Map ? Map<String, dynamic>.from(raw) : null,
      );
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _cancelIntent() async {
    final id = _intent?['id'];
    if (id == null) return;
    try {
      final raw = await widget.session.api.post(
        'payments/intents/$id/cancel',
        body: const {},
      );
      if (!mounted) return;
      setState(
        () => _intent = raw is Map ? Map<String, dynamic>.from(raw) : null,
      );
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = context.jadeColors;
    final methods = _capabilities['methods'];
    final wallets = methods is Map
        ? methods.keys.where((key) => key != 'card').length
        : 0;
    final outlet = '${_capabilities['outlet'] ?? ''}';
    final outletLabel = outlet.length > 8
        ? '${outlet.substring(0, 8)}…'
        : (outlet.isEmpty ? '—' : outlet);

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: ResponsiveLayout.listPadding(context),
      children: [
        const PageIntro(
          eyebrow: 'PAYMENT MANAGEMENT',
          title: 'Collections from the palm.',
          subtitle: 'Create a hosted Stanbic payment request, copy the secure link, refresh its bank-verified state or cancel it.',
        ),
        const SizedBox(height: 18),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        if (_error != null)
          InlineError(message: _error!, onRetry: _load)
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  JadeIconBox(
                    wallets > 0
                        ? Icons.account_balance_wallet
                        : Icons.credit_card,
                    size: 44,
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          wallets > 0 ? 'Cards and wallets live' : 'Card rail live — wallets awaiting bank provisioning',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_capabilities['gateway'] ?? 'ngenius'} · outlet $outletLabel',
                          style: TextStyle(color: colors.muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'New collection',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 14),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'momo', label: Text('Mobile money')),
                      ButtonSegment(value: 'card', label: Text('Card')),
                    ],
                    selected: {_channel},
                    onSelectionChanged: (value) =>
                        setState(() => _channel = value.first),
                  ),
                  const SizedBox(height: 13),
                  TextFormField(
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.next,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                    ],
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    decoration: const InputDecoration(
                      labelText: 'Amount (GH₵)',
                    ),
                    validator: (value) {
                      final parsed = double.tryParse(value?.trim() ?? '');
                      if (parsed == null || parsed <= 0) {
                        return 'Enter a positive collection amount';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    decoration: const InputDecoration(
                      labelText: 'Payer phone (optional)',
                    ),
                  ),
                  if (_channel == 'momo') ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _network,
                      decoration: const InputDecoration(
                        labelText: 'Preferred network',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'MTN', child: Text('MTN MoMo')),
                        DropdownMenuItem(
                          value: 'Telecel',
                          child: Text('Telecel Cash'),
                        ),
                        DropdownMenuItem(value: 'AT', child: Text('AT Money')),
                      ],
                      onChanged: (value) =>
                          setState(() => _network = value ?? 'MTN'),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _label,
                    textInputAction: TextInputAction.done,
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    onFieldSubmitted: (_) => _creating ? null : _create(),
                    decoration: const InputDecoration(
                      labelText: 'Collection reference (optional)',
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _creating ? null : _create,
                    icon: const Icon(Icons.add_link),
                    label: Text(
                      _creating
                          ? 'Creating secure request…'
                          : 'Create payment link',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_intent != null) ...[
          const SizedBox(height: 18),
          _IntentCard(
            intent: _intent!,
            onRefresh: () => _refreshIntent('${_intent!['id']}'),
            onCancel: _cancelIntent,
          ),
        ],
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _lookup,
                    textInputAction: TextInputAction.search,
                    textCapitalization: TextCapitalization.none,
                    autocorrect: false,
                    enableSuggestions: false,
                    onSubmitted: (_) => _refreshIntent(),
                    decoration: const InputDecoration(
                      labelText: 'Lookup intent UUID',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Lookup intent',
                  onPressed: () => _refreshIntent(),
                  icon: const Icon(Icons.search),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _IntentCard extends StatelessWidget {
  const _IntentCard({
    required this.intent,
    required this.onRefresh,
    required this.onCancel,
  });
  final Map<String, dynamic> intent;
  final VoidCallback onRefresh;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final link =
        '${intent['paymentUrl'] ?? intent['payLink'] ?? intent['hostedUrl'] ?? ''}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Payment intent',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                StatusChip(status: '${intent['status'] ?? 'created'}'),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              money(intent['amountPesewas'] ?? 0),
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                fontFeatures: JadeTheme.tabularFigures,
              ),
            ),
            const SizedBox(height: 5),
            SelectableText(
              '${intent['id'] ?? ''}',
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (link.isNotEmpty)
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: link));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Secure payment link copied.'),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('Copy pay link'),
                  ),
                OutlinedButton.icon(
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh, size: 17),
                  label: const Text('Refresh'),
                ),
                TextButton.icon(
                  onPressed: onCancel,
                  icon: const Icon(Icons.cancel_outlined, size: 17),
                  label: const Text('Cancel'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FinanceMetric extends StatelessWidget {
  const _FinanceMetric({
    required this.label,
    required this.caption,
    this.value = '',
    this.amountPesewas,
    this.color,
  });
  final String label;
  final String value;
  final num? amountPesewas;
  final String caption;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final accent = color ?? colors.primary;
    final valueStyle = TextStyle(
      fontSize: 24,
      fontWeight: FontWeight.w800,
      color: accent,
      fontFeatures: JadeTheme.tabularFigures,
    );
    // Bare content: [JadeMetricRow] owns the card and the shared padding.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: colors.muted,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        // Money figures compact and reveal the exact amount on tap.
        if (amountPesewas != null)
          MoneyText(amountPesewas!, style: valueStyle)
        else
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: valueStyle),
          ),
        const SizedBox(height: 5),
        Text(
          caption,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: colors.muted, height: 1.35),
        ),
      ],
    );
  }
}

void _openFinanceDetail(
  BuildContext context, {
  required String title,
  required num? amountPesewas,
  required String subtitle,
  required IconData icon,
  required Map<String, dynamic> fields,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _FinanceDetailSheet(
      title: title,
      amountPesewas: amountPesewas,
      subtitle: subtitle,
      icon: icon,
      fields: fields,
    ),
  );
}

class _FinanceDetailSheet extends StatelessWidget {
  const _FinanceDetailSheet({
    required this.title,
    required this.amountPesewas,
    required this.subtitle,
    required this.icon,
    required this.fields,
  });

  final String title;
  final num? amountPesewas;
  final String subtitle;
  final IconData icon;
  final Map<String, dynamic> fields;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final rows = fields.entries
        .where(
          (e) =>
              e.value != null &&
              '${e.value}'.trim().isNotEmpty &&
              e.value is! Map &&
              e.value is! List,
        )
        .toList();
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  JadeIconBox(icon, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'FINANCE RECORD',
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(title, style: Theme.of(context).textTheme.headlineSmall),
              if (subtitle.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: TextStyle(color: colors.muted, fontSize: 14),
                ),
              ],
              if (amountPesewas != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: colors.surfaceAlt,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AMOUNT',
                        style: TextStyle(
                          color: colors.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      MoneyText(
                        amountPesewas,
                        style: TextStyle(
                          color: colors.primaryStrong,
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.7,
                          fontFeatures: JadeTheme.tabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              for (final e in rows)
                DetailRow(
                  label: e.key.replaceAll('_', ' '),
                  value: e.key == 'raised' || e.key.endsWith('At')
                      ? dateTimeLabel('${e.value}')
                      : '${e.value}',
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Revenue → refunds → cost of goods → gross → expenses → net, every figure
/// straight from `GET /accounting/pl`, so the cards above reconcile on screen.
/// Bars are scaled against revenue and grow in, staggered.
class _PnlBridge extends StatelessWidget {
  const _PnlBridge({required this.pl});

  final Map<String, dynamic> pl;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    num v(String k) => pickAmount(pl, [k]) ?? 0;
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
    final scale = steps.fold<num>(1, (m, s) => s.$2.abs() > m ? s.$2.abs() : m);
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
                        builder: (context, f, _) => Container(
                          width: math.max(3, box.maxWidth * f),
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
                  'Gross margin ${(v('grossProfitPesewas') / revenue * 100).toStringAsFixed(1)}%'
                  '  ·  Net margin ${(v('netProfitPesewas') / revenue * 100).toStringAsFixed(1)}%',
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
