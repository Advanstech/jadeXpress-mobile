import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'password_stage.dart';
import 'pin_keyboard.dart';
import 'pin_stage.dart';
import 'recovery_sheet.dart';

/// Native sign-in flow with PIN as the primary path — the same fast pattern
/// the tills use, since every leadership account carries a PIN.
///
/// Staged like a native app rather than a form:
///   1. pick   — who is signing in (large tappable roster rows, no scroll)
///   2. pin    — the keypad sheet slides up and fills the lower screen;
///               everything fits the viewport, so there is nothing to scroll
///   3. password — one animated switch away, with the same sheet treatment
///
/// Both credentials carry the self-service OTP recovery flow.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.session});

  final SessionController session;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

enum _Stage { pick, pin, password, access }

/// When the pad should sign in by itself: exactly at the account's digit count.
///
/// Only 4 and 6 are valid PIN lengths, and anything else (including a legacy
/// account whose length the API has not learned yet) returns null — the pad
/// then waits for the explicit ✓ instead of guessing and burning a failed
/// attempt against the lockout counter.
int? pinTargetFor(int? storedPinLength) =>
    storedPinLength == 4 || storedPinLength == 6 ? storedPinLength : null;

class _LoginPageState extends State<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _accessEmail = TextEditingController();

  _Stage _stage = _Stage.pick;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  List<_RosterEntry>? _roster;
  String? _rosterError;
  _RosterEntry? _selected;
  String _pin = '';
  int _shakeTick = 0;
  bool _pinError = false;
  bool _accessBusy = false;
  String? _accessError;

  @override
  void initState() {
    super.initState();
    _loadRoster();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _accessEmail.dispose();
    super.dispose();
  }

  Future<void> _loadRoster() async {
    setState(() {
      _roster = null;
      _rosterError = null;
    });
    try {
      final raw = await widget.session.api.get('staff/roster');
      final rows = raw is List ? raw : const [];
      if (!mounted) return;
      setState(() {
        _roster = rows
            .whereType<Map>()
            .map((r) => _RosterEntry.fromJson(Map<String, dynamic>.from(r)))
            // Only the business owner sits on the front picker; all other
            // staff and global admins sign in quietly via "Name not listed?".
            .where((e) => e.role.toLowerCase() == 'owner')
            .toList();
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _rosterError =
            'Could not load the team roster. Check your connection.',
      );
    }
  }

  // ── PIN sign-in ─────────────────────────────────────────────────────────

  void _selectStaff(_RosterEntry entry) {
    HapticFeedback.selectionClick();
    setState(() {
      _selected = entry;
      _pin = '';
      _pinError = false;
      _error = null;
      _stage = _Stage.pin;
    });
  }

  void _backToPicker() {
    HapticFeedback.selectionClick();
    setState(() {
      _stage = _Stage.pick;
      _pin = '';
      _pinError = false;
      _error = null;
    });
  }

  // ── Stealth access — the back door for global admins ────────────────────

  /// Mirrors the web POS exactly: the roster hides super_admin/root, and the
  /// quiet "Name not listed?" link resolves ONE account by email through the
  /// public `GET /staff/lookup`, then hands it to the password sheet. The
  /// roster itself never becomes an email directory.
  void _openAccess() {
    HapticFeedback.selectionClick();
    setState(() {
      _accessError = null;
      _stage = _Stage.access;
    });
  }

  Future<void> _submitAccess() async {
    final email = _accessEmail.text.trim();
    if (_accessBusy || email.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _accessBusy = true;
      _accessError = null;
    });
    try {
      final found = await widget.session.api.get(
        'staff/lookup',
        query: {'email': email},
      );
      if (!mounted) return;
      if (found is! Map || found['id'] == null) {
        setState(() {
          _accessError = 'No account found with that email.';
          _accessBusy = false;
        });
        return;
      }
      final entry = _RosterEntry.fromJson(Map<String, dynamic>.from(found));
      HapticFeedback.selectionClick();
      setState(() {
        _selected = entry;
        _email.text = '${found['email'] ?? email}';
        _password.clear();
        _error = null;
        _accessBusy = false;
        _stage = _Stage.password;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _accessError = e.message;
        _accessBusy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _accessError = 'Could not reach the server. Try again.';
        _accessBusy = false;
      });
    }
  }

  /// How many digits this person's PIN has, or null when nobody knows yet.
  /// With a known length the pad signs in the instant the last digit lands —
  /// 4 or 6, whichever the account uses.
  int? get _pinTarget => pinTargetFor(_selected?.pinLength);

  void _onDigit(int digit) {
    if (_busy || _pin.length >= 6) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += '$digit';
      _pinError = false;
    });
    final target = _pinTarget;
    if (target != null && _pin.length == target) _submitPin();
  }

  void _onBackspace() {
    if (_busy || _pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submitPin() async {
    final staff = _selected;
    if (_busy || staff == null || _pin.length < 4) return;
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
      _pinError = false;
    });
    try {
      await widget.session.pinLogin(
        staffId: staff.id,
        storeId: staff.storeId,
        pin: _pin,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _error = e.message;
        _pin = '';
        _pinError = true;
        _shakeTick++;
      });
    } catch (_) {
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _error = 'Could not reach the server. Try again.';
        _pin = '';
        _pinError = true;
        _shakeTick++;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Password sign-in ────────────────────────────────────────────────────

  Future<void> _submitPassword() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Exactly how the web POS does it: a roster-picked staff member signs
      // in by staffId and the server resolves their identity — the user
      // never types (or mistypes) an email address.
      await widget.session.login(
        password: _password.text,
        staffId: _selected?.id,
        email: _selected == null ? _email.text.trim() : null,
      );
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _sheetOpen = false;

  Future<void> _recover() async {
    final kind = _stage == _Stage.password
        ? RecoveryKind.password
        : RecoveryKind.pin;
    // The recovery sheet has text fields: park the keyboard listener so digits
    // typed there stay in the field.
    setState(() => _sheetOpen = true);
    try {
      await showRecoverySheet(
        context,
        api: widget.session.api,
        kind: kind,
        initialEmail: _stage == _Stage.password ? _email.text.trim() : null,
      );
    } finally {
      if (mounted) setState(() => _sheetOpen = false);
    }
  }

  // ── Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: JadeTheme.heroGradient),
            ),
          ),
          // The same ambient light the splash carries, so sign-in reads as
          // one continuous brand surface instead of a flat form.
          Positioned(
            right: -120,
            top: -90,
            child: _Glow(
              size: 300,
              color: JadeTheme.gold.withValues(alpha: 0.09),
            ),
          ),
          Positioned(
            left: -130,
            bottom: -90,
            child: _Glow(
              size: 300,
              color: Colors.white.withValues(alpha: 0.05),
            ),
          ),
          SafeArea(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 420),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                // Stages slide vertically — the keypad sheet rises, the picker
                // settles back down. Direction follows the incoming child.
                final up = child.key != const ValueKey('stage-pick');
                final slide = Tween<Offset>(
                  begin: Offset(0, up ? 0.12 : -0.08),
                  end: Offset.zero,
                ).animate(animation);
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(position: slide, child: child),
                );
              },
              child: switch (_stage) {
                _Stage.pick => _buildPickerStage(),
                _Stage.pin => _buildPinStage(),
                _Stage.password => _buildPasswordStage(),
                _Stage.access => _buildAccessStage(),
              },
            ),
          ),
        ],
      ),
    );
  }

  // ── Stage 1: who is signing in ──────────────────────────────────────────

  Widget _buildPickerStage() {
    return LayoutBuilder(
      key: const ValueKey('stage-pick'),
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 18),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: BrandLockup(onDark: true, markSize: 40),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      'Who\'s signing in?',
                      style: Theme.of(context).textTheme.displaySmall
                          ?.copyWith(color: Colors.white, fontSize: 36),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Tap your profile — your PIN is the fastest way in.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 16,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 26),
                    if (_rosterError != null)
                      _RosterError(onRetry: _loadRoster)
                    else if (_roster == null)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 60),
                        child: Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        ),
                      )
                    else if (_roster!.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          'No profiles are listed on this device.\n'
                          'Use the access link below to sign in.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 15,
                            height: 1.5,
                          ),
                        ),
                      )
                    else
                      // Fixed-height rows — the whole team fits on screen at
                      // once, so nobody ever scrolls to find themselves.
                      ..._roster!.map(
                        (entry) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _RosterRow(
                            entry: entry,
                            onTap: () => _selectStaff(entry),
                          ),
                        ),
                      ),
                    // Tall boards get their breathing room here instead of a
                    // dead void under the footer; short ones simply scroll.
                    const Spacer(),
                    const SizedBox(height: 18),
                    TextButton.icon(
                      onPressed: _busy
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _error = null;
                                _stage = _Stage.password;
                              });
                            },
                      icon: Icon(
                        Icons.lock_outline,
                        size: 18,
                        color: Colors.white.withValues(alpha: 0.8),
                      ),
                      label: Text(
                        'Use password instead',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    // The stealth entry, worded exactly like the web POS.
                    TextButton(
                      onPressed: _busy ? null : _openAccess,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white.withValues(alpha: 0.55),
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: const Text('Name not listed? Access here'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'PRIVATE & ENCRYPTED',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.45),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ── Stage 4: stealth access — email lookup, then the password sheet ─────

  Widget _buildAccessStage() {
    return LayoutBuilder(
      key: const ValueKey('stage-access'),
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                    child: Row(
                      children: [
                        Tooltip(
                          message: 'Back to profiles',
                          child: Material(
                            color: Colors.white.withValues(alpha: 0.10),
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: _accessBusy ? null : _backToPicker,
                              child: const SizedBox(
                                height: 44,
                                width: 44,
                                child: Icon(
                                  Icons.arrow_back_rounded,
                                  size: 22,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Access account',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        physics: const ClampingScrollPhysics(),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 22,
                            vertical: 18,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Name not listed?',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 30,
                                  height: 1.15,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Enter your work email and we’ll open your '
                                'password sign-in.',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.75),
                                  fontSize: 16,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  AuthSheet(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _accessEmail,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.email],
                          autocorrect: false,
                          enableSuggestions: false,
                          textCapitalization: TextCapitalization.none,
                          enabled: !_accessBusy,
                          onSubmitted: (_) => _submitAccess(),
                          decoration: const InputDecoration(
                            labelText: 'Work email',
                            hintText: 'you@jadexpress.com',
                            prefixIcon: Icon(Icons.alternate_email, size: 20),
                          ),
                        ),
                        if (_accessError != null) ...[
                          const SizedBox(height: 16),
                          InlineError(
                            title: 'Account not found',
                            message: _accessError!,
                          ),
                        ],
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _accessBusy ? null : _submitAccess,
                          child: _accessBusy
                              ? SizedBox(
                                  height: 21,
                                  width: 21,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onPrimary,
                                  ),
                                )
                              : const Text('Continue'),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ── Stage 2: PIN entry — keypad sheet, zero scrolling ───────────────────

  Widget _buildPinStage() {
    final staff = _selected;
    if (staff == null) {
      // Guard against a stale stage after sign-out — never render empty.
      return const SizedBox(key: ValueKey('stage-pin-empty'));
    }
    return PinKeyboardScope(
      enabled: !_busy && !_sheetOpen,
      onDigit: _onDigit,
      onBackspace: _onBackspace,
      onSubmit: _submitPin,
      onBack: _backToPicker,
      child: PinStage(
        key: const ValueKey('stage-pin'),
        firstName: staff.firstName,
        lastName: staff.lastName,
        roleLabel: staff.roleLabel,
        roleLevel: staff.roleLevel,
        avatarUrl: staff.avatarUrl,
        pinLength: _pin.length,
        error: _error,
        pinError: _pinError,
        shakeTick: _shakeTick,
        busy: _busy,
        onDigit: _onDigit,
        onBackspace: _onBackspace,
        onSubmit: _submitPin,
        onBack: _backToPicker,
        onForgot: _recover,
      ),
    );
  }

  // ── Stage 3: password sheet ─────────────────────────────────────────────

  Widget _buildPasswordStage() {
    final selected = _selected;
    return PasswordStage(
      key: const ValueKey('stage-password'),
      formKey: _form,
      emailController: _email,
      staffName: selected == null
          ? null
          : '${selected.firstName} ${selected.lastName}'.trim(),
      staffRoleLabel: selected?.roleLabel,
      passwordController: _password,
      showPassword: _showPassword,
      onTogglePassword: () => setState(() => _showPassword = !_showPassword),
      busy: _busy,
      error: _error,
      onSubmit: _submitPassword,
      onForgotPassword: _recover,
      onBack: () {
        HapticFeedback.selectionClick();
        setState(() {
          _error = null;
          _stage = _Stage.pick;
        });
      },
    );
  }
}

// ── Supporting widgets ──────────────────────────────────────────────────────

class _RosterEntry {
  const _RosterEntry({
    required this.id,
    required this.storeId,
    required this.firstName,
    required this.lastName,
    required this.role,
    this.avatarUrl,
    this.pinLength,
  });

  final String id;
  final String storeId;
  final String firstName;
  final String lastName;
  final String role;
  final String? avatarUrl;

  /// 4 or 6 when the API knows. Null for accounts whose PIN predates the
  /// column — those fall back to an explicit ✓ instead of guessing.
  final int? pinLength;

  String get roleLabel => role.replaceAll('_', ' ');

  int get roleLevel => roleLevelFor(role);

  factory _RosterEntry.fromJson(Map<String, dynamic> json) => _RosterEntry(
    id: '${json['id']}',
    storeId: '${json['storeId'] ?? ''}',
    firstName: '${json['firstName'] ?? ''}',
    lastName: '${json['lastName'] ?? ''}',
    role: '${json['role'] ?? 'staff'}',
    avatarUrl: json['avatarUrl'] as String?,
    pinLength: (json['pinLength'] as num?)?.toInt(),
  );
}

/// Full-width translucent roster row on the gradient — a native large tap
/// target with press feedback, instead of a tiny chip you have to hunt for.
class _RosterRow extends StatefulWidget {
  const _RosterRow({required this.entry, required this.onTap});

  final _RosterEntry entry;
  final VoidCallback onTap;

  @override
  State<_RosterRow> createState() => _RosterRowState();
}

class _RosterRowState extends State<_RosterRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 110),
    reverseDuration: const Duration(milliseconds: 240),
  );

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: Tween(
        begin: 1.0,
        end: 0.97,
      ).animate(CurvedAnimation(parent: _press, curve: Curves.easeOut)),
      child: Material(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          splashColor: Colors.white.withValues(alpha: 0.08),
          highlightColor: Colors.white.withValues(alpha: 0.05),
          onTap: () {
            // The row can unmount mid-animation (stage switch on selection) —
            // never reverse a disposed controller.
            _press.forward(from: 0).then((_) {
              if (mounted) _press.reverse();
            });
            widget.onTap();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: JadeTheme.gold.withValues(alpha: 0.42),
                width: 1.4,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: JadeTheme.gold.withValues(alpha: 0.55),
                      width: 1.5,
                    ),
                  ),
                  child: InitialsAvatar(
                    firstName: widget.entry.firstName,
                    lastName: widget.entry.lastName,
                    radius: 28,
                    onDark: true,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${widget.entry.firstName} ${widget.entry.lastName}'
                            .trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 20.5,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.entry.roleLabel,
                        style: const TextStyle(
                          color: JadeTheme.goldSoft,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 26,
                  color: JadeTheme.goldSoft.withValues(alpha: 0.85),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RosterError extends StatelessWidget {
  const _RosterError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(
          Icons.cloud_off_outlined,
          color: Colors.white.withValues(alpha: 0.7),
          size: 34,
        ),
        const SizedBox(height: 10),
        Text(
          'Could not load the team roster.\nCheck your connection.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.75),
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onRetry,
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
          ),
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Try again'),
        ),
      ],
    );
  }
}

/// Soft ambient disc behind the gradient — the same furniture the splash
/// uses, so every pre-workspace screen shares one light source.
class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}
