import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../approvals/approvals_page.dart';
import '../branches/branches_page.dart';
import '../more/more_page.dart';
import '../overview/overview_page.dart';
import '../profile/profile_page.dart';
import '../sales/sales_page.dart';
import 'workspace_drawer.dart';

/// One shell for the four recurring management jobs. Tabs are created on first
/// visit and kept alive afterwards, preserving scroll position and filters.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.session});

  final SessionController session;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _overviewKey = GlobalKey<OverviewPageState>();
  final _approvalsKey = GlobalKey<ApprovalsPageState>();
  final _salesKey = GlobalKey<SalesPageState>();

  final Set<int> _visited = {0};
  int _index = 0;
  int _pending = 0;

  /// Drives the short settle after a tab change. It starts completed so the
  /// first frame is fully opaque; [IndexedStack] keeps every tab's state, so
  /// this only animates paint — no page is rebuilt or thrown away.
  late final AnimationController _switch = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );

  SessionController get _session => widget.session;

  bool _replayingDrafts = false;
  Timer? _probeTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session.api.offline.addListener(_onConnectivityChanged);
    if (_session.api.offline.value) _startProbeTimer();
  }

  @override
  void dispose() {
    _probeTimer?.cancel();
    _session.api.offline.removeListener(_onConnectivityChanged);
    WidgetsBinding.instance.removeObserver(this);
    _switch.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_session.api.offline.value) {
        _session.api.probeConnection();
      } else {
        _replayDraftsIfPossible();
      }
    }
  }

  void _onConnectivityChanged() {
    if (_session.api.offline.value) {
      _startProbeTimer();
      return;
    }
    _stopProbeTimer();
    _replayDraftsIfPossible();
  }

  /// While offline there is no push channel telling us the connection came
  /// back. A gentle probe flips the banner and releases queued drafts without
  /// waiting for the manager to pull a tab.
  void _startProbeTimer() {
    _probeTimer ??= Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted || !_session.api.offline.value) return;
      _session.api.probeConnection();
    });
  }

  void _stopProbeTimer() {
    _probeTimer?.cancel();
    _probeTimer = null;
  }

  /// Pending offline writes are sent as soon as the connection is back — on
  /// recovery, on app resume, or when a replay left a draft behind.
  Future<void> _replayDraftsIfPossible() async {
    if (_replayingDrafts || !mounted) return;
    final api = _session.api;
    if (api.replayingDrafts) return;
    if (api.offline.value || api.draftCount.value == 0) return;
    _replayingDrafts = true;
    try {
      final sent = await api.replayAllDrafts();
      if (!mounted || sent == 0) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$sent offline draft${sent == 1 ? '' : 's'} sent successfully.',
          ),
        ),
      );
      _refreshAll();
    } catch (_) {
      // A 4xx removes the draft; the inbox keeps the server's reason visible.
    } finally {
      _replayingDrafts = false;
    }
  }

  void _select(int index) {
    if (index != _index) _switch.forward(from: 0);
    setState(() {
      _index = index;
      _visited.add(index);
    });
    // Every decision starts from fresh server data, never a stale queue.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      switch (index) {
        case 0:
          _overviewKey.currentState?.reload();
        case 1:
          _approvalsKey.currentState?.reload();
        case 2:
          _salesKey.currentState?.reload();
      }
    });
  }

  void _refreshAll() {
    _overviewKey.currentState?.reload();
    _approvalsKey.currentState?.reload();
    _salesKey.currentState?.reload();
  }

  void _pendingChanged(int count) {
    if (!mounted || count == _pending) return;
    setState(() => _pending = count);
  }

  Future<void> _openBranchSwitcher() async {
    if (_session.branches.isEmpty) {
      await _session.loadBranches();
    }
    if (!mounted) return;
    final switched = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _QuickBranchSheet(session: _session),
    );
    if (switched == true) _refreshAll();
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(Icons.logout, color: context.jadeColors.primary),
        title: const Text('Leave your workspace?'),
        content: const Text(
          'You will need your email and password or PIN to sign back in.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay signed in'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _session.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final staff = _session.staff;
    final canSwitch = staff?.canSwitchBranches ?? false;
    final branchLabel = _session.activeStoreName ?? 'Choose branch';

    return Scaffold(
      drawer: WorkspaceDrawer(
        session: _session,
        onSelectTab: _select,
        onBranchSwitched: _refreshAll,
        currentIndex: _index,
        pendingCount: _pending,
      ),
      appBar: AppBar(
        titleSpacing: 12,
        title: InkWell(
          onTap: canSwitch ? _openBranchSwitcher : null,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BrandMark(size: 34),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'ACTIVE BRANCH',
                        style: TextStyle(
                          color: colors.muted,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.05,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              branchLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (canSwitch)
                            const Icon(Icons.expand_more, size: 17),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh workspace',
            onPressed: _refreshAll,
            icon: const Icon(Icons.refresh_rounded, size: 21),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: PopupMenuButton<String>(
              tooltip: 'Account',
              onSelected: (value) {
                if (value == 'profile') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ProfilePage(session: _session),
                    ),
                  );
                } else if (value == 'signout') {
                  _confirmSignOut();
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  enabled: false,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 180),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          staff?.fullName ?? 'Signed in',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: colors.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          staff?.roleLabel ?? '',
                          style: TextStyle(fontSize: 13, color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'profile',
                  child: Row(
                    children: [
                      Icon(Icons.person_outline_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('Profile & security'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'signout',
                  child: Row(
                    children: [
                      Icon(Icons.logout, size: 18),
                      SizedBox(width: 10),
                      Text('Sign out'),
                    ],
                  ),
                ),
              ],
              child: InitialsAvatar(
                firstName: staff?.firstName,
                lastName: staff?.lastName,
                radius: 17,
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: colors.line),
        ),
      ),
      body: Column(
        children: [
          // Offline banner: reads only. Approvals and other decisions still
          // need the server, and the figures shown may be from earlier.
          OfflineBanner(api: _session.api),
          Expanded(
            child: AnimatedBuilder(
              animation: _switch,
              // A fade from 35% plus an 8dp rise: enough to read as the new tab
              // settling in, never a blank flash between two white screens.
              builder: (context, child) {
                final t = Curves.easeOutCubic.transform(_switch.value);
                return Opacity(
                  opacity: 0.35 + 0.65 * t,
                  child: Transform.translate(
                    offset: Offset(0, 8 * (1 - t)),
                    child: child,
                  ),
                );
              },
              child: IndexedStack(
                index: _index,
                children: [
                  OverviewPage(
                    key: _overviewKey,
                    session: _session,
                    onOpenApprovals: () => _select(1),
                    onOpenSales: () => _select(2),
                    onOpenMore: () => _select(3),
                    onPendingChanged: _pendingChanged,
                    onBranchSwitched: _refreshAll,
                  ),
                  _visited.contains(1)
                      ? ApprovalsPage(
                          key: _approvalsKey,
                          session: _session,
                          onPendingChanged: _pendingChanged,
                        )
                      : const SizedBox.shrink(),
                  _visited.contains(2)
                      ? SalesPage(key: _salesKey, session: _session)
                      : const SizedBox.shrink(),
                  _visited.contains(3)
                      ? MorePage(
                          session: _session,
                          onBranchSwitched: _refreshAll,
                        )
                      : const SizedBox.shrink(),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.line)),
        ),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _select,
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Overview',
            ),
            NavigationDestination(
              icon: _pending == 0
                  ? const Icon(Icons.task_alt_outlined)
                  : Badge.count(
                      count: _pending,
                      child: const Icon(Icons.task_alt_outlined),
                    ),
              selectedIcon: _pending == 0
                  ? const Icon(Icons.task_alt)
                  : Badge.count(
                      count: _pending,
                      child: const Icon(Icons.task_alt),
                    ),
              label: 'Approvals',
            ),
            const NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long),
              label: 'Sales',
            ),
            const NavigationDestination(
              icon: Icon(Icons.apps_outlined),
              selectedIcon: Icon(Icons.apps_rounded),
              label: 'More',
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickBranchSheet extends StatefulWidget {
  const _QuickBranchSheet({required this.session});
  final SessionController session;

  @override
  State<_QuickBranchSheet> createState() => _QuickBranchSheetState();
}

class _QuickBranchSheetState extends State<_QuickBranchSheet> {
  String? _switchingId;

  Future<void> _switchTo(Branch branch) async {
    if (branch.id == widget.session.activeStoreId || _switchingId != null) {
      return;
    }
    setState(() => _switchingId = branch.id);
    try {
      await widget.session.switchBranch(branch);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _switchingId = null);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final branches = widget.session.branches;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Switch active branch',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Owner branch scope updates all dashboards, queues, and stock.',
                style: TextStyle(fontSize: 13, color: colors.muted),
              ),
              const SizedBox(height: 14),
              for (final branch in branches)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(
                      color: branch.id == widget.session.activeStoreId
                          ? colors.primary
                          : colors.line,
                      width: branch.id == widget.session.activeStoreId
                          ? 1.5
                          : 1,
                    ),
                  ),
                  child: ListTile(
                    onTap: () => _switchTo(branch),
                    leading: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        gradient: branch.id == widget.session.activeStoreId
                            ? JadeTheme.heroGradient
                            : null,
                        color: branch.id == widget.session.activeStoreId
                            ? null
                            : colors.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        branch.code.isEmpty ? 'BR' : branch.code,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: branch.id == widget.session.activeStoreId
                              ? Colors.white
                              : colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                    title: Text(
                      branch.name,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: branch.city != null
                        ? Text(
                            branch.city!,
                            style: TextStyle(fontSize: 13, color: colors.muted),
                          )
                        : null,
                    trailing: _switchingId == branch.id
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : branch.id == widget.session.activeStoreId
                        ? Icon(Icons.check_circle, color: colors.primary)
                        : StatusChip(status: branch.status, compact: true),
                  ),
                ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final switched = await navigator.push<bool>(
                    MaterialPageRoute(
                      builder: (_) => BranchesPage(session: widget.session),
                    ),
                  );
                  if (mounted) navigator.pop(switched == true);
                },
                icon: const Icon(Icons.compare_arrows_rounded, size: 18),
                label: const Text('Compare all branch metrics'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
