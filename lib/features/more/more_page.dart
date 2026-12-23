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

/// The wider live management workspace. Executive analytics, audit logs,
/// branches, and operations are organised cleanly by leadership role.
class MorePage extends StatelessWidget {
  const MorePage({
    super.key,
    required this.session,
    required this.onBranchSwitched,
  });

  final SessionController session;
  final VoidCallback onBranchSwitched;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final staff = session.staff;
    final roleLevel = staff?.roleLevel ?? 0;
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1.0)
        .clamp(1.0, 1.4);

    final tiles = <_TileSpec>[
      if (roleLevel >= 3)
        _TileSpec(
          icon: Icons.analytics_outlined,
          title: 'Analytics',
          subtitle: 'Period revenue, top SKUs & cashiers',
          badge: 'EXEC',
          onTap: () => _open(context, ReportsPage(session: session)),
        ),
      if (roleLevel >= 4)
        _TileSpec(
          icon: Icons.verified_user_outlined,
          title: 'Audit log',
          subtitle: 'Voids, refunds & staff activity',
          badge: 'EXEC',
          onTap: () => _open(context, AuditLogsPage(session: session)),
        ),
      _TileSpec(
        icon: Icons.inventory_2_outlined,
        title: 'Inventory',
        subtitle: 'Products, prices & audited stock',
        onTap: () => _open(
          context,
          ManagementWorkspace(
            session: session,
            initialSection: ManagementSection.inventory,
          ),
        ),
      ),
      _TileSpec(
        icon: Icons.local_shipping_outlined,
        title: 'Suppliers',
        subtitle: 'Directory, terms & commitments',
        onTap: () => _open(
          context,
          ManagementWorkspace(
            session: session,
            initialSection: ManagementSection.suppliers,
          ),
        ),
      ),
      _TileSpec(
        icon: Icons.payments_outlined,
        title: 'Finance',
        subtitle: 'Payables, P&L, tax & ledger',
        onTap: () => _open(context, FinanceWorkspace(session: session)),
      ),
      _TileSpec(
        icon: Icons.badge_outlined,
        title: 'Users',
        subtitle: 'Staff, roles & access',
        onTap: () => _open(
          context,
          ManagementWorkspace(
            session: session,
            initialSection: ManagementSection.staff,
          ),
        ),
      ),
      _TileSpec(
        icon: Icons.receipt_long_outlined,
        title: 'Expenses',
        subtitle: 'Operating spend & approval',
        onTap: () => _open(
          context,
          ManagementWorkspace(
            session: session,
            initialSection: ManagementSection.expenses,
          ),
        ),
      ),
      _TileSpec(
        icon: Icons.notifications_active_outlined,
        title: 'Alerts',
        subtitle: 'Follow-ups & operational risk',
        onTap: () => _open(context, AlertsPage(session: session)),
      ),
      _TileSpec(
        icon: Icons.storefront_outlined,
        title: 'Branches',
        subtitle: staff?.canSwitchBranches == true
            ? 'Switch active trading branch'
            : 'Compare branch performance',
        onTap: () async {
          final switched = await Navigator.push<bool>(
            context,
            MaterialPageRoute(builder: (_) => BranchesPage(session: session)),
          );
          if (switched == true) onBranchSwitched();
        },
      ),
      _TileSpec(
        icon: Icons.account_balance_outlined,
        title: 'Payment rail',
        subtitle: 'Stanbic provisioning status',
        onTap: () => _open(context, RailStatusPage(session: session)),
      ),
      _TileSpec(
        icon: Icons.person_outline_rounded,
        title: 'Profile',
        subtitle: 'Identity, theme & security',
        onTap: () => _open(context, ProfilePage(session: session)),
      ),
    ];

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: ResponsiveLayout.listPadding(
        context,
        top: 18,
        bottom: 34,
        includeBottomSafeArea: false,
      ),
      children: [
        const PageIntro(
          eyebrow: 'ENTERPRISE WORKSPACE',
          title: 'Your operation, in your palm.',
          subtitle: 'Live modules for leadership oversight, stock, suppliers, finance and alerts.',
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(20),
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
          child: Row(
            children: [
              InitialsAvatar(
                firstName: staff?.firstName,
                lastName: staff?.lastName,
                radius: 28,
                onDark: true,
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      staff?.fullName ?? 'Signed in',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 19,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        RoleBadge(
                          roleLabel: staff?.roleLabel ?? 'Management',
                          roleLevel: roleLevel,
                          onDark: true,
                        ),
                        Text(
                          session.activeStoreName ?? 'Branch',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.white.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const SectionHeader(
          'Live modules',
          subtitle: 'Every tile opens real API-backed work',
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder<int>(
          valueListenable: session.api.draftCount,
          builder: (context, draftCount, _) {
            final allTiles = [
              ...tiles,
              _TileSpec(
                icon: Icons.outbox_outlined,
                title: 'Offline drafts',
                subtitle: draftCount == 0
                    ? 'No actions waiting to send'
                    : '$draftCount saved action${draftCount == 1 ? '' : 's'} waiting to send',
                badge: draftCount == 0 ? 'SYNC' : '$draftCount',
                onTap: () => _open(context, DraftsPage(session: session)),
              ),
            ];
            return LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 780
                    ? 4
                    : constraints.maxWidth >= 520
                    ? 3
                    : 2;
                return GridView.builder(
                  itemCount: allTiles.length,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 11,
                    crossAxisSpacing: 11,
                    mainAxisExtent: 144 * textScale,
                  ),
                  itemBuilder: (context, index) => _Tile(spec: allTiles[index]),
                );
              },
            );
          },
        ),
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
              Icon(Icons.verified_outlined, color: colors.primary),
              const SizedBox(width: 11),
              const Expanded(
                child: Text(
                  'POS sales are auditable financial transactions. Corrections intentionally go through refunds, voids and approvals instead of ordinary delete buttons.',
                  style: TextStyle(fontSize: 13, height: 1.45),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _open(BuildContext context, Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }
}

class _TileSpec {
  const _TileSpec({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge = 'LIVE',
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String badge;
}

class _Tile extends StatelessWidget {
  const _Tile({required this.spec});

  final _TileSpec spec;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final isExec = spec.badge == 'EXEC';
    final isDraft = spec.title == 'Offline drafts';
    return Card(
      child: InkWell(
        onTap: spec.onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  JadeIconBox(
                    spec.icon,
                    size: 38,
                    color: isExec
                        ? JadeTheme.gold
                        : isDraft && spec.badge != 'SYNC'
                        ? JadeTheme.warning
                        : colors.primary,
                    background: isExec
                        ? JadeTheme.gold.withValues(alpha: 0.14)
                        : isDraft && spec.badge != 'SYNC'
                        ? colors.attentionSurface
                        : colors.primaryContainer,
                  ),
                  const Spacer(),
                  Text(
                    spec.badge,
                    style: TextStyle(
                      color: isExec
                          ? JadeTheme.gold
                          : isDraft && spec.badge != 'SYNC'
                          ? JadeTheme.warning
                          : colors.primary,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                spec.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      spec.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.muted,
                        height: 1.3,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 14,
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
