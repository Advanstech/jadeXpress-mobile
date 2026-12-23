import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import 'pin_stage.dart';

/// The password sign-in stage: a short intro on the gradient and the form in
/// the same bottom-anchored [AuthSheet] the PIN keypad uses.
///
/// The intro is centred in the space above the form so a tall phone never
/// shows a title stranded at the top with an empty half-screen underneath.
/// When the keyboard opens (or the device is short) the whole stage becomes
/// scrollable instead of overflowing — no inset bookkeeping needed.
class PasswordStage extends StatelessWidget {
  const PasswordStage({
    super.key,
    required this.formKey,
    required this.emailController,
    required this.passwordController,
    required this.showPassword,
    required this.onTogglePassword,
    required this.busy,
    required this.onSubmit,
    required this.onBack,
    required this.onForgotPassword,
    this.staffName,
    this.staffRoleLabel,
    this.error,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController emailController;
  final TextEditingController passwordController;

  /// When the staff member was picked from the roster the sheet shows their
  /// identity and asks only for the password — the server resolves the
  /// account by staffId, exactly like the web POS, so no email is typed.
  final String? staffName;
  final String? staffRoleLabel;
  final bool showPassword;
  final VoidCallback onTogglePassword;
  final bool busy;
  final VoidCallback onSubmit;
  final VoidCallback onBack;
  final VoidCallback onForgotPassword;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PasswordTopBar(onBack: busy ? null : onBack),
                  // An error grows the form; the hero collapses so the
                  // fields and the button stay on screen without scrolling.
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        physics: const ClampingScrollPhysics(),
                        child: _PasswordIntro(compact: error != null),
                      ),
                    ),
                  ),
                  AuthSheet(
                    child: AutofillGroup(
                      child: Form(
                        key: formKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (staffName != null)
                              _StaffIdentityTile(
                                name: staffName!,
                                roleLabel: staffRoleLabel,
                              )
                            else
                              TextFormField(
                                controller: emailController,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.username],
                                autocorrect: false,
                                enabled: !busy,
                                validator: (value) {
                                  final email = value?.trim() ?? '';
                                  if (email.isEmpty) {
                                    return 'Enter your work email.';
                                  }
                                  if (!email.contains('@')) {
                                    return 'Enter a valid email address.';
                                  }
                                  return null;
                                },
                                decoration: const InputDecoration(
                                  labelText: 'Work email',
                                  hintText: 'you@jadexpress.com',
                                  prefixIcon: Icon(
                                    Icons.alternate_email,
                                    size: 20,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: passwordController,
                              obscureText: !showPassword,
                              textInputAction: TextInputAction.done,
                              autofillHints: const [AutofillHints.password],
                              enabled: !busy,
                              onFieldSubmitted: (_) => onSubmit(),
                              validator: (value) => (value ?? '').isEmpty
                                  ? 'Enter your password.'
                                  : null,
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(
                                  Icons.lock_outline,
                                  size: 20,
                                ),
                                suffixIcon: IconButton(
                                  tooltip: showPassword
                                      ? 'Hide password'
                                      : 'Show password',
                                  onPressed: onTogglePassword,
                                  icon: Icon(
                                    showPassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                            if (error != null) ...[
                              const SizedBox(height: 16),
                              InlineError(
                                title: 'Sign-in unsuccessful',
                                message: error!,
                              ),
                            ],
                            const SizedBox(height: 20),
                            FilledButton(
                              onPressed: busy ? null : onSubmit,
                              child: busy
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
                                  : const Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            'Enter workspace',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        SizedBox(width: 9),
                                        Icon(
                                          Icons.arrow_forward_rounded,
                                          size: 19,
                                        ),
                                      ],
                                    ),
                            ),
                            Align(
                              child: TextButton(
                                onPressed: busy ? null : onForgotPassword,
                                child: const Text('Forgot password?'),
                              ),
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
        );
      },
    );
  }
}

/// Read-only identity row in the sheet — mirrors the filled input decoration
/// so it sits naturally where the email field used to be.
class _StaffIdentityTile extends StatelessWidget {
  const _StaffIdentityTile({required this.name, this.roleLabel});

  final String name;
  final String? roleLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final parts = name.trim().split(RegExp(r'\s+'));
    final initials = parts
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0])
        .join()
        .toUpperCase();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: colors.primaryContainer,
            child: Text(
              initials.isEmpty ? 'JX' : initials,
              style: TextStyle(
                color: colors.onPrimaryContainer,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (roleLabel != null)
                  Text(
                    roleLabel!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          Icon(Icons.lock_outline_rounded, size: 17, color: colors.muted),
        ],
      ),
    );
  }
}

class _PasswordTopBar extends StatelessWidget {
  const _PasswordTopBar({this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      child: Row(
        children: [
          Tooltip(
            message: 'Back to PIN sign-in',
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
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Password sign-in',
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
    );
  }
}

/// The hero text on the gradient — larger than the old 13.5px sentence and
/// centred, so it reads as the heading of this stage rather than a footnote.
class _PasswordIntro extends StatelessWidget {
  const _PasswordIntro({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(26, compact ? 14 : 22, 26, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!compact) ...[
              Container(
                height: 56,
                width: 56,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.10),
                  border: Border.all(
                    color: JadeTheme.gold.withValues(alpha: 0.35),
                  ),
                ),
                child: const Icon(
                  Icons.lock_outline_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(height: 16),
            ],
            Text(
              'Use your password',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 20 : 25,
                fontWeight: FontWeight.w800,
                height: 1.15,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 9),
            Text(
              'Your PIN is the fastest way in. Use your password '
              'when your PIN is not available.',
              textAlign: TextAlign.center,
              maxLines: compact ? 2 : null,
              overflow: compact ? TextOverflow.ellipsis : null,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.75),
                fontSize: 14.5,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
