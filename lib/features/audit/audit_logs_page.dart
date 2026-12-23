import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../management/detail_sheets.dart';
import '../sales/sales_page.dart' show openSaleReceipt;

/// Team activity and accountability feed for Owners and Managers
/// (`GET /staff/audit/stats` and `GET /staff/audit/all`).
class AuditLogsPage extends StatefulWidget {
  const AuditLogsPage({super.key, required this.session});

  final SessionController session;

  @override
  State<AuditLogsPage> createState() => _AuditLogsPageState();
}

class _AuditLogsPageState extends State<AuditLogsPage> {
  static const _actions = <(String value, String label)>[
    ('all', 'All events'),
    ('LOGIN', 'Logins'),
    ('SALE_COMPLETED', 'Sales'),
    ('SALE_VOIDED', 'Voids'),
    ('REFUND_PROCESSED', 'Refunds'),
    ('EOD_CLOSED', 'EOD'),
    ('BRANCH_SWITCH', 'Branch switch'),
  ];

  final _search = TextEditingController();
  final List<Map<String, dynamic>> _rows = [];
  Map<String, dynamic> _stats = const {};
  JadeDateRange _period = JadeDateRange.all;
  String _action = 'all';
  int _page = 1;
  int _totalPages = 1;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The period applies to the feed **and** the counters above it, so a manager
  /// filtering to today never sees week-old numbers in the stat row.
  Map<String, dynamic> _feedQuery(int page) => {
    'page': page,
    'limit': 25,
    if (_action != 'all') 'action': _action,
    if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
    ..._period.query,
  };

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        widget.session.api.get('staff/audit/stats', query: _period.query),
        widget.session.api.get('staff/audit/all', query: _feedQuery(1)),
      ]);
      if (!mounted) return;
      final parsed = _parseList(results[1]);
      setState(() {
        _stats = results[0] is Map
            ? Map<String, dynamic>.from(results[0] as Map)
            : const {};
        _rows
          ..clear()
          ..addAll(parsed.rows);
        _page = parsed.page;
        _totalPages = parsed.totalPages;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _page >= _totalPages) return;
    setState(() => _loadingMore = true);
    try {
      final raw = await widget.session.api.get(
        'staff/audit/all',
        query: _feedQuery(_page + 1),
      );
      if (!mounted) return;
      final parsed = _parseList(raw);
      setState(() {
        _rows.addAll(parsed.rows);
        _page = parsed.page;
        _totalPages = parsed.totalPages;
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

  ({List<Map<String, dynamic>> rows, int page, int totalPages}) _parseList(
    dynamic raw,
  ) {
    final map = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    final rows = map['data'] is List ? map['data'] as List : const [];
    final meta = map['meta'] is Map
        ? Map<String, dynamic>.from(map['meta'] as Map)
        : const {};
    return (
      rows: [
        for (final r in rows)
          if (r is Map) Map<String, dynamic>.from(r),
      ],
      page: (meta['page'] as num?)?.toInt() ?? 1,
      totalPages: (meta['totalPages'] as num?)?.toInt() ?? 1,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Team audit log'),
        actions: [
          IconButton(
            tooltip: 'Refresh audit log',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: ResponsiveLayout.listPadding(context),
          children: [
            PageIntro(
              eyebrow: 'GOVERNANCE & TRAIL',
              title: 'Every action accounted for.',
              subtitle:
                  'Live staff activity at ${widget.session.activeStoreName ?? 'your branch'}.',
            ),
            OfflineBanner(
              api: widget.session.api,
              margin: const EdgeInsets.only(top: 12),
            ),
            const SizedBox(height: 16),
            if (_stats.isNotEmpty) ...[
              IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(
                      child: _AuditStatCard(
                        label: 'Total',
                        value: '${_stats['total'] ?? 0}',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _AuditStatCard(
                        label: 'Voids',
                        value: '${_stats['voided'] ?? 0}',
                        color: colors.danger,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _AuditStatCard(
                        label: 'Refunds',
                        value: '${_stats['refunds'] ?? 0}',
                        color: colors.warning,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _AuditStatCard(
                        label: 'Staff',
                        value: '${_stats['uniqueStaff'] ?? 0}',
                      ),
                    ),
                  ],
                ),
              ),
              if (!_period.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Counts cover ${_period.label.toLowerCase()}.',
                    style: TextStyle(fontSize: 13, color: colors.muted),
                  ),
                ),
              const SizedBox(height: 16),
            ],
            JadeSearchField(
              controller: _search,
              hintText: 'Filter by staff, action or entity',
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
                  for (final (value, label) in _actions) ...[
                    ChoiceChip(
                      label: Text(label),
                      selected: _action == value,
                      showCheckmark: false,
                      onSelected: (_) {
                        setState(() => _action = value);
                        _load();
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_error != null)
              InlineError(message: _error!, onRetry: _load)
            else if (_loading && _rows.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 48),
                child: LoadingState(label: 'Reading audit trail…'),
              )
            else if (_rows.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    children: [
                      const JadeIconBox(Icons.history_toggle_off, size: 52),
                      const SizedBox(height: 12),
                      Text(
                        'No audit records match this filter',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              for (final row in _rows) ...[
                _AuditRowCard(
                  row: row,
                  onTap: () => _openDetail(context, widget.session, row),
                ),
                const SizedBox(height: 10),
              ],
              if (_page < _totalPages)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: OutlinedButton(
                    onPressed: _loadingMore ? null : _loadMore,
                    child: _loadingMore
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Load more events'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

void _openDetail(
  BuildContext context,
  SessionController session,
  Map<String, dynamic> row,
) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _AuditDetailSheet(row: row, session: session),
  );
}

class _AuditStatCard extends StatelessWidget {
  const _AuditStatCard({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final accent = color ?? colors.primary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: accent,
                  fontFeatures: JadeTheme.tabularFigures,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: colors.muted,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuditRowCard extends StatelessWidget {
  const _AuditRowCard({required this.row, this.onTap});
  final Map<String, dynamic> row;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final action = '${row['action'] ?? 'EVENT'}';
    final staff = row['staff'] is Map
        ? Map<String, dynamic>.from(row['staff'] as Map)
        : const <String, dynamic>{};
    final store = row['store'] is Map
        ? Map<String, dynamic>.from(row['store'] as Map)
        : const <String, dynamic>{};
    final first = '${staff['firstName'] ?? ''}';
    final last = '${staff['lastName'] ?? ''}';
    final actor = '$first $last'.trim();
    final entityType = '${row['entityType'] ?? ''}';
    final branchCode = '${store['code'] ?? ''}';
    final isAlert =
        action.contains('VOID') ||
        action.contains('REJECT') ||
        action.contains('DELETE');

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InitialsAvatar(firstName: first, lastName: last, radius: 19),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            actor.isEmpty ? 'System' : actor,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          dateTimeLabel(row['createdAt']),
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.muted,
                            fontFeatures: JadeTheme.tabularFigures,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: (isAlert ? colors.danger : colors.primary)
                                .withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            action.replaceAll('_', ' '),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: isAlert ? colors.danger : colors.primary,
                            ),
                          ),
                        ),
                        if (entityType.isNotEmpty)
                          Text(
                            entityType.replaceAll('_', ' '),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.muted,
                            ),
                          ),
                        if (branchCode.isNotEmpty)
                          Text(
                            '· $branchCode',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: colors.muted,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 18, color: colors.muted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AuditDetailSheet extends StatelessWidget {
  const _AuditDetailSheet({required this.row, required this.session});
  final Map<String, dynamic> row;
  final SessionController session;

  static Map<String, dynamic> _map(dynamic v) =>
      v is Map ? Map<String, dynamic>.from(v) : const <String, dynamic>{};

  /// `audit_logs` stores the payload as `old_data` / `new_data` jsonb.
  /// `metadata` / `details` are accepted for older rows written by hand.
  static Map<String, dynamic> _payload(Map<String, dynamic> row) {
    for (final key in const ['newData', 'metadata', 'details', 'changeset']) {
      final m = _map(row[key]);
      if (m.isNotEmpty) return m;
    }
    return const {};
  }

  static String _humanKey(String key) => key
      .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAll('_', ' ')
      .replaceFirstMapped(RegExp(r'^\w'), (m) => m[0]!.toUpperCase());

  static String _humanValue(String key, dynamic value) {
    if (value == null) return '—';
    if (value is bool) return value ? 'Yes' : 'No';
    final lower = key.toLowerCase();
    if (value is num && lower.contains('pesewas')) return money(value);
    if (value is String &&
        (lower.endsWith('at') || lower.contains('date')) &&
        DateTime.tryParse(value) != null) {
      return dateTimeLabel(value);
    }
    if (value is List) {
      return value.isEmpty ? 'None' : '${value.length} entries';
    }
    if (value is Map) return '${value.length} fields';
    return '$value';
  }

  /// A short device label instead of a 200-character user-agent string.
  static String _device(String ua) {
    if (ua.isEmpty) return '';
    final os = ua.contains('iPhone') || ua.contains('iPad')
        ? 'iOS'
        : ua.contains('Android')
        ? 'Android'
        : ua.contains('Mac OS')
        ? 'macOS'
        : ua.contains('Windows')
        ? 'Windows'
        : ua.startsWith('Dart')
        ? 'Manager app'
        : 'Other';
    final client = ua.contains('Dart')
        ? 'JadeXpress app'
        : ua.contains('Edg/')
        ? 'Edge'
        : ua.contains('Chrome')
        ? 'Chrome'
        : ua.contains('Safari')
        ? 'Safari'
        : ua.contains('Firefox')
        ? 'Firefox'
        : 'Browser';
    return '$client · $os';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final action = '${row['action'] ?? 'EVENT'}';
    final staff = _map(row['staff']);
    final store = _map(row['store']);
    final actor = '${staff['firstName'] ?? ''} ${staff['lastName'] ?? ''}'
        .trim();
    final before = _map(row['oldData']);
    final after = _payload(row);
    final entityType = '${row['entityType'] ?? ''}'.toLowerCase();
    final entityId = '${row['entityId'] ?? ''}';
    final isAlert =
        action.contains('VOID') ||
        action.contains('REJECT') ||
        action.contains('DELETE');

    // Keys that changed between old_data and new_data render as a diff; the
    // rest of new_data renders as plain facts.
    final changed = <String>{
      for (final k in {...before.keys, ...after.keys})
        if (before.containsKey(k) && '${before[k]}' != '${after[k]}') k,
    };
    final facts = {
      for (final e in after.entries)
        if (!changed.contains(e.key)) e.key: e.value,
    };

    Future<void> openLinked() async {
      try {
        if (entityType.contains('sale')) {
          await openSaleReceipt(context, session, entityId);
        } else if (entityType.contains('product')) {
          await openManagementDetail(
            context: context,
            session: session,
            endpoint: 'inventory/products',
            row: {'id': entityId, ...after},
          );
        }
      } on ApiException catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.message)));
        }
      }
    }

    final canLink =
        entityId.isNotEmpty &&
        !action.contains('DELETE') &&
        (entityType.contains('sale') || entityType.contains('product'));

    return SheetScaffold(
      eyebrow: 'AUDIT EVENT',
      title: action.replaceAll('_', ' '),
      icon: Icons.history_rounded,
      leading: InitialsAvatar(
        firstName: staff['firstName']?.toString(),
        lastName: staff['lastName']?.toString(),
        radius: 22,
      ),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: (isAlert ? colors.danger : colors.primary).withValues(
              alpha: 0.07,
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(
                isAlert ? Icons.gpp_maybe_outlined : Icons.verified_outlined,
                color: isAlert ? colors.danger : colors.primary,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${actor.isEmpty ? 'System' : actor} · '
                  '${dateTimeLabel(row['createdAt'] ?? row['created_at'])}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        const SectionLabel('WHO & WHERE'),
        DetailRow(label: 'Actor', value: actor.isEmpty ? 'System' : actor),
        DetailRow(
          label: 'Role',
          value: '${staff['role'] ?? ''}'.replaceAll('_', ' '),
        ),
        DetailRow(
          label: 'Branch',
          value: [
            '${store['code'] ?? ''}',
            '${store['name'] ?? ''}',
          ].where((s) => s.isNotEmpty).join(' — '),
        ),
        DetailRow(label: 'IP address', value: '${row['ipAddress'] ?? ''}'),
        DetailRow(label: 'Device', value: _device('${row['userAgent'] ?? ''}')),
        const SectionLabel('RECORD'),
        DetailRow(
          label: 'Entity',
          value: '${row['entityType'] ?? ''}'.replaceAll('_', ' '),
        ),
        DetailRow(label: 'Reference', value: entityId),
        if (canLink)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
              onPressed: openLinked,
              icon: Icon(
                entityType.contains('sale')
                    ? Icons.receipt_long_outlined
                    : Icons.inventory_2_outlined,
                size: 18,
              ),
              label: Text(
                entityType.contains('sale')
                    ? 'Open the receipt'
                    : 'Open the product',
              ),
            ),
          ),
        if (changed.isNotEmpty) ...[
          const SectionLabel('WHAT CHANGED'),
          for (final key in changed)
            _ChangeRow(
              label: _humanKey(key),
              before: _humanValue(key, before[key]),
              after: _humanValue(key, after[key]),
            ),
        ],
        if (facts.isNotEmpty) ...[
          SectionLabel(changed.isEmpty ? 'EVENT DETAILS' : 'OTHER DETAILS'),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: colors.surfaceAlt,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                for (final e in facts.entries)
                  DetailRow(
                    label: _humanKey(e.key),
                    value: _humanValue(e.key, e.value),
                  ),
              ],
            ),
          ),
        ],
        if (changed.isEmpty && facts.isEmpty)
          const EmptyHint('This event carries no extra payload.'),
      ],
    );
  }
}

class _ChangeRow extends StatelessWidget {
  const _ChangeRow({
    required this.label,
    required this.before,
    required this.after,
  });

  final String label;
  final String before;
  final String after;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: colors.muted, fontSize: 13)),
          const SizedBox(height: 4),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                before,
                style: TextStyle(
                  color: colors.danger,
                  decoration: TextDecoration.lineThrough,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Icon(Icons.arrow_forward_rounded, size: 16, color: colors.muted),
              Text(
                after,
                style: TextStyle(
                  color: colors.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
