import 'package:material_ui/material_ui.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../alerts/alerts_page.dart';
import '../audit/audit_logs_page.dart';
import '../branches/branches_page.dart';
import '../drafts/drafts_page.dart';
import '../finance/finance_workspace.dart';
import '../management/management_workspace.dart';
import '../payments/rail_status_page.dart';
import '../profile/profile_page.dart';
import '../reports/reports_page.dart';

/// The drawer is a command board, not a menu of look-alike cards: one identity
/// card that opens the profile, the three tabs of the daily loop as a single
/// segmented block, then everything else as a compact 2-up launcher grid.
class WorkspaceDrawer extends StatelessWidget {
  const WorkspaceDrawer({
    super.key,
    required this.session,
    required this.onSelectTab,
    required this.onBranchSwitched,
    required this.currentIndex,
    required this.pendingCount,
  });

  final SessionController session;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onBranchSwitched;
  final int currentIndex;
  final int pendingCount;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final staff = session.staff;
    final roleLevel = staff?.roleLevel ?? 0;

    // Ordered by how often the owner and managers reach for them.
    final tools = <_Tool>[
      if (roleLevel >= 3)
        _Tool(
          icon: Icons.analytics_outlined,
          label: 'Analytics',
          hint: 'Revenue, top SKUs and the cashier leaderboard',
          onTap: () => _push(context, ReportsPage(session: session)),
        ),
      _Tool(
        icon: Icons.inventory_2_outlined,
        label: 'Inventory',
        hint: 'Products, pricing, categories and stock risk',
        onTap: () => _push(
          context,
          ManagementWorkspace(
            session: session,
            initialSection: ManagementSection.inventory,
          ),
        ),
      ),
      _Tool(
        icon: Icons.local_shipping_outlined,
        label: 'Suppliers',
        hint: 'Directory, terms and procurement records',
        onTap: () => _push(
          context,
          ManagementWorkspace(
            session: session,
            initialSection: ManagementSection.suppliers,
          ),
        ),
      ),
      _Tool(
        icon: Icons.payments_outlined,
        label: 'Finance',
        hint: 'Accounting, ledger, tax and collections',
        onTap: () => _push(context, FinanceWorkspace(session: session)),
      ),
      _Tool(
        icon: Icons.badge_outlined,
        label: 'Team & access',
        hint: 'Staff roles, branches and PIN onboarding',
        onTap: () => _push(
          context,
          ManagementWorkspace(
            session: session,
            initialSection: ManagementSection.staff,
          ),
        ),
      ),
      if (roleLevel >= 4)
        _Tool(
          icon: Icons.verified_user_outlined,
          label: 'Audit log',
          hint: 'Voids, refunds, logins and branch switches',
          onTap: () => _push(context, AuditLogsPage(session: session)),
        ),
      _Tool(
        icon: Icons.notifications_none_rounded,
        label: 'Alerts',
        hint: 'Low stock, payables and operational signals',
        onTap: () => _push(context, AlertsPage(session: session)),
      ),
      _Tool(
        icon: Icons.storefront_outlined,
        label: 'Branches',
        hint: 'Switch or inspect branch performance',
        onTap: () => _openBranches(context),
      ),
    ];

    return Drawer(
      width: 326,
      backgroundColor: colors.background,
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 22),
          children: [
            _IdentityCard(
              staff: staff,
              branch: session.activeStoreName ?? 'Branch',
              pendingCount: pendingCount,
              onOpenProfile: () =>
                  _push(context, ProfilePage(session: session)),
              onOpenApprovals: () => _select(context, 1),
            ),
            const SizedBox(height: 14),
            _PrimaryGroup(
              items: [
                _PrimaryItem(
                  icon: Icons.dashboard_outlined,
                  label: 'Overview',
                  hint: 'Live sales pulse and charts',
                  selected: currentIndex == 0,
                  onTap: () => _select(context, 0),
                ),
                _PrimaryItem(
                  icon: Icons.task_alt_outlined,
                  label: 'Approvals',
                  hint: 'EOD, refunds, POs, expenses',
                  badge: pendingCount,
                  selected: currentIndex == 1,
                  onTap: () => _select(context, 1),
                ),
                _PrimaryItem(
                  icon: Icons.receipt_long_outlined,
                  label: 'Sales ledger',
                  selected: currentIndex == 2,
                  onTap: () => _select(context, 2),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const _SectionLabel('TOOLS'),
            LayoutBuilder(
              builder: (context, constraints) {
                const gap = 10.0;
                final tileWidth = (constraints.maxWidth - gap) / 2;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final tool in tools)
                      SizedBox(
                        width: tileWidth,
                        child: _ToolTile(tool: tool),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            ValueListenableBuilder<int>(
              valueListenable: session.api.draftCount,
              builder: (context, count, _) => _FooterRow(
                icon: Icons.outbox_outlined,
                label: 'Offline drafts',
                badge: count,
                onTap: () => _push(context, DraftsPage(session: session)),
              ),
            ),
            _FooterRow(
              icon: Icons.account_balance_outlined,
              label: 'Payment rail',
              onTap: () => _push(context, RailStatusPage(session: session)),
            ),
            _FooterRow(
              icon: Icons.person_outline_rounded,
              label: 'Profile & security',
              onTap: () => _push(context, ProfilePage(session: session)),
            ),
            const SizedBox(height: 14),
            Center(
              child: Text(
                'JADEXPRESS EXECUTIVE\none ledger · every branch · your palm',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.6,
                  color: colors.muted,
                  letterSpacing: 0.9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _select(BuildContext context, int index) {
    Navigator.pop(context);
    onSelectTab(index);
  }

  void _push(BuildContext context, Widget page) {
    Navigator.pop(context);
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _openBranches(BuildContext context) async {
    Navigator.pop(context);
    final switched = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => BranchesPage(session: session)),
    );
    if (switched == true) onBranchSwitched();
  }
}

// ── Identity ────────────────────────────────────────────────────────────────

/// Who you are, which branch you are standing in, and what is waiting on you.
/// The whole card opens the profile; the gold strip jumps to Approvals.
class _IdentityCard extends StatelessWidget {
  const _IdentityCard({
    required this.staff,
    required this.branch,
    required this.pendingCount,
    required this.onOpenProfile,
    required this.onOpenApprovals,
  });

  final StaffMember? staff;
  final String branch;
  final int pendingCount;
  final VoidCallback onOpenProfile;
  final VoidCallback onOpenApprovals;

  @override
  Widget build(BuildContext context) {
    final hasPending = pendingCount > 0;
    return Semantics(
      button: true,
      label: 'Profile and security for ${staff?.fullName ?? 'signed in staff'}',
      child: Container(
        decoration: BoxDecoration(
          gradient: JadeTheme.executiveGradient,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: JadeTheme.jadeDeep.withValues(alpha: 0.16),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: onOpenProfile,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const BrandLockup(onDark: true, markSize: 32),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      InitialsAvatar(
                        firstName: staff?.firstName,
                        lastName: staff?.lastName,
                        radius: 23,
                        onDark: true,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              staff?.fullName ?? 'Signed in',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 16.5,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${staff?.roleLabel ?? 'Management'} · $branch',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.70),
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        height: 28,
                        width: 28,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Material(
                    color: hasPending
                        ? JadeTheme.goldSoft.withValues(alpha: 0.18)
                        : Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(13),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(13),
                      onTap: hasPending ? onOpenApprovals : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              hasPending
                                  ? Icons.notifications_active_outlined
                                  : Icons.verified_rounded,
                              size: 15,
                              color: JadeTheme.goldSoft,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                hasPending
                                    ? '$pendingCount decisions need attention'
                                    : 'Nothing is waiting on you',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (hasPending)
                              const Icon(
                                Icons.arrow_forward_rounded,
                                size: 14,
                                color: JadeTheme.goldSoft,
                              ),
                          ],
                        ),
                      ),
                    ),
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

// ── Primary tabs ────────────────────────────────────────────────────────────

class _PrimaryItem {
  const _PrimaryItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.hint,
    this.selected = false,
    this.badge = 0,
  });

  final IconData icon;
  final String label;

  /// One quiet line under the label. Only the two tabs a first-week manager
  /// has to learn carry one — the rest of the drawer stays scannable.
  final String? hint;
  final VoidCallback onTap;
  final bool selected;
  final int badge;
}

/// The three tabs share one surface, so the drawer reads as "where you are"
/// rather than three more destinations.
class _PrimaryGroup extends StatelessWidget {
  const _PrimaryGroup({required this.items});

  final List<_PrimaryItem> items;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.only(left: 15),
                child: Container(height: 1, color: colors.line),
              ),
            _PrimaryRow(item: items[i]),
          ],
        ],
      ),
    );
  }
}

class _PrimaryRow extends StatelessWidget {
  const _PrimaryRow({required this.item});

  final _PrimaryItem item;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final selected = item.selected;
    final foreground = selected ? colors.onPrimaryContainer : colors.text;
    final hintColor = selected
        ? colors.onPrimaryContainer.withValues(alpha: 0.72)
        : colors.muted;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        // The highlight eases between destinations instead of snapping, so the
        // drawer reads as one moving cursor when the tab changes.
        animationDuration: const Duration(milliseconds: 220),
        color: selected ? colors.primaryContainer : Colors.transparent,
        child: InkWell(
          onTap: item.onTap,
          // A hinted row may grow instead of clipping when the phone is set to
          // a large font size; unhinted rows stay exactly 52dp.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 14,
                vertical: item.hint == null ? 0 : 9,
              ),
              child: Row(
                children: [
                  Icon(
                    item.icon,
                    size: 19,
                    color: selected
                        ? colors.onPrimaryContainer
                        : colors.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: selected
                                ? FontWeight.w800
                                : FontWeight.w600,
                            letterSpacing: -0.1,
                            color: foreground,
                          ),
                        ),
                        if (item.hint != null)
                          Text(
                            item.hint!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.25,
                              fontWeight: FontWeight.w500,
                              color: hintColor,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (item.badge > 0) _CountPill(count: item.badge),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.centerLeft,
                    child: selected
                        ? Padding(
                            padding: const EdgeInsets.only(left: 9),
                            child: Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: foreground,
                            ),
                          )
                        : const SizedBox.shrink(),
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

// ── Tools launcher ──────────────────────────────────────────────────────────

class _Tool {
  const _Tool({
    required this.icon,
    required this.label,
    required this.hint,
    required this.onTap,
  });

  final IconData icon;
  final String label;

  /// Full description for screen readers and tooltips — kept off the tile so
  /// the grid stays scannable at a glance.
  final String hint;
  final VoidCallback onTap;
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({required this.tool});

  final _Tool tool;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Semantics(
      button: true,
      label: '${tool.label}. ${tool.hint}',
      child: Tooltip(
        message: tool.hint,
        child: Material(
          color: colors.surface,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: tool.onTap,
            child: Container(
              height: 78,
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  JadeIconBox(
                    tool.icon,
                    size: 30,
                    background: colors.primaryContainer,
                    color: colors.primary,
                  ),
                  const Spacer(),
                  Text(
                    tool.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.1,
                    ),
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

// ── Shared bits ─────────────────────────────────────────────────────────────

class _CountPill extends StatelessWidget {
  const _CountPill({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: JadeTheme.gold,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$count',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          height: 1.2,
          fontFeatures: JadeTheme.tabularFigures,
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.4,
              color: colors.muted,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Container(height: 1, color: colors.line)),
        ],
      ),
    );
  }
}

/// Low-frequency destinations, deliberately quieter than the tiles above.
class _FooterRow extends StatelessWidget {
  const _FooterRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Count of queued offline drafts; zero hides the pill.
  final int badge;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: badge > 0 ? colors.primary : colors.muted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colors.text,
                    ),
                  ),
                ),
                if (badge > 0) _CountPill(count: badge),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 16, color: colors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
