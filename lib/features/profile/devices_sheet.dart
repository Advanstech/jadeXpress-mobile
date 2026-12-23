import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';

/// The device list: every phone, till and browser currently signed in to this
/// staff account. Opening it is what makes "sign out other devices" real
/// instead of a promise — a manager who loses a phone can end that session
/// without changing the PIN for the whole shop.
Future<void> showDevicesSheet(
  BuildContext context, {
  required SessionController session,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.jadeColors.surface,
    builder: (_) => _DevicesSheet(session: session),
  );
}

class _DevicesSheet extends StatefulWidget {
  const _DevicesSheet({required this.session});

  final SessionController session;

  @override
  State<_DevicesSheet> createState() => _DevicesSheetState();
}

class _DevicesSheetState extends State<_DevicesSheet> {
  Future<List<DeviceSession>>? _future;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    setState(() {
      _error = null;
      _future = widget.session.loadSessions();
    });
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Signed-in devices',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Every phone, till and browser using your account. Signing one '
              'out never affects the others.',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: colors.muted,
              ),
            ),
            const SizedBox(height: 16),
            OfflineBanner(
              api: widget.session.api,
              compact: true,
              message: 'Offline — signed-in devices cannot be listed or changed until the connection returns.',
              margin: const EdgeInsets.only(bottom: 12),
            ),
            if (_error != null) ...[
              Text(
                _error!,
                style: TextStyle(fontSize: 13.5, color: colors.danger),
              ),
              const SizedBox(height: 8),
            ],
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.5,
              ),
              child: FutureBuilder<List<DeviceSession>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 36),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.hasError) {
                    final message = snapshot.error is ApiException
                        ? (snapshot.error as ApiException).message
                        : 'Could not load signed-in devices.';
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            message,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: colors.danger,
                            ),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _load,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Try again'),
                          ),
                        ],
                      ),
                    );
                  }
                  final sessions = snapshot.data ?? const <DeviceSession>[];
                  if (sessions.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Text(
                        'No other devices are signed in.',
                        style: TextStyle(color: colors.muted, fontSize: 14),
                      ),
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: sessions.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) => _DeviceRow(
                      session: sessions[index],
                      busy: _busy,
                      onSignOut: sessions[index].current
                          ? null
                          : () => _run(
                              () => widget.session.revokeSession(
                                sessions[index].id,
                              ),
                              'Device signed out.',
                            ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('Sign out other devices?'),
                            content: const Text(
                              'This phone stays signed in. Every other device '
                              'will need the staff PIN or password again.',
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
                        await _run(() async {
                          final count = await widget.session
                              .revokeOtherSessions();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                count == 0
                                    ? 'No other devices were signed in.'
                                    : '$count device${count == 1 ? '' : 's'} signed out.',
                              ),
                            ),
                          );
                        }, 'Other devices signed out.');
                      },
                icon: const Icon(Icons.devices_other_rounded, size: 18),
                label: const Text('Sign out all other devices'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({required this.session, required this.busy, this.onSignOut});

  final DeviceSession session;
  final bool busy;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final isMobile =
        session.device.toLowerCase().contains('app') ||
        session.device.toLowerCase().contains('android') ||
        session.device.toLowerCase().contains('iphone');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          Icon(
            isMobile ? Icons.smartphone_rounded : Icons.desktop_windows_rounded,
            size: 20,
            color: colors.primary,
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
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (session.current) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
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
                const SizedBox(height: 3),
                Text(
                  'Active ${_ago(session.lastUsedAt)} · signed in ${_when(session.signedInAt)}',
                  maxLines: 2,
                  style: TextStyle(fontSize: 12, color: colors.muted),
                ),
              ],
            ),
          ),
          if (onSignOut != null)
            TextButton(
              onPressed: busy ? null : onSignOut,
              style: TextButton.styleFrom(foregroundColor: colors.danger),
              child: const Text('Sign out'),
            ),
        ],
      ),
    );
  }

  static String _ago(DateTime? time) {
    if (time == null) return 'recently';
    final diff = DateTime.now().toUtc().difference(time.toUtc());
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} h ago';
    return '${diff.inDays} d ago';
  }

  static String _when(DateTime? time) {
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
}
