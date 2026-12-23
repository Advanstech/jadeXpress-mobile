import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'devices_sheet.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key, required this.session});

  final SessionController session;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final staff = session.staff;
    return Scaffold(
      appBar: AppBar(title: const Text('Profile & security')),
      body: ListView(
        padding: ResponsiveLayout.listPadding(context),
        children: [
          OfflineBanner(
            api: session.api,
            margin: const EdgeInsets.only(bottom: 12),
          ),
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: JadeTheme.executiveGradient,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    InitialsAvatar(
                      firstName: staff?.firstName,
                      lastName: staff?.lastName,
                      radius: 34,
                      onDark: true,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            staff?.fullName ?? 'Signed in',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          RoleBadge(
                            roleLabel: staff?.roleLabel ?? 'STAFF',
                            roleLevel: staff?.roleLevel ?? 0,
                            onDark: true,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ProfilePill(
                      icon: Icons.storefront_outlined,
                      label: session.activeStoreName ?? 'No branch',
                    ),
                    _ProfilePill(
                      icon: Icons.verified_user_outlined,
                      label: 'Access level ${staff?.roleLevel ?? 0}',
                    ),
                    if (staff?.canApprove == true)
                      const _ProfilePill(
                        icon: Icons.task_alt,
                        label: 'Approval rights',
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const SectionHeader(
            'Workspace identity',
            subtitle: 'What this device is trusted to access',
          ),
          const SizedBox(height: 12),
          _WorkspaceIdentityCard(session: session),
          const SizedBox(height: 22),
          const SectionHeader(
            'Appearance',
            subtitle: 'Follow your device or choose a look',
          ),
          const SizedBox(height: 12),
          ListenableBuilder(
            listenable: session,
            builder: (context, _) => Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const JadeIconBox(Icons.palette_outlined, size: 40),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Theme',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'System follows your phone’s light and dark schedule.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: colors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ThemeMode>(
                        showSelectedIcon: false,
                        style: SegmentedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 10,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: [
                          for (final option in const [
                            (
                              ThemeMode.system,
                              Icons.brightness_auto_outlined,
                              'System',
                            ),
                            (
                              ThemeMode.light,
                              Icons.light_mode_outlined,
                              'Light',
                            ),
                            (ThemeMode.dark, Icons.dark_mode_outlined, 'Dark'),
                          ])
                            ButtonSegment(
                              value: option.$1,
                              icon: Icon(option.$2, size: 17),
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  option.$3,
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                            ),
                        ],
                        selected: {session.themeMode},
                        onSelectionChanged: (selection) =>
                            session.setThemeMode(selection.first),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 22),
          const SectionHeader(
            'Security',
            subtitle: 'Protecting the business in your palm',
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: JadeIconBox(Icons.lock_outline, size: 40),
                  title: Text(
                    'Encrypted session',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    'Tokens are stored in the device Keychain or Keystore and refresh automatically.',
                  ),
                ),
                const Divider(height: 1, indent: 65),
                ListTile(
                  leading: const JadeIconBox(Icons.devices_rounded, size: 40),
                  title: const Text(
                    'Signed-in devices',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text(
                    'See every phone and till using this account, and sign the others out.',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                  onTap: () => showDevicesSheet(context, session: session),
                ),
                const Divider(height: 1, indent: 65),
                ListTile(
                  leading: const JadeIconBox(Icons.replay_rounded, size: 40),
                  title: const Text(
                    'Show welcome tour again',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text(
                    'Replay the branded onboarding on next launch.',
                  ),
                  onTap: () async {
                    await const FlutterSecureStorage().delete(
                      key: 'jx_onboarding_seen_v1',
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Welcome tour will show on next launch.',
                          ),
                        ),
                      );
                    }
                  },
                ),
                const Divider(height: 1, indent: 65),
                ListTile(
                  leading: JadeIconBox(
                    Icons.logout_rounded,
                    size: 40,
                    color: colors.danger,
                    background: colors.danger.withValues(alpha: 0.10),
                  ),
                  title: Text(
                    'Sign out',
                    style: TextStyle(
                      color: colors.danger,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  subtitle: const Text(
                    'Remove this secure session from the device.',
                  ),
                  onTap: () => _confirmSignOut(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You will need your staff credentials to return.'),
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
    if (confirmed == true) await session.signOut();
  }
}

class _ProfilePill extends StatelessWidget {
  const _ProfilePill({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: JadeTheme.goldSoft),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Workspace identity: branch, staff status and API connection.
///
/// The old card printed the staff UUID and the raw API URL — neither tells a
/// manager anything she can act on. Instead it shows whether this account is
/// online, offline or deactivated, and whether the app currently reaches the
/// API; tapping the connection tile re-checks it live.
class _WorkspaceIdentityCard extends StatefulWidget {
  const _WorkspaceIdentityCard({required this.session});

  final SessionController session;

  @override
  State<_WorkspaceIdentityCard> createState() => _WorkspaceIdentityCardState();
}

class _WorkspaceIdentityCardState extends State<_WorkspaceIdentityCard> {
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    // Confirm the live account record (active or deactivated) as the profile
    // opens; a failed request flips the API client to offline so the tiles
    // below tell the truth instead of trusting a cached snapshot.
    unawaited(widget.session.refreshAccountStatus());
  }

  Future<void> _recheck() async {
    if (_checking) return;
    setState(() => _checking = true);
    final connected = await widget.session.api.probeConnection();
    await widget.session.refreshAccountStatus();
    if (!mounted) return;
    setState(() => _checking = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          connected
              ? 'Connected — live data.'
              : 'Still offline — showing saved data.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final session = widget.session;
    return ListenableBuilder(
      listenable: Listenable.merge([session, session.api.offline]),
      builder: (context, _) {
        final staff = session.staff;
        final accountActive = staff?.isActive ?? true;
        final offline = session.api.offline.value;

        final statusColor = !accountActive
            ? colors.danger
            : offline
            ? colors.warning
            : colors.primary;
        final statusLabel = !accountActive
            ? 'Deactivated'
            : offline
            ? 'Offline'
            : 'Online';
        final statusSubtitle = !accountActive
            ? 'This account has been deactivated. Contact an owner to restore access.'
            : offline
            ? 'No connection right now — showing saved data.'
            : 'Active account · signed in on this device.';

        final connectionColor = offline ? colors.warning : colors.primary;

        return Card(
          child: Column(
            children: [
              _StatusTile(
                icon: Icons.storefront_outlined,
                label: 'Active branch',
                subtitle: session.activeStoreName ?? 'Not selected',
              ),
              const Divider(height: 1, indent: 65),
              _StatusTile(
                icon: accountActive
                    ? (offline
                          ? Icons.wifi_off_rounded
                          : Icons.verified_user_outlined)
                    : Icons.person_off_outlined,
                color: statusColor,
                tinted: true,
                label: 'Staff status',
                subtitle: statusSubtitle,
                trailing: _StatusPill(label: statusLabel, color: statusColor),
              ),
              const Divider(height: 1, indent: 65),
              _StatusTile(
                icon: offline
                    ? Icons.cloud_off_rounded
                    : Icons.cloud_done_rounded,
                color: connectionColor,
                tinted: true,
                label: 'API connection',
                subtitle: offline
                    ? 'Not connected to JadeXpress — tap to recheck.'
                    : 'Connected to JadeXpress — live data.',
                trailing: _checking
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: connectionColor,
                        ),
                      )
                    : _StatusPill(
                        label: offline ? 'Offline' : 'Active',
                        color: connectionColor,
                      ),
                onTap: _checking ? null : _recheck,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StatusTile extends StatelessWidget {
  const _StatusTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    this.color,
    this.tinted = false,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final Color? color;

  /// Softly tints the icon box and matches [_color]; the branch row stays in
  /// the brand jade so the two live statuses read as the accent.
  final bool tinted;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final accent = color ?? colors.primary;
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
      child: Row(
        children: [
          JadeIconBox(
            icon,
            size: 40,
            color: accent,
            background: tinted
                ? accent.withValues(alpha: 0.12)
                : colors.primaryContainer,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: colors.muted,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
