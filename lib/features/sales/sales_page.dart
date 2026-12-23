import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/money_text.dart';
import '../../core/product_images.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/visuals.dart';

/// Query string for the branch ledger. `cashierId` is only sent when a manager
/// narrows the view to their own receipts — the API pins every role below
/// supervisor to their own rows regardless of what the client asks for.
/// `period` becomes the API's own `from`/`to`, so a date filter is server-side
/// and pagination totals stay honest.
Map<String, dynamic> salesListQuery({
  required int page,
  required int limit,
  String search = '',
  String? cashierId,
  JadeDateRange? period,
}) => {
  'page': page,
  'limit': limit,
  if (search.isNotEmpty) 'search': search,
  if (cashierId != null && cashierId.isNotEmpty) 'cashierId': cashierId,
  ...?period?.query,
};

/// Recent sales for the active branch — read-only on purpose. Voiding and
/// refunding stay in the approvals queue so every correction is authorised.
class SalesPage extends StatefulWidget {
  const SalesPage({super.key, required this.session});

  final SessionController session;

  @override
  State<SalesPage> createState() => SalesPageState();
}

// ignore: library_private_types_in_public_api
class SalesPageState extends State<SalesPage> {
  static const _pageSize = 30;
  static const _tenders = <(String value, String label)>[
    ('all', 'All tenders'),
    ('cash', 'Cash'),
    ('card', 'Card'),
    ('momo', 'MoMo'),
    ('split', 'Split'),
  ];

  final _search = TextEditingController();
  final List<_SaleRow> _rows = [];
  JadeDateRange _period = JadeDateRange.all;
  String _tenderFilter = 'all';

  /// Colleague the ledger is narrowed to (their own id for "mine only"). Only
  /// ever set for supervisors and above — the API pins everyone else to their
  /// own receipts, so a filter they cannot use would just be dead chrome.
  String? _staffId;
  List<_StaffOption> _staff = const [];
  bool _staffLoading = false;
  String? _staffError;

  int _page = 1;
  int _totalPages = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<num> _sparkline7d = const [];

  /// Supervisors and above audit the whole branch; everyone else only ever
  /// receives their own receipts from the API.
  bool get _canViewAll => widget.session.staff?.canViewAllStaffWork ?? false;

  String? get _myStaffId => widget.session.staff?.id;

  bool get _mineOnly => _staffId != null && _staffId == _myStaffId;

  /// Who the ledger is narrowed to, or null for the whole branch.
  String? get _scopedCashierId => _canViewAll ? _staffId : null;

  /// Label for the staff filter chip: the colleague in view, or everyone.
  String get _staffFilterLabel {
    if (_staffId == null) return 'All staff';
    if (_mineOnly) return 'Mine only';
    final picked = _staff.where((s) => s.id == _staffId).firstOrNull;
    return picked?.name ?? 'One cashier';
  }

  Map<String, dynamic> _query(int page) => salesListQuery(
    page: page,
    limit: _pageSize,
    search: _search.text.trim(),
    cashierId: _scopedCashierId,
    period: _period,
  );

  @override
  void initState() {
    super.initState();
    _load();
    if (_canViewAll) _loadStaff();
  }

  /// Roster for the staff filter. Fails silently into a retry — the ledger
  /// itself must never wait on it.
  Future<void> _loadStaff() async {
    if (_staffLoading || _staff.isNotEmpty) return;
    setState(() {
      _staffLoading = true;
      _staffError = null;
    });
    try {
      final raw = await widget.session.api.get(
        'staff',
        query: const {'page': 1, 'limit': 100},
      );
      final list = raw is Map && raw['data'] is List
          ? raw['data'] as List
          : raw is List
          ? raw
          : const [];
      final options = [
        for (final row in list)
          if (row is Map) _StaffOption.fromJson(Map<String, dynamic>.from(row)),
      ];
      if (mounted) setState(() => _staff = options);
    } on ApiException catch (e) {
      if (mounted) setState(() => _staffError = e.message);
    } finally {
      if (mounted) setState(() => _staffLoading = false);
    }
  }

  /// One control for whose receipts are in view: the whole branch, only mine,
  /// or a single colleague. Returning to "All staff" is an empty id.
  Future<void> _pickStaff() async {
    if (_staff.isEmpty && !_staffLoading) await _loadStaff();
    if (!mounted) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _StaffPickerSheet(
        staff: _staff,
        selectedId: _staffId,
        mineId: _myStaffId,
        mineName: widget.session.staff?.fullName ?? 'Mine only',
        loading: _staffLoading,
        error: _staffError,
        onRetry: _loadStaff,
      ),
    );
    if (picked == null || !mounted) return;
    final next = picked.isEmpty ? null : picked;
    if (next == _staffId) return;
    setState(() {
      _staffId = next;
      _rows.clear();
    });
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void reload() => _load();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    // The revenue strip above the ledger must answer the same question the
    // list does: with a date filter on, it charts that window — not a fixed
    // last-7-days slice that disagrees with the totals underneath it. "All
    // time" keeps the 7-day pulse, since an unbounded chart is unreadable.
    final sparkQuery = <String, dynamic>{
      if (_period.isEmpty) 'days': 7 else ..._period.query,
    };
    final pulse = widget.session.api
        .get('dashboard/sparkline', query: sparkQuery)
        .then<List<num>>(
          (raw) => raw is List
              ? raw
                    .whereType<Map>()
                    .map(
                      (r) =>
                          pickAmount(Map<String, dynamic>.from(r), [
                            'revenue',
                          ]) ??
                          0,
                    )
                    .toList()
              : const <num>[],
        )
        .catchError((_) => const <num>[]);
    try {
      final results = await Future.wait<dynamic>([
        widget.session.api.get('sales', query: _query(1)),
        pulse,
      ]);
      if (!mounted) return;
      final parsed = _parse(results[0]);
      setState(() {
        _sparkline7d = results[1] as List<num>;
        _rows
          ..clear()
          ..addAll(parsed.rows);
        _page = parsed.page;
        _totalPages = parsed.totalPages;
        _total = parsed.total;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _page >= _totalPages) return;
    setState(() => _loadingMore = true);
    try {
      final raw = await widget.session.api.get(
        'sales',
        query: _query(_page + 1),
      );
      if (!mounted) return;
      final parsed = _parse(raw);
      setState(() {
        _rows.addAll(parsed.rows);
        _page = parsed.page;
        _totalPages = parsed.totalPages;
        _total = parsed.total;
      });
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  _SalesPageResult _parse(dynamic raw) {
    final map = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    final rows = map['data'] is List ? map['data'] as List : const [];
    final meta = map['meta'] is Map
        ? Map<String, dynamic>.from(map['meta'] as Map)
        : const {};
    return _SalesPageResult(
      rows: [
        for (final row in rows)
          if (row is Map) _SaleRow.fromJson(Map<String, dynamic>.from(row)),
      ],
      page: (meta['page'] as num?)?.toInt() ?? 1,
      totalPages: (meta['totalPages'] as num?)?.toInt() ?? 1,
      total: (meta['total'] as num?)?.toInt() ?? rows.length,
    );
  }

  bool _matchesTender(_SaleRow row) {
    if (_tenderFilter == 'all') return true;
    final t = row.tenderType.toLowerCase();
    if (_tenderFilter == 'momo') return t == 'momo' || t == 'mobile_money';
    return t == _tenderFilter;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final filtered = _rows.where(_matchesTender).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: ResponsiveLayout.listPadding(
          context,
          top: 18,
          bottom: 32,
          includeBottomSafeArea: false,
        ),
        children: [
          PageIntro(
            eyebrow: 'TRADING ACTIVITY',
            title: 'Sales',
            subtitle:
                'Receipts and tender activity at ${widget.session.activeStoreName ?? 'your branch'}.',
            trailing: const JadeIconBox(Icons.receipt_long_outlined, size: 44),
          ),
          const SizedBox(height: 18),
          JadeSearchField(
            controller: _search,
            hintText: 'Find a receipt number',
            onChanged: (_) => setState(() {}),
            onSearch: (_) => _load(),
          ),
          const SizedBox(height: 10),
          JadePeriodBar(
            value: _period,
            onChanged: (range) {
              setState(() => _period = range);
              _load();
            },
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (value, label) in _tenders) ...[
                  ChoiceChip(
                    label: Text(label),
                    selected: _tenderFilter == value,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _tenderFilter = value),
                  ),
                  const SizedBox(width: 8),
                ],
                if (_canViewAll)
                  _StaffFilterChip(
                    label: _staffFilterLabel,
                    active: _scopedCashierId != null,
                    onPressed: _pickStaff,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_sparkline7d.length > 1)
            _WeekPulseStrip(
              values: _sparkline7d,
              receiptTotal: _total,
              periodLabel: _period.label,
            ),
          if (_error != null)
            InlineError(message: _error!, onRetry: _load)
          else if (_loading && _rows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 60),
              child: LoadingState(label: 'Loading branch receipts…'),
            )
          else if (filtered.isEmpty)
            _NoSales(
              searching:
                  _search.text.trim().isNotEmpty ||
                  _tenderFilter != 'all' ||
                  !_period.isEmpty,
              mineOnly: _mineOnly,
              staffLabel: (_staffId != null && !_mineOnly)
                  ? _staffFilterLabel
                  : null,
              branch: widget.session.activeStoreName,
              onClear:
                  (_search.text.trim().isEmpty &&
                      _tenderFilter == 'all' &&
                      _period.isEmpty &&
                      _staffId == null)
                  ? null
                  : () {
                      _search.clear();
                      setState(() {
                        _tenderFilter = 'all';
                        _period = JadeDateRange.all;
                        _staffId = null;
                        _rows.clear();
                      });
                      _load();
                    },
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    _tenderFilter == 'all'
                        ? '$_total receipt${_total == 1 ? '' : 's'}'
                        : '${filtered.length} matching receipt${filtered.length == 1 ? '' : 's'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      fontFeatures: JadeTheme.tabularFigures,
                    ),
                  ),
                ),
                if (_loading)
                  const SizedBox(
                    height: 14,
                    width: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Text(
                    'NEWEST FIRST',
                    style: TextStyle(
                      color: colors.muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            for (final row in filtered) ...[
              _SaleCard(row: row, session: widget.session),
              const SizedBox(height: 11),
            ],
            if (_page < _totalPages)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton(
                  onPressed: _loadingMore ? null : _loadMore,
                  child: _loadingMore
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text('Load ${_total - _rows.length} more receipts'),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Center(
                  child: Text(
                    'You’ve reached the end of this view.',
                    style: TextStyle(color: colors.muted, fontSize: 12),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _SalesPageResult {
  const _SalesPageResult({
    required this.rows,
    required this.page,
    required this.totalPages,
    required this.total,
  });

  final List<_SaleRow> rows;
  final int page;
  final int totalPages;
  final int total;
}

/// Who served a receipt, as the API's compact cashier block describes them.
/// The staff record itself (PIN hash, salary, next of kin) never leaves the
/// API, so a sale carries only these fields — and a row cached by an older
/// build carries none.
({String first, String last, String role}) cashierBrief(Object? cashier) {
  final row = cashier is Map
      ? Map<String, dynamic>.from(cashier)
      : const <String, dynamic>{};
  return (
    first: '${row['firstName'] ?? ''}'.trim(),
    last: '${row['lastName'] ?? ''}'.trim(),
    role: '${row['role'] ?? ''}'.trim(),
  );
}

class _SaleRow {
  const _SaleRow({
    required this.id,
    required this.receiptNumber,
    required this.totalPesewas,
    required this.status,
    required this.tenderType,
    required this.createdAt,
    required this.cashierFirst,
    required this.cashierLast,
    this.cashierRole = '',
    required this.itemSummary,
    required this.itemCount,
    required this.items,
  });

  final String? id;
  final String receiptNumber;
  final num totalPesewas;
  final String status;
  final String tenderType;
  final String? createdAt;
  final String cashierFirst;
  final String cashierLast;
  final String cashierRole;
  final String itemSummary;
  final int itemCount;
  final List<String> items;

  /// Who served the receipt, from the API's compact cashier block. Empty when
  /// the row was built by an older cache.
  String get cashier => '$cashierFirst $cashierLast'.trim();

  factory _SaleRow.fromJson(Map<String, dynamic> json) {
    // The sale endpoint returns only the cashier's name and role — the staff
    // record itself (PIN hash, salary, next of kin) never leaves the API.
    final cashier = cashierBrief(json['cashier']);

    final rawItems = json['items'] is List ? json['items'] as List : const [];
    final names = <String>[];
    var units = 0;
    for (final item in rawItems) {
      if (item is! Map) continue;
      final qty = (item['quantity'] as num?)?.toInt() ?? 0;
      units += qty;
      final name = '${item['productNameSnapshot'] ?? ''}';
      if (name.isNotEmpty) names.add(qty > 1 ? '$name ×$qty' : name);
    }

    return _SaleRow(
      id: json['id'] as String?,
      receiptNumber: '${json['receiptNumber'] ?? '—'}',
      totalPesewas: pickAmount(json, ['totalPesewas']) ?? 0,
      status: '${json['status'] ?? ''}',
      tenderType: '${json['tenderType'] ?? ''}',
      createdAt: pickString(json, ['createdAt']),
      cashierFirst: cashier.first,
      cashierLast: cashier.last,
      cashierRole: cashier.role,
      itemSummary: names.take(2).join(', '),
      itemCount: units,
      items: names,
    );
  }

  IconData get tenderIcon => switch (tenderType.toLowerCase()) {
    'cash' => Icons.payments_outlined,
    'card' => Icons.credit_card_outlined,
    'momo' || 'mobile_money' => Icons.phone_iphone_outlined,
    'split' => Icons.call_split_outlined,
    _ => Icons.account_balance_wallet_outlined,
  };
}

class _SaleCard extends StatelessWidget {
  const _SaleCard({required this.row, required this.session});

  final _SaleRow row;
  final SessionController session;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Card(
      child: InkWell(
        onTap: () => _openDetails(context),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  JadeIconBox(row.tenderIcon, size: 42),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.receiptNumber,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          dateTimeLabel(row.createdAt),
                          style: TextStyle(color: colors.muted, fontSize: 12),
                        ),
                        if (row.cashier.isNotEmpty) ...[
                          const SizedBox(height: 7),
                          _CashierTag(row: row),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    money(row.totalPesewas),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                      fontFeatures: JadeTheme.tabularFigures,
                    ),
                  ),
                ],
              ),
              if (row.itemSummary.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  row.items.length > 2
                      ? '${row.itemSummary} +${row.items.length - 2} more'
                      : row.itemSummary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(height: 1.4, fontSize: 14),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  StatusChip(status: row.status, compact: true),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      [
                        if (row.itemCount > 0)
                          '${row.itemCount} unit${row.itemCount == 1 ? '' : 's'}',
                        if (row.tenderType.isNotEmpty)
                          row.tenderType.replaceAll('_', ' '),
                      ].join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(color: colors.muted, fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right, size: 17, color: colors.muted),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openDetails(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SaleDetailSheet(row: row, session: session),
    );
  }
}

/// Opens the receipt sheet for a sale known only by id — used by the audit
/// feed so a SALE_COMPLETED / SALE_VOIDED event links straight to its basket.
Future<void> openSaleReceipt(
  BuildContext context,
  SessionController session,
  String saleId,
) async {
  final raw = await session.api.get('sales/$saleId');
  if (!context.mounted || raw is! Map) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _SaleDetailSheet(
      row: _SaleRow.fromJson(Map<String, dynamic>.from(raw)),
      session: session,
    ),
  );
}

/// Opens the receipt sheet for a sale payload the caller already fetched —
/// used by drill-downs (e.g. one staff member's sales history) that have the
/// list row in hand rather than just an id.
Future<void> openSaleDetailSheet(
  BuildContext context,
  SessionController session,
  Map<String, dynamic> sale,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _SaleDetailSheet(
      row: _SaleRow.fromJson(sale),
      session: session,
    ),
  );
}

class _SaleDetailSheet extends StatefulWidget {
  const _SaleDetailSheet({required this.row, required this.session});
  final _SaleRow row;
  final SessionController session;

  @override
  State<_SaleDetailSheet> createState() => _SaleDetailSheetState();
}

class _SaleDetailSheetState extends State<_SaleDetailSheet> {
  Map<String, dynamic>? _fullSale;

  @override
  void initState() {
    super.initState();
    _loadFull();
  }

  Future<void> _loadFull() async {
    final id = widget.row.id;
    if (id == null || id.isEmpty) return;
    try {
      final raw = await widget.session.api.get('sales/$id');
      if (mounted && raw is Map) {
        setState(() => _fullSale = Map<String, dynamic>.from(raw));
      }
    } catch (_) {
      // Fallback to list payload already displayed.
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    // The full receipt is the authority: it carries the cashier block and every
    // line, so re-parse it over the summary row the list handed us.
    final row = _fullSale == null ? widget.row : _SaleRow.fromJson(_fullSale!);
    final detailedItems = _fullSale?['items'] is List
        ? (_fullSale!['items'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList()
        : const <Map<String, dynamic>>[];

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
                  JadeIconBox(row.tenderIcon, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'RECEIPT DETAILS',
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
              Text(
                row.receiptNumber,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: StatusChip(status: row.status),
              ),
              const SizedBox(height: 20),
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
                      'SALE TOTAL',
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      money(row.totalPesewas),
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
              const SizedBox(height: 16),
              _DetailRow(
                label: 'Date & time',
                value: dateTimeLabel(row.createdAt),
              ),
              _DetailRow(
                label: 'Tender',
                value: row.tenderType.replaceAll('_', ' '),
              ),
              _ServedBy(row: row),
              _DetailRow(label: 'Units', value: '${row.itemCount}'),
              if (detailedItems.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'LINE ITEMS',
                  style: TextStyle(
                    color: colors.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.surfaceAlt,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < detailedItems.length; i++) ...[
                        if (i > 0) const Divider(height: 20),
                        SaleLineItemRow(item: detailedItems[i]),
                      ],
                    ],
                  ),
                ),
              ] else if (row.items.isNotEmpty)
                _DetailRow(label: 'Items', value: row.items.join(', ')),
              const SizedBox(height: 18),
              Text(
                'Sales are read-only here. Refunds and corrections go through the approvals workflow so they stay authorised and auditable.',
                style: TextStyle(
                  color: colors.muted,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One receipt line: pack shot, what was sold ("×2 · GH₵80.00 each") and the
/// line total. Photos are borrowed from the live product record — sale rows
/// only snapshot the name, SKU and price at the time of sale.
class SaleLineItemRow extends StatelessWidget {
  const SaleLineItemRow({super.key, required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final qty = (item['quantity'] as num?)?.toInt() ?? 1;
    final unit = pickAmount(item, ['unitPricePesewas']);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProductImage(
          row: item,
          width: 46,
          height: 46,
          borderRadius: 12,
          cacheWidth: 138,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${item['productNameSnapshot'] ?? 'Item'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                unit == null ? '×$qty' : '×$qty  ·  ${money(unit)} each',
                style: TextStyle(color: colors.muted, fontSize: 12.5),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          money(pickAmount(item, ['lineTotalPesewas', 'totalPesewas'])),
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 14.5,
            fontFeatures: JadeTheme.tabularFigures,
          ),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: TextStyle(color: colors.muted, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w700, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// Seven-day revenue strip above the ledger: a mini sparkline plus the week's
/// take and the receipt count currently in view. It reads context only —
/// the authoritative figures stay on each receipt and in analytics.
class _WeekPulseStrip extends StatelessWidget {
  const _WeekPulseStrip({
    required this.values,
    required this.receiptTotal,
    required this.periodLabel,
  });

  final List<num> values;
  final int receiptTotal;
  final String periodLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final weekRevenue = values.fold<num>(0, (a, b) => a + b);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        gradient: JadeTheme.executiveGradient,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'LAST 7 DAYS',
                  style: TextStyle(
                    color: JadeTheme.goldSoft,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              Text(
                periodLabel.toUpperCase(),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              MoneyText(
                weekRevenue,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  fontFeatures: JadeTheme.tabularFigures,
                ),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '· $receiptTotal receipts in view',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    fontFeatures: JadeTheme.tabularFigures,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: MiniSparkline(
              values: values,
              color: JadeTheme.goldSoft,
              fill: true,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Daily revenue rhythm for the branch',
            style: TextStyle(
              color: colors.muted.withValues(alpha: 0.9),
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

/// A colleague the ledger can be narrowed to. Mirrors the compact staff block
/// the API hands out — a name and a role, never the staff record itself.
class _StaffOption {
  const _StaffOption({
    required this.id,
    required this.name,
    required this.role,
  });

  final String id;
  final String name;
  final String role;

  factory _StaffOption.fromJson(Map<String, dynamic> json) {
    final first = '${json['firstName'] ?? ''}'.trim();
    final last = '${json['lastName'] ?? ''}'.trim();
    return _StaffOption(
      id: '${json['id'] ?? ''}'.trim(),
      name: '$first $last'.trim(),
      role: '${json['role'] ?? ''}'.trim(),
    );
  }

  bool get isUsable => id.isNotEmpty && name.isNotEmpty;
}

/// "head_pharmacist" → "Head pharmacist".
String _humanRole(String role) {
  final words = role
      .replaceAll('_', ' ')
      .trim()
      .split(' ')
      .where((w) => w.isNotEmpty);
  return words
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');
}

/// Initials disc used beside a staff name. Smaller than `InitialsAvatar`, which
/// is sized for a profile header.
class _StaffInitials extends StatelessWidget {
  const _StaffInitials({
    required this.first,
    required this.last,
    this.size = 22,
  });

  final String first;
  final String last;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final initials =
        '${first.isEmpty ? '' : first[0]}${last.isEmpty ? '' : last[0]}'
            .toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: Text(
        initials.isEmpty ? 'JX' : initials,
        style: TextStyle(
          color: colors.onPrimaryContainer,
          fontSize: size * 0.4,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Who served a receipt, shown on the list row itself rather than buried in a
/// trailing meta line — auditing a branch means seeing the person, not just
/// the money.
class _CashierTag extends StatelessWidget {
  const _CashierTag({required this.row});

  final _SaleRow row;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final role = _humanRole(row.cashierRole);
    return Row(
      children: [
        _StaffInitials(first: row.cashierFirst, last: row.cashierLast),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            role.isEmpty ? row.cashier : '${row.cashier} · $role',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: colors.text,
            ),
          ),
        ),
      ],
    );
  }
}

/// "All staff ▾" — the single control for whose receipts the ledger holds. It
/// replaces the old Everyone/Mine toggle, which could only ever express two of
/// the branch's many people.
class _StaffFilterChip extends StatelessWidget {
  const _StaffFilterChip({
    required this.label,
    required this.active,
    required this.onPressed,
  });

  final String label;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Semantics(
      button: true,
      selected: active,
      label: 'Staff filter: $label',
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: active ? colors.primaryContainer : colors.surfaceAlt,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: active ? colors.primary : colors.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active ? Icons.person : Icons.groups_outlined,
                size: 14,
                color: active ? colors.primaryStrong : colors.muted,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: active ? colors.primaryStrong : colors.muted,
                ),
              ),
              const SizedBox(width: 3),
              Icon(Icons.expand_more, size: 16, color: colors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _StaffPickerSheet extends StatelessWidget {
  const _StaffPickerSheet({
    required this.staff,
    required this.selectedId,
    required this.mineId,
    required this.mineName,
    required this.loading,
    required this.error,
    required this.onRetry,
  });

  final List<_StaffOption> staff;
  final String? selectedId;
  final String? mineId;
  final String mineName;
  final bool loading;
  final String? error;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final options = staff.where((s) => s.isUsable && s.id != mineId).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 12, 6),
              child: Row(
                children: [
                  JadeIconBox(Icons.groups_outlined, size: 42),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SALES LEDGER',
                          style: TextStyle(
                            color: colors.muted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Whose receipts?',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 22),
                children: [
                  _StaffPickRow(
                    initials: '',
                    icon: Icons.groups_outlined,
                    title: 'Everyone at this branch',
                    subtitle: 'The full ledger, newest first',
                    selected: selectedId == null,
                    onTap: () => Navigator.pop(context, ''),
                  ),
                  if (mineId != null)
                    _StaffPickRow(
                      initials: _initialsOf(mineName),
                      title: 'Only the receipts I served',
                      subtitle: mineName.isEmpty ? 'Signed in' : mineName,
                      selected: selectedId == mineId,
                      onTap: () => Navigator.pop(context, mineId),
                    ),
                  if (loading && options.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 26),
                      child: Center(
                        child: SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  else if (error != null && options.isEmpty)
                    InlineError(message: error!, onRetry: () => onRetry())
                  else if (options.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 18, 6, 6),
                      child: Text(
                        'No other staff are listed for this branch yet.',
                        style: TextStyle(color: colors.muted, fontSize: 13),
                      ),
                    )
                  else ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 16, 6, 6),
                      child: Text(
                        'ONE COLLEAGUE',
                        style: TextStyle(
                          color: colors.muted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                    for (final option in options)
                      _StaffPickRow(
                        initials: _initialsOf(option.name),
                        title: option.name,
                        subtitle: _humanRole(option.role),
                        selected: selectedId == option.id,
                        onTap: () => Navigator.pop(context, option.id),
                      ),
                  ],
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 14, 6, 0),
                    child: Text(
                      'Names and roles only — a PIN, password or salary never reaches this list.',
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 11.5,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _initialsOf(String name) {
    final parts = name.split(' ').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '';
    final first = parts.first[0];
    final last = parts.length > 1 ? parts.last[0] : '';
    return '$first$last'.toUpperCase();
  }
}

class _StaffPickRow extends StatelessWidget {
  const _StaffPickRow({
    required this.initials,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String initials;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? colors.primaryContainer : colors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? colors.primary : colors.line,
              ),
            ),
            child: Row(
              children: [
                if (icon != null)
                  JadeIconBox(icon!, size: 32)
                else
                  _StaffInitials(
                    first: initials.isEmpty ? '' : initials[0].toString(),
                    last: initials.length > 1 ? initials[1].toString() : '',
                    size: 32,
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: colors.muted, fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
                if (selected)
                  Icon(Icons.check_circle, size: 19, color: colors.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The receipt's author, in the detail sheet.
class _ServedBy extends StatelessWidget {
  const _ServedBy({required this.row});

  final _SaleRow row;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    if (row.cashier.isEmpty) {
      return const _DetailRow(label: 'Served by', value: '');
    }
    final role = _humanRole(row.cashierRole);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          _StaffInitials(
            first: row.cashierFirst,
            last: row.cashierLast,
            size: 38,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SERVED BY',
                  style: TextStyle(
                    color: colors.muted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  row.cashier,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          if (role.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: colors.surfaceAlt,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: colors.line),
              ),
              child: Text(
                role.toUpperCase(),
                style: TextStyle(
                  color: colors.muted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NoSales extends StatelessWidget {
  const _NoSales({
    required this.searching,
    this.mineOnly = false,
    this.staffLabel,
    this.branch,
    this.onClear,
  });

  final bool searching;
  final bool mineOnly;
  final String? staffLabel;
  final String? branch;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final scoped = mineOnly || staffLabel != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 38),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        children: [
          const JadeIconBox(Icons.receipt_long_outlined, size: 62),
          const SizedBox(height: 18),
          Text(
            mineOnly
                ? 'You have not served any receipts yet'
                : staffLabel != null
                ? '$staffLabel has no receipts in this view'
                : searching
                ? 'No matching receipts'
                : 'No sales recorded yet',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 7),
          Text(
            scoped
                ? 'Switch the staff filter back to “All staff” to see what the rest of the team sold.'
                : searching
                ? 'Check the receipt number or the date range, then clear the filters to see all sales.'
                : 'Sales will appear here once the till records its first sale${branch == null ? '' : ' at $branch'}.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.muted, height: 1.5),
          ),
          if (onClear != null) ...[
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: onClear,
              child: Text(scoped ? 'Show everyone' : 'Clear filter'),
            ),
          ],
        ],
      ),
    );
  }
}
