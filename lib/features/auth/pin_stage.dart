import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import 'pin_pad.dart';

/// The PIN stage of sign-in, from the identity card down to the keypad sheet.
///
/// It is a single screen on purpose: the profile you are unlocking, the field
/// you type into and the pad you type with all sit in one viewport. The pad is
/// bottom-anchored and takes every pixel left over, so a 360×640 Android phone,
/// a 412×915 phone, a foldable and a tablet all get the largest pad that fits
/// without scrolling.
class PinStage extends StatelessWidget {
  const PinStage({
    super.key,
    required this.firstName,
    required this.lastName,
    required this.roleLabel,
    required this.roleLevel,
    this.avatarUrl,
    required this.pinLength,
    this.error,
    this.pinError = false,
    this.shakeTick = 0,
    this.busy = false,
    required this.onDigit,
    required this.onBackspace,
    required this.onSubmit,
    required this.onBack,
    required this.onForgot,
  });

  final String firstName;
  final String lastName;
  final String roleLabel;
  final int roleLevel;
  final String? avatarUrl;
  final int pinLength;
  final String? error;
  final bool pinError;
  final int shakeTick;
  final bool busy;
  final ValueChanged<int> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onSubmit;
  final VoidCallback? onBack;
  final VoidCallback? onForgot;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        // Small portrait phones (360×640 and friends) trim the identity block
        // a little so the whole flow still stays on one screen.
        final dense = height < 700;
        // Only genuinely degenerate heights (landscape, split screen) scroll —
        // the pad then grows from the width instead of the leftover height.
        // 552dp is the smallest content height where the dense header plus a
        // 44dp-key pad still fit on one screen.
        final fill = height >= 552;

        final sheet = AuthSheet(
          child: PinPad(
            onDigit: onDigit,
            onBackspace: onBackspace,
            onSubmit: onSubmit,
            canSubmit: pinLength >= 4,
            enabled: !busy,
          ),
        );

        final content = Column(
          children: [
            _PinTopBar(
              onBack: busy ? null : onBack,
              onForgot: busy ? null : onForgot,
            ),
            _IdentityHeader(
              firstName: firstName,
              lastName: lastName,
              roleLabel: roleLabel,
              roleLevel: roleLevel,
              avatarUrl: avatarUrl,
              dense: dense,
            ),
            SizedBox(height: dense ? 10 : 16),
            _PinPrompt(
              dense: dense,
              busy: busy,
              error: error,
              child: PinField(
                length: pinLength,
                shakeTick: shakeTick,
                error: pinError,
              ),
            ),
            SizedBox(height: dense ? 10 : 16),
            if (fill)
              Expanded(
                child: Align(alignment: Alignment.bottomCenter, child: sheet),
              )
            else
              sheet,
          ],
        );

        if (fill) return content;
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: content,
        );
      },
    );
  }
}

/// Slim bar above the identity block: back to the roster on the left, PIN
/// recovery on the right. Keeping recovery off the keypad leaves the whole
/// sheet to the pad — the difference between fitting and scrolling on a small
/// Android phone.
class _PinTopBar extends StatelessWidget {
  const _PinTopBar({this.onBack, this.onForgot});

  final VoidCallback? onBack;
  final VoidCallback? onForgot;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      child: Row(
        children: [
          Tooltip(
            message: 'Change user',
            child: Material(
              color: Colors.white.withValues(alpha: 0.10),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onBack,
                child: SizedBox(
                  height: 44,
                  width: 44,
                  child: Icon(
                    Icons.arrow_back_rounded,
                    size: 22,
                    color: Colors.white.withValues(
                      alpha: onBack == null ? 0.4 : 1,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: onForgot,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white.withValues(alpha: 0.85),
              disabledForegroundColor: Colors.white.withValues(alpha: 0.3),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              minimumSize: const Size(0, 40),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'Forgot PIN?',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// Who is signing in — the hero of this stage. A large ringed avatar, the full
/// name at display size, and the authority pill underneath, so the person
/// confirms their own profile at a glance before entering the PIN.
class _IdentityHeader extends StatelessWidget {
  const _IdentityHeader({
    required this.firstName,
    required this.lastName,
    required this.roleLabel,
    required this.roleLevel,
    required this.dense,
    this.avatarUrl,
  });

  final String firstName;
  final String lastName;
  final String roleLabel;
  final int roleLevel;
  final String? avatarUrl;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final name = '$firstName $lastName'.trim();
    return Column(
      children: [
        _AvatarBadge(
          firstName: firstName,
          lastName: lastName,
          avatarUrl: avatarUrl,
          radius: dense ? 23 : 29,
        ),
        SizedBox(height: dense ? 7 : 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            name.isEmpty ? 'Your profile' : name,
            textAlign: TextAlign.center,
            // One line on a short phone; a long name may wrap on taller ones.
            maxLines: dense ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white,
              fontSize: dense ? 21.5 : 25,
              fontWeight: FontWeight.w800,
              height: 1.12,
              letterSpacing: -0.5,
            ),
          ),
        ),
        SizedBox(height: dense ? 7 : 9),
        RoleBadge(roleLabel: roleLabel, roleLevel: roleLevel, onDark: true),
      ],
    );
  }
}

/// Initials in a gold ring — or the staff photo when the roster carries one.
class _AvatarBadge extends StatelessWidget {
  const _AvatarBadge({
    required this.firstName,
    required this.lastName,
    required this.radius,
    this.avatarUrl,
  });

  final String firstName;
  final String lastName;
  final String? avatarUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = avatarUrl;
    final fallback = InitialsAvatar(
      firstName: firstName,
      lastName: lastName,
      radius: radius,
      onDark: true,
    );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: 0.06),
        border: Border.all(
          color: JadeTheme.gold.withValues(alpha: 0.45),
          width: 1.6,
        ),
      ),
      child: url == null || url.isEmpty
          ? fallback
          : ClipOval(
              child: Image.network(
                url,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => fallback,
              ),
            ),
    );
  }
}

/// "Enter your PIN" / error / signing-in, above the large slotted [PinField].
///
/// The message zone has a fixed height, so swapping the prompt for an error or
/// a spinner never nudges the field or the keypad.
class _PinPrompt extends StatelessWidget {
  const _PinPrompt({
    required this.child,
    required this.dense,
    required this.busy,
    this.error,
  });

  final Widget child;
  final bool dense;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 42,
          child: Center(
            child: busy
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        height: 15,
                        width: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Signing you in…',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  )
                : error != null
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 26),
                    child: Text(
                      error!,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFFFC2C2),
                        fontSize: 14,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : Text(
                    'Enter your PIN',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.88),
                      fontSize: dense ? 17 : 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: child,
        ),
      ],
    );
  }
}

/// Rounded-top sheet that carries the keypad (or the password form) — the
/// native bottom-anchored surface. Springs up when its stage appears.
class AuthSheet extends StatelessWidget {
  const AuthSheet({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 30,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
      // Centred across the width but height-worth of its own content, so on a
      // tall phone the sheet hugs the keypad instead of swallowing the screen.
      child: Align(
        alignment: Alignment.center,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: child,
        ),
      ),
    );
  }
}
