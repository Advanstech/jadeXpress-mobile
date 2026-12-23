import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/visuals.dart';
import '../management/detail_sheets.dart';
import '../approvals/approvals_repository.dart';

/// Operational awareness centre. This is intentionally honest in-app alerting:
/// device push requires server-side notification registration and APNs/FCM keys.
class AlertsPage extends StatefulWidget {
  const AlertsPage({super.key, required this.session});
  final SessionController session;

  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _kpis = const {};
  List<Map<String, dynamic>> _feed = const [];
  int _pending = 0;
  bool _pendingIncomplete = false;

  int _feedDisplayLimit = 15;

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
        widget.session.api.get('dashboard/live-feed', query: {'limit': 100}),
        ApprovalsRepository(widget.session.api).loadPendingResult(),
      ]);
      if (!mounted) return;
      final approvals = results[2] as ApprovalsResult;
      setState(() {
        _kpis = results[0] is Map
            ? Map<String, dynamic>.from(results[0] as Map)
            : const {};
        _feed = results[1] is List
            ? (results[1] as List)
                  .whereType<Map>()
                  .map((r) => Map<String, dynamic>.from(r))
                  .toList()
            : const [];
        _pending = approvals.items.length;
        _pendingIncomplete = approvals.incomplete;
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
    final colors = context.jadeColors;
    final inventory = _kpis['inventory'] is Map
        ? Map<String, dynamic>.from(_kpis['inventory'] as Map)
        : const <String, dynamic>{};
    final finance = _kpis['finance'] is Map
        ? Map<String, dynamic>.from(_kpis['finance'] as Map)
        : const <String, dynamic>{};
    final urgent = _feed
        .where(
          (item) =>
              item['severity'] == 'critical' || item['severity'] == 'warning',
        )
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Alerts & follow-ups')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: ResponsiveLayout.listPadding(context),
          children: [
            const PageIntro(
              eyebrow: 'ALWAYS-ON AWARENESS',
              title: 'What needs you now.',
              subtitle: 'Approvals, stock risk, supplier pressure and live operational signals.',
            ),
            OfflineBanner(
              api: widget.session.api,
              margin: const EdgeInsets.only(top: 12),
            ),
            const SizedBox(height: 18),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            if (_error != null)
              InlineError(message: _error!, onRetry: _load)
            else ...[
              _AlertHero(
                count: urgent.length + _pending,
                approvalsIncomplete: _pendingIncomplete,
              ),
              const SizedBox(height: 16),
              JadeMetricRow(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 13,
                ),
                children: [
                  _AlertMetric(
                    icon: Icons.approval_outlined,
                    label: 'Decisions',
                    value: _pendingIncomplete ? '$_pending+' : '$_pending',
                    caption: _pendingIncomplete
                        ? 'queues not fully read'
                        : 'waiting approval',
                  ),
                  _AlertMetric(
                    icon: Icons.inventory_2_outlined,
                    label: 'Low stock',
                    value: '${inventory['lowStockProducts'] ?? 0}',
                    caption: 'below reorder',
                    color: colors.warning,
                  ),
                  _AlertMetric(
                    icon: Icons.account_balance_outlined,
                    label: 'Overdue',
                    value: '${finance['overduePayablesCount'] ?? 0}',
                    caption: 'supplier balances',
                    color: colors.danger,
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Stock attention',
                subtitle:
                    'Healthy SKUs against reorder floors and active alerts',
              ),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: _StockAttentionDonut(inventory: inventory),
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                'Signals & follow-ups',
                subtitle: 'Most recent operational events first',
              ),
              const SizedBox(height: 10),
              if (_feed.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Text(
                      'No operational signals yet.',
                      style: TextStyle(color: colors.muted),
                    ),
                  ),
                )
              else ...[
                for (final item in _feed.take(_feedDisplayLimit))
                  _FeedTile(
                    item: item,
                    onTap: () => _openAlertDetail(context, item),
                  ),
                if (_feed.length > _feedDisplayLimit)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: OutlinedButton(
                      onPressed: () => setState(() => _feedDisplayLimit += 15),
                      child: Text(
                        'Show more  ·  '
                        '$_feedDisplayLimit of ${_feed.length} signals',
                      ),
                    ),
                  )
                else if (_feed.length > 15)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Center(
                      child: Text(
                        'All ${_feed.length} signals shown',
                        style: TextStyle(fontSize: 13, color: colors.muted),
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 22),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.notifications_active_outlined,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 11),
                    const Expanded(
                      child: Text(
                        'In-app alerts are live. Native background push still needs APNs/FCM device registration on the API so alerts arrive when the app is closed.',
                        style: TextStyle(fontSize: 13, height: 1.45),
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

void _openAlertDetail(BuildContext context, Map<String, dynamic> item) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _AlertDetailSheet(item: item),
  );
}

class _AlertHero extends StatelessWidget {
  const _AlertHero({required this.count, this.approvalsIncomplete = false});
  final int count;
  final bool approvalsIncomplete;

  @override
  Widget build(BuildContext context) {
    final unknown = count == 0 && approvalsIncomplete;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: JadeTheme.executiveGradient,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          JadeIconBox(
            unknown
                ? Icons.wifi_off_rounded
                : Icons.notifications_active_outlined,
            size: 52,
            background: const Color(0x33FFFFFF),
            color: JadeTheme.goldSoft,
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  unknown
                      ? 'Not confirmed clear'
                      : count == 0
                      ? 'All clear'
                      : '$count active follow-up${count == 1 ? '' : 's'}${approvalsIncomplete ? '+' : ''}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  unknown
                      ? 'Offline — approval queues could not be read.'
                      : count == 0
                      ? 'Nothing urgent is waiting right now.'
                      : 'Review the items below before close of business.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AlertMetric extends StatelessWidget {
  const _AlertMetric({
    required this.icon,
    required this.label,
    required this.value,
    required this.caption,
    this.color,
  });
  final IconData icon;
  final String label;
  final String value;
  final String caption;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final accent = color ?? colors.primary;
    // Bare content: [JadeMetricRow] owns the card and the shared padding.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: accent, size: 20),
        const SizedBox(height: 11),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: accent,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(
          caption,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, color: colors.muted, height: 1.3),
        ),
      ],
    );
  }
}

class _FeedTile extends StatelessWidget {
  const _FeedTile({required this.item, this.onTap});
  final Map<String, dynamic> item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final severity = '${item['severity'] ?? 'info'}';
    final color = severity == 'critical'
        ? colors.danger
        : severity == 'warning'
        ? colors.warning
        : colors.primary;
    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.10),
          child: Icon(
            severity == 'critical'
                ? Icons.priority_high_rounded
                : severity == 'warning'
                ? Icons.warning_amber_rounded
                : Icons.bolt_outlined,
            color: color,
            size: 20,
          ),
        ),
        title: Text(
          '${item['text'] ?? 'Operational event'}',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            dateTimeLabel('${item['createdAt'] ?? ''}'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        trailing: item['amountPesewas'] == null
            ? null
            : Text(
                money(item['amountPesewas']),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontFeatures: JadeTheme.tabularFigures,
                ),
              ),
      ),
    );
  }
}

class _AlertDetailSheet extends StatelessWidget {
  const _AlertDetailSheet({required this.item});
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final severity = '${item['severity'] ?? 'info'}';
    final color = severity == 'critical'
        ? colors.danger
        : severity == 'warning'
        ? colors.warning
        : colors.primary;
    final extras = item.entries
        .where(
          (e) =>
              !const {
                'text',
                'severity',
                'createdAt',
                'amountPesewas',
              }.contains(e.key) &&
              e.value != null &&
              e.value is! Map &&
              e.value is! List,
        )
        .toList();

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: color.withValues(alpha: 0.10),
                  child: Icon(
                    severity == 'critical'
                        ? Icons.priority_high_rounded
                        : severity == 'warning'
                        ? Icons.warning_amber_rounded
                        : Icons.bolt_outlined,
                    color: color,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'OPERATIONAL SIGNAL',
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
              '${item['text'] ?? 'Operational event'}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 14),
            DetailRow(label: 'Severity', value: severity),
            DetailRow(
              label: 'Raised',
              value: dateTimeLabel('${item['createdAt'] ?? ''}'),
            ),
            if (item['amountPesewas'] != null)
              DetailRow(label: 'Amount', value: money(item['amountPesewas'])),
            for (final e in extras)
              DetailRow(label: e.key, value: '${e.value}'),
            if (severity == 'critical' || severity == 'warning')
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: InlineError(
                  title: 'Needs attention today',
                  message: severity == 'critical'
                      ? 'This is a critical signal — review it before close of business and resolve the underlying record.'
                      : 'This is a warning signal — it is not blocking trade, but it should be reviewed soon.',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Donut of the catalogue's stock posture: healthy SKUs, those at or below
/// their reorder floor, and those carrying an active alert. Values come from
/// the dashboard KPI payload, so the figure matches the Overview ring exactly.
class _StockAttentionDonut extends StatelessWidget {
  const _StockAttentionDonut({required this.inventory});

  final Map<String, dynamic> inventory;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final total = (inventory['totalProducts'] as num?)?.toInt() ?? 0;
    final low = (inventory['lowStockProducts'] as num?)?.toInt() ?? 0;
    final alerts = (inventory['stockAlerts'] as num?)?.toInt() ?? 0;
    final health = (inventory['stockHealthIndex'] as num?)?.toInt() ?? 0;
    final healthy = (total - low).clamp(0, total);

    if (total == 0) {
      return Text(
        'Stock posture appears once products are tracked.',
        style: TextStyle(color: colors.muted, fontSize: 13),
      );
    }

    return DonutChart(
      slices: [
        DonutSlice(label: 'Healthy', value: healthy, color: colors.primary),
        DonutSlice(label: 'Low stock', value: low, color: JadeTheme.gold),
        DonutSlice(label: 'Alerted', value: alerts, color: colors.danger),
      ],
      centreValue: '$health%',
      centreLabel: 'STOCK HEALTH',
      size: 148,
    );
  }
}
