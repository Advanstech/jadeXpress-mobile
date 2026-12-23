import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/money_text.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';

/// Branch overview for owners and managers. Managers see the same numbers but
/// cannot switch the active branch — the API restricts `X-Store-Id` to
/// owner/root/super_admin.
class BranchesPage extends StatefulWidget {
  const BranchesPage({super.key, required this.session});

  final SessionController session;

  @override
  State<BranchesPage> createState() => _BranchesPageState();
}

class _BranchesPageState extends State<BranchesPage> {
  List<Map<String, dynamic>>? _rows;
  String? _error;
  String? _switchingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final raw = await widget.session.api.get('branches');
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final row in (raw is List ? raw : const []))
            if (row is Map) Map<String, dynamic>.from(row),
        ];
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _select(Map<String, dynamic> row) async {
    final branch = Branch.fromJson(row);
    if (branch.id == widget.session.activeStoreId || _switchingId != null) {
      return;
    }
    if (!(widget.session.staff?.canSwitchBranches ?? false)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Only the owner can switch branches.')),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(
          Icons.storefront_outlined,
          color: context.jadeColors.primary,
        ),
        title: Text('Switch to ${branch.name}?'),
        content: const Text(
          'Overview, approvals, sales and stock will now show this branch. The switch is written to the audit log.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay here'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Switch branch'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _switchingId = branch.id);
    try {
      await widget.session.switchBranch(branch);
      if (!mounted) return;
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _switchingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final canSwitch = widget.session.staff?.canSwitchBranches ?? false;
    final rows = _rows;
    final networkToday = (rows ?? const []).fold<num>(
      0,
      (s, b) => s + (pickAmount(b, ['todaySalesRevenuePesewas']) ?? 0),
    );
    final networkRetail = (rows ?? const []).fold<num>(
      0,
      (s, b) => s + (pickAmount(b, ['totalRetailValuePesewas']) ?? 0),
    );
    final networkUnits = (rows ?? const []).fold<num>(
      0,
      (s, b) => s + (pickAmount(b, ['totalStockUnits']) ?? 0),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Branch network'),
        actions: [
          IconButton(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh branches',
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
              eyebrow: 'YOUR NETWORK',
              title: 'Every branch, one view.',
              subtitle: canSwitch
                  ? 'Compare performance, then tap a branch to make it active.'
                  : 'Compare branch performance. Your role has read-only access.',
            ),
            OfflineBanner(
              api: widget.session.api,
              margin: const EdgeInsets.only(top: 12),
            ),
            const SizedBox(height: 18),
            if (_error != null)
              InlineError(message: _error!, onRetry: _load)
            else if (rows == null)
              const Padding(
                padding: EdgeInsets.only(top: 50),
                child: LoadingState(label: 'Comparing your branches…'),
              )
            else if (rows.isEmpty)
              const _NoBranches()
            else ...[
              if (rows.length > 1) ...[
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: JadeTheme.executiveGradient,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'NETWORK TOTALS',
                        style: TextStyle(
                          color: JadeTheme.goldSoft,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _NetworkStat(
                            label: 'Today',
                            amountPesewas: networkToday,
                          ),
                          _NetworkStat(
                            label: 'Retail stock',
                            amountPesewas: networkRetail,
                          ),
                          _NetworkStat(
                            label: 'Units',
                            value: '${networkUnits.toInt()}',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              for (final row in rows) ...[
                _BranchCard(
                  row: row,
                  isActive: '${row['id']}' == widget.session.activeStoreId,
                  canSwitch: canSwitch,
                  busy: _switchingId == '${row['id']}',
                  onTap: () => _select(row),
                ),
                const SizedBox(height: 14),
              ],
            ],
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  size: 14,
                  color: colors.muted,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Branch switches are authenticated and audited.',
                    style: TextStyle(color: colors.muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NetworkStat extends StatelessWidget {
  const _NetworkStat({
    required this.label,
    this.value = '',
    this.amountPesewas,
  });
  final String label;
  final String value;
  final num? amountPesewas;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      color: Colors.white,
      fontSize: 17,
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
          const SizedBox(height: 3),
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

class _BranchCard extends StatelessWidget {
  const _BranchCard({
    required this.row,
    required this.isActive,
    required this.canSwitch,
    required this.busy,
    required this.onTap,
  });

  final Map<String, dynamic> row;
  final bool isActive;
  final bool canSwitch;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final status = '${row['status'] ?? ''}';
    final city = pickString(row, ['city']);
    final units = pickAmount(row, ['totalStockUnits']);
    final skus = pickAmount(row, ['totalProducts']);
    final retail = pickAmount(row, ['totalRetailValuePesewas']);
    final cost = pickAmount(row, ['totalStockValuePesewas']);
    final staff = pickAmount(row, ['staffCount']);
    final revenue = pickAmount(row, ['todaySalesRevenuePesewas']);
    final salesCount = pickAmount(row, ['todaySalesCount'])?.toInt();
    final inbound = pickAmount(row, ['activeInboundTransfers']) ?? 0;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(
          color: isActive ? colors.primary : colors.line,
          width: isActive ? 1.6 : 1,
        ),
      ),
      child: InkWell(
        onTap: busy ? null : onTap,
        child: Column(
          children: [
            if (isActive)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 7),
                color: colors.primaryContainer,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.check_circle,
                      size: 13,
                      color: colors.onPrimaryContainer,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'CURRENTLY VIEWING',
                      style: TextStyle(
                        color: colors.onPrimaryContainer,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        height: 48,
                        width: 48,
                        decoration: BoxDecoration(
                          gradient: isActive ? JadeTheme.heroGradient : null,
                          color: isActive ? null : colors.primaryContainer,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${row['code'] ?? ''}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: isActive
                                ? Colors.white
                                : colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${row['name'] ?? 'Branch'}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 17,
                              ),
                            ),
                            if (city != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                city,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: colors.muted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!isActive) StatusChip(status: status, compact: true),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _metric(
                          context,
                          salesCount != null
                              ? 'Today ($salesCount sales)'
                              : 'Today’s sales',
                          amountPesewas: revenue,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _metric(
                          context,
                          skus != null
                              ? 'Stock (${skus.toInt()} SKUs)'
                              : 'Stock on hand',
                          value: units == null ? '—' : '${units.toInt()} units',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _metric(
                          context,
                          cost != null
                              ? 'Retail (cost ${compactMoney(cost)})'
                              : 'Retail value',
                          amountPesewas: retail,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _metric(
                          context,
                          'Active team',
                          value: staff == null ? '—' : '${staff.toInt()} staff',
                        ),
                      ),
                    ],
                  ),
                  if (inbound > 0) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: colors.warning.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.swap_horiz, size: 17),
                          const SizedBox(width: 8),
                          Text(
                            '$inbound incoming transfer${inbound == 1 ? '' : 's'}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (!isActive) ...[
                    const SizedBox(height: 15),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (busy)
                          const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else ...[
                          Text(
                            canSwitch ? 'Switch to this branch' : 'Read-only',
                            style: TextStyle(
                              color: colors.primary,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            canSwitch
                                ? Icons.arrow_forward_rounded
                                : Icons.lock_outline,
                            size: 15,
                            color: colors.primary,
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(
    BuildContext context,
    String label, {
    String value = '',
    num? amountPesewas,
  }) {
    final colors = context.jadeColors;
    const valueStyle = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w800,
      fontFeatures: JadeTheme.tabularFigures,
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: colors.muted),
          ),
          const SizedBox(height: 4),
          if (amountPesewas != null)
            MoneyText(amountPesewas, style: valueStyle)
          else
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, maxLines: 1, style: valueStyle),
            ),
        ],
      ),
    );
  }
}

class _NoBranches extends StatelessWidget {
  const _NoBranches();

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            const JadeIconBox(Icons.storefront_outlined, size: 62),
            const SizedBox(height: 16),
            const Text(
              'No branches yet',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Create the first branch from the web admin.',
              style: TextStyle(color: colors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
