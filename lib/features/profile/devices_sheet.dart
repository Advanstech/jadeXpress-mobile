import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';

/// Opens the signed-in devices management page. Kept as [showDevicesSheet] so
/// existing callers continue to work without changing imports.
Future<void> showDevicesSheet(
  BuildContext context, {
  required SessionController session,
}) {
  return Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => DevicesPage(session: session)),
  );
}

enum _DeviceFilter { all, mobile, desktop }

/// Full-page manager for every phone, till and browser signed in to this
/// staff account — with device filtering, pagination and a dedicated detail
/// screen per session.
class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key, required this.session});

  final SessionController session;

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  static const _pageSize = 10;

  List<DeviceSession> _sessions = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _actionError;
  _DeviceFilter _filter = _DeviceFilter.all;
  int _visibleOthers = _pageSize;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool resetPagination = true}) async {
    setState(() {
      _loading = true;
      _error = null;
      _actionError = null;
      if (resetPagination) _visibleOthers = _pageSize;
    });
    try {
      final list = await widget.session.loadSessions();
      if (!mounted) return;
      setState(() {
        _sessions = list;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load signed-in devices.';
        _loading = false;
      });
    }
  }

  Future<void> _runAction(
    Future<void> Function() action, {
    String? feedback,
  }) async {
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await action();
      if (!mounted) return;
      if (feedback != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(feedback)));
      }
      await _load(resetPagination: false);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _actionError = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOutOne(DeviceSession item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Sign out ${item.device}?'),
        content: Text(
          'This ends the active session on ${item.device}. Whoever uses it '
          'will need a staff PIN or password to return.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _runAction(
      () => widget.session.revokeSession(item.id),
      feedback: '${item.device} signed out.',
    );
  }

  Future<void> _signOutAllOthers(int otherCount) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out other devices?'),
        content: Text(
          'This device stays signed in. All $otherCount other active '
          'session${otherCount == 1 ? '' : 's'} will need to sign in again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign them out'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _runAction(() async {
      final count = await widget.session.revokeOtherSessions();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count == 0
                ? 'No other devices were signed in.'
                : '$count device${count == 1 ? '' : 's'} signed out.',
          ),
        ),
      );
    });
  }

  Future<void> _openDetail(DeviceSession item) async {
    final revoked = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => DeviceDetailPage(session: widget.session, device: item),
      ),
    );
    if (revoked == true && mounted) {
      await _load(resetPagination: false);
    }
  }

  bool _matchesFilter(DeviceSession item) => switch (_filter) {
    _DeviceFilter.all => true,
    _DeviceFilter.mobile => _isMobileSession(item),
    _DeviceFilter.desktop => !_isMobileSession(item),
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final mobileCount = _sessions.where(_isMobileSession).length;
    final desktopCount = _sessions.length - mobileCount;
    final current = _sessions.where((s) => s.current).toList();
    final allOthers = _sessions.where((s) => !s.current).toList();
    final visibleCurrent = current.where(_matchesFilter).toList();
    final filteredOthers = allOthers.where(_matchesFilter).toList();
    final shownCount = _visibleOthers.clamp(0, filteredOthers.length);
    final visibleOthers = filteredOthers.take(shownCount).toList();
    final remaining = filteredOthers.length - visibleOthers.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Signed-in devices'),
        actions: [
          IconButton(
            tooltip: 'Refresh devices',
            onPressed: _loading || _busy ? null : () => _load(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: ResponsiveLayout.listPadding(context),
          children: [
            _DevicesHero(
              total: _sessions.length,
              mobileCount: mobileCount,
              desktopCount: desktopCount,
              loading: _loading,
            ),
            OfflineBanner(
              api: widget.session.api,
              compact: true,
              message:
                  'Offline — signed-in devices cannot be listed or changed '
                  'until the connection returns.',
              margin: const EdgeInsets.only(top: 14),
            ),
            if (_actionError != null) ...[
              const SizedBox(height: 14),
              InlineError(message: _actionError!),
            ],
            const SizedBox(height: 18),
            if (_loading && _sessions.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null && _sessions.isEmpty)
              InlineError(message: _error!, onRetry: () => _load())
            else if (_sessions.isEmpty)
              const EmptyState(
                icon: Icons.devices_rounded,
                title: 'No active sessions',
                message:
                    'Signed-in phones, tills and browsers will appear here.',
              )
            else ...[
              if (_sessions.length > 1) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: Text('All (${_sessions.length})'),
                        selected: _filter == _DeviceFilter.all,
                        showCheckmark: false,
                        onSelected: (_) => setState(() {
                          _filter = _DeviceFilter.all;
                          _visibleOthers = _pageSize;
                        }),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: Text('Mobile ($mobileCount)'),
                        selected: _filter == _DeviceFilter.mobile,
                        showCheckmark: false,
                        onSelected: (_) => setState(() {
                          _filter = _DeviceFilter.mobile;
                          _visibleOthers = _pageSize;
                        }),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: Text('Web & till ($desktopCount)'),
                        selected: _filter == _DeviceFilter.desktop,
                        showCheckmark: false,
                        onSelected: (_) => setState(() {
                          _filter = _DeviceFilter.desktop;
                          _visibleOthers = _pageSize;
                        }),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
              ],
              if (visibleCurrent.isNotEmpty) ...[
                const SectionHeader(
                  'This device',
                  subtitle: 'Your current session stays active',
                ),
                const SizedBox(height: 10),
                for (final item in visibleCurrent)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _DeviceCard(
                      session: item,
                      busy: _busy,
                      onTap: () => _openDetail(item),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
              SectionHeader(
                'Other devices',
                subtitle: filteredOthers.isEmpty
                    ? 'No other sessions in this view'
                    : 'Showing ${visibleOthers.length} of ${filteredOthers.length}',
              ),
              const SizedBox(height: 10),
              if (filteredOthers.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text(
                      allOthers.isEmpty
                          ? 'No other phones, tills or browsers are signed in.'
                          : 'No other devices match this filter.',
                      style: TextStyle(color: colors.muted, fontSize: 13.5),
                    ),
                  ),
                )
              else ...[
                for (final item in visibleOthers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _DeviceCard(
                      session: item,
                      busy: _busy,
                      onTap: () => _openDetail(item),
                      onSignOut: () => _signOutOne(item),
                    ),
                  ),
                if (remaining > 0) ...[
                  const SizedBox(height: 4),
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => setState(() => _visibleOthers += _pageSize),
                    icon: const Icon(Icons.expand_more_rounded, size: 18),
                    label: Text(
                      'Load ${remaining.clamp(1, _pageSize)} more '
                      'device${remaining.clamp(1, _pageSize) == 1 ? '' : 's'} '
                      '($remaining remaining)',
                    ),
                  ),
                ] else if (filteredOthers.length > _pageSize) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Center(
                      child: Text(
                        'All ${filteredOthers.length} other devices shown',
                        style: TextStyle(color: colors.muted, fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ],
              if (allOthers.isNotEmpty) ...[
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _signOutAllOthers(allOthers.length),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.danger,
                    side: BorderSide(
                      color: colors.danger.withValues(alpha: 0.4),
                    ),
                  ),
                  icon: const Icon(Icons.devices_other_rounded, size: 18),
                  label: Text(
                    'Sign out all other devices (${allOthers.length})',
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Full detail screen for a single signed-in session — shows the IP address,
/// client/browser breakdown, sign-in & expiry timestamps, raw user-agent and
/// remote sign-out control.
class DeviceDetailPage extends StatefulWidget {
  const DeviceDetailPage({
    super.key,
    required this.session,
    required this.device,
  });

  final SessionController session;
  final DeviceSession device;

  @override
  State<DeviceDetailPage> createState() => _DeviceDetailPageState();
}

class _DeviceDetailPageState extends State<DeviceDetailPage> {
  bool _busy = false;
  String? _error;

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Sign out ${widget.device.device}?'),
        content: const Text(
          'This ends the session immediately. The user will need a PIN or '
          'password to sign back in.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.revokeSession(widget.device.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${widget.device.device} signed out.')),
      );
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not sign out this device.';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final item = widget.device;
    final mobile = _isMobileSession(item);
    final platform = _platformLabel(item);

    return Scaffold(
      appBar: AppBar(title: const Text('Device details')),
      body: ListView(
        padding: ResponsiveLayout.listPadding(context),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: JadeTheme.executiveGradient,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              children: [
                Container(
                  height: 54,
                  width: 54,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    mobile
                        ? Icons.smartphone_rounded
                        : Icons.desktop_windows_rounded,
                    color: JadeTheme.goldSoft,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.device,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _HeroChip(
                            label: item.current
                                ? 'This device'
                                : 'Active session',
                          ),
                          if (platform != null) _HeroChip(label: platform),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            InlineError(message: _error!),
          ],
          const SizedBox(height: 22),
          const SectionHeader(
            'Activity timeline',
            subtitle: 'When this session was opened, used and expires',
          ),
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: [
                _DetailLine(
                  icon: Icons.bolt_outlined,
                  label: 'Last active',
                  value: item.lastUsedAt == null
                      ? 'Recently'
                      : '${_ago(item.lastUsedAt)} · ${dateTimeLabel(item.lastUsedAt!.toIso8601String())}',
                ),
                const Divider(height: 1, indent: 64),
                _DetailLine(
                  icon: Icons.login_rounded,
                  label: 'Signed in',
                  value: item.signedInAt == null
                      ? 'Unknown'
                      : dateTimeLabel(item.signedInAt!.toIso8601String()),
                ),
                const Divider(height: 1, indent: 64),
                _DetailLine(
                  icon: Icons.schedule_outlined,
                  label: 'Session expires',
                  value: item.expiresAt == null
                      ? 'Rotating 7-day token'
                      : '${dateTimeLabel(item.expiresAt!.toIso8601String())} (${_until(item.expiresAt!)})',
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const SectionHeader(
            'Connection & client',
            subtitle: 'Network and software fingerprint recorded at login',
          ),
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: [
                _DetailLine(
                  icon: Icons.public_outlined,
                  label: 'IP address',
                  value: (item.ip ?? '').trim().isEmpty
                      ? 'Not recorded'
                      : item.ip!,
                  monospace: true,
                ),
                const Divider(height: 1, indent: 64),
                _DetailLine(
                  icon: Icons.devices_outlined,
                  label: 'Platform',
                  value: platform ?? (mobile ? 'Mobile app' : 'Browser / till'),
                ),
                if ((item.userAgent ?? '').trim().isNotEmpty) ...[
                  const Divider(height: 1, indent: 64),
                  _DetailLine(
                    icon: Icons.terminal_rounded,
                    label: 'User agent',
                    value: item.userAgent!.trim(),
                    monospace: true,
                  ),
                ],
                const Divider(height: 1, indent: 64),
                _DetailLine(
                  icon: Icons.fingerprint_rounded,
                  label: 'Session ID',
                  value: item.id,
                  monospace: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          if (item.current)
            ReportNoteCardLike(
              text:
                  'This is the device you are holding right now. Use Profile → '
                  'Sign out if you want to lock this device.',
              color: colors.surfaceAlt,
              textColor: colors.muted,
            )
          else
            FilledButton.icon(
              onPressed: _busy ? null : _signOut,
              style: FilledButton.styleFrom(backgroundColor: colors.danger),
              icon: _busy
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.logout_rounded, size: 19),
              label: const Text('Sign out this device'),
            ),
        ],
      ),
    );
  }
}

class _DevicesHero extends StatelessWidget {
  const _DevicesHero({
    required this.total,
    required this.mobileCount,
    required this.desktopCount,
    required this.loading,
  });

  final int total;
  final int mobileCount;
  final int desktopCount;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: JadeTheme.executiveGradient,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'ACCOUNT SECURITY',
            style: TextStyle(
              color: JadeTheme.goldSoft,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            loading && total == 0
                ? 'Checking devices…'
                : '$total active session${total == 1 ? '' : 's'}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Tap any device to inspect its IP, sign-in time and expiry, or sign '
            'out a lost phone without changing the shop PIN.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _HeroChip(label: '$mobileCount mobile'),
              _HeroChip(label: '$desktopCount web & till'),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroChip extends StatelessWidget {
  const _HeroChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.session,
    required this.busy,
    required this.onTap,
    this.onSignOut,
  });

  final DeviceSession session;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final isMobile = _isMobileSession(session);
    final platform = _platformLabel(session);
    final ip = (session.ip ?? '').trim();
    final metaParts = <String>[?platform];

    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              JadeIconBox(
                isMobile
                    ? Icons.smartphone_rounded
                    : Icons.desktop_windows_rounded,
                size: 42,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            session.device,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (session.current) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'This device',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: colors.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Active ${_ago(session.lastUsedAt)} · signed in ${_when(session.signedInAt)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: colors.muted),
                    ),
                    if (metaParts.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        metaParts.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.muted,
                          fontFeatures: JadeTheme.tabularFigures,
                        ),
                      ),
                    ],
                    if (ip.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        ip,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.muted,
                          fontFeatures: JadeTheme.tabularFigures,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onSignOut != null) ...[
                const SizedBox(width: 2),
                TextButton(
                  onPressed: busy ? null : onSignOut,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.danger,
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Sign out'),
                ),
              ],
              Icon(Icons.chevron_right_rounded, size: 20, color: colors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({
    required this.icon,
    required this.label,
    required this.value,
    this.monospace = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return ListTile(
      leading: JadeIconBox(icon, size: 38),
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Text(
          value,
          style: TextStyle(
            color: colors.muted,
            fontSize: monospace ? 12 : 13.5,
            fontFamily: monospace ? 'monospace' : null,
          ),
        ),
      ),
    );
  }
}

class ReportNoteCardLike extends StatelessWidget {
  const ReportNoteCardLike({
    super.key,
    required this.text,
    required this.color,
    required this.textColor,
  });

  final String text;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: textColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: textColor, fontSize: 12.5, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

bool _isMobileSession(DeviceSession session) {
  final d = '${session.device} ${session.userAgent ?? ''}'.toLowerCase();
  return d.contains('app') ||
      d.contains('android') ||
      d.contains('iphone') ||
      d.contains('ipad') ||
      d.contains('dart/');
}

String? _platformLabel(DeviceSession session) {
  final ua = (session.userAgent ?? '').toLowerCase();
  if (ua.isEmpty) return null;
  if (ua.contains('iphone')) return 'iOS · iPhone';
  if (ua.contains('ipad')) return 'iPadOS · iPad';
  if (ua.contains('android')) return 'Android';
  if (ua.contains('mac os x') || ua.contains('macintosh')) return 'macOS';
  if (ua.contains('windows')) return 'Windows';
  if (ua.contains('linux')) return 'Linux';
  if (ua.contains('dart/')) return 'Mobile app';
  return null;
}

String _ago(DateTime? time) {
  if (time == null) return 'recently';
  final diff = DateTime.now().toUtc().difference(time.toUtc());
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

String _when(DateTime? time) {
  if (time == null) return 'earlier';
  final local = time.toLocal();
  final diff = DateTime.now().difference(local);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inDays < 1) {
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    return 'today at $hour:$minute ${local.hour < 12 ? 'am' : 'pm'}';
  }
  return '${local.day}/${local.month}/${local.year}';
}

String _until(DateTime time) {
  final diff = time.toUtc().difference(DateTime.now().toUtc());
  if (diff.isNegative) return 'expired';
  if (diff.inDays >= 1) return 'in ${diff.inDays} d';
  if (diff.inHours >= 1) return 'in ${diff.inHours} h';
  return 'in ${diff.inMinutes.clamp(1, 59)} min';
}
