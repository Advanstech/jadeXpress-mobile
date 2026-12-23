import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';

/// What credential is being recovered — drives copy, validation and the
/// pair of API endpoints used (`forgot-pin`/`reset-pin` vs the password pair).
enum RecoveryKind { pin, password }

/// Two-step OTP recovery flow in a keyboard-safe modal sheet:
///   1. work email  → `POST /auth/forgot-{pin,password}` (OTP emailed)
///   2. OTP + new secret → `POST /auth/reset-{pin,password}`
Future<bool> showRecoverySheet(
  BuildContext context, {
  required ApiClient api,
  required RecoveryKind kind,
  String? initialEmail,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) =>
        _RecoverySheet(api: api, kind: kind, initialEmail: initialEmail),
  );
  return result ?? false;
}

class _RecoverySheet extends StatefulWidget {
  const _RecoverySheet({
    required this.api,
    required this.kind,
    this.initialEmail,
  });

  final ApiClient api;
  final RecoveryKind kind;
  final String? initialEmail;

  @override
  State<_RecoverySheet> createState() => _RecoverySheetState();
}

class _RecoverySheetState extends State<_RecoverySheet> {
  final _email = TextEditingController();
  final _otp = TextEditingController();
  final _secret = TextEditingController();
  final _confirm = TextEditingController();

  final _otpFocus = FocusNode();
  final _secretFocus = FocusNode();
  final _confirmFocus = FocusNode();

  int _step = 0; // 0 = email, 1 = otp + new secret, 2 = success
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  bool get _isPin => widget.kind == RecoveryKind.pin;

  @override
  void initState() {
    super.initState();
    _email.text = widget.initialEmail ?? '';
  }

  @override
  void dispose() {
    _email.dispose();
    _otp.dispose();
    _secret.dispose();
    _confirm.dispose();
    _otpFocus.dispose();
    _secretFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  String get _secretLabel => _isPin ? 'New PIN' : 'New password';

  String? _validateSecret(String value) {
    if (_isPin) {
      if (!RegExp(r'^\d{4,6}$').hasMatch(value)) {
        return 'PIN must be 4–6 digits.';
      }
    } else if (value.length < 8) {
      return 'Password must be at least 8 characters.';
    }
    return null;
  }

  Future<void> _requestOtp() async {
    final email = _email.text.trim().toLowerCase();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Enter the work email on your staff profile.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.post(
        'auth/forgot-${_isPin ? 'pin' : 'password'}',
        body: {'email': email},
      );
      if (mounted) setState(() => _step = 1);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not reach the server. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    final otp = _otp.text.trim();
    final secret = _isPin ? _secret.text.trim() : _secret.text;
    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      setState(() => _error = 'Enter the 6-digit code from your email.');
      return;
    }
    final secretError = _validateSecret(secret);
    if (secretError != null) {
      setState(() => _error = secretError);
      return;
    }
    if (secret != (_isPin ? _confirm.text.trim() : _confirm.text)) {
      setState(() => _error = 'The two entries do not match.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.post(
        'auth/reset-${_isPin ? 'pin' : 'password'}',
        body: {
          'email': _email.text.trim().toLowerCase(),
          'otpCode': otp,
          'newSecret': secret,
        },
      );
      if (mounted) setState(() => _step = 2);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not reach the server. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: switch (_step) {
                0 => _buildEmailStep(colors),
                1 => _buildResetStep(colors),
                _ => _buildSuccess(colors),
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmailStep(JadeColors colors) {
    return Column(
      key: const ValueKey('email-step'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Reset your ${_isPin ? 'PIN' : 'password'}',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Enter the work email on your staff profile. We will send a '
          '6-digit code to verify it is you.',
          style: TextStyle(color: colors.muted, height: 1.45),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.send,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          enabled: !_busy,
          scrollPadding: const EdgeInsets.only(bottom: 100),
          onSubmitted: (_) => _busy ? null : _requestOtp(),
          decoration: const InputDecoration(
            labelText: 'Work email',
            hintText: 'you@jadexpress.com',
            prefixIcon: Icon(Icons.alternate_email, size: 20),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 14),
          InlineError(title: 'Could not send code', message: _error!),
        ],
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _busy ? null : _requestOtp,
          child: _busy
              ? const SizedBox(
                  height: 21,
                  width: 21,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              : const Text('Email me a code'),
        ),
      ],
    );
  }

  Widget _buildResetStep(JadeColors colors) {
    return Column(
      key: const ValueKey('reset-step'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Check your email',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'A 6-digit code was sent to ${_email.text.trim()}. Enter it with '
          'your new ${_isPin ? 'PIN' : 'password'}.',
          style: TextStyle(color: colors.muted, height: 1.45),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _otp,
          focusNode: _otpFocus,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 6,
          enabled: !_busy,
          scrollPadding: const EdgeInsets.only(bottom: 120),
          onSubmitted: (_) => _secretFocus.requestFocus(),
          decoration: const InputDecoration(
            labelText: '6-digit code',
            counterText: '',
            prefixIcon: Icon(Icons.pin_outlined, size: 20),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _secret,
          focusNode: _secretFocus,
          obscureText: _isPin || _obscure,
          keyboardType: _isPin
              ? TextInputType.number
              : TextInputType.visiblePassword,
          textInputAction: TextInputAction.next,
          inputFormatters: _isPin
              ? [FilteringTextInputFormatter.digitsOnly]
              : null,
          maxLength: _isPin ? 6 : null,
          enabled: !_busy,
          scrollPadding: const EdgeInsets.only(bottom: 120),
          onSubmitted: (_) => _confirmFocus.requestFocus(),
          decoration: InputDecoration(
            labelText: _isPin ? '$_secretLabel (4–6 digits)' : _secretLabel,
            counterText: '',
            prefixIcon: Icon(
              _isPin ? Icons.dialpad_outlined : Icons.lock_outline,
              size: 20,
            ),
            suffixIcon: _isPin
                ? null
                : IconButton(
                    tooltip: _obscure ? 'Show' : 'Hide',
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 20,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _confirm,
          focusNode: _confirmFocus,
          obscureText: _isPin || _obscure,
          keyboardType: _isPin
              ? TextInputType.number
              : TextInputType.visiblePassword,
          textInputAction: TextInputAction.done,
          inputFormatters: _isPin
              ? [FilteringTextInputFormatter.digitsOnly]
              : null,
          maxLength: _isPin ? 6 : null,
          enabled: !_busy,
          scrollPadding: const EdgeInsets.only(bottom: 120),
          onSubmitted: (_) => _busy ? null : _reset(),
          decoration: InputDecoration(
            labelText: 'Confirm ${_isPin ? 'PIN' : 'password'}',
            counterText: '',
            prefixIcon: Icon(
              _isPin ? Icons.dialpad_outlined : Icons.lock_outline,
              size: 20,
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 14),
          InlineError(title: 'Reset failed', message: _error!),
        ],
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _busy ? null : _reset,
          child: _busy
              ? const SizedBox(
                  height: 21,
                  width: 21,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              : Text('Set new ${_isPin ? 'PIN' : 'password'}'),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                  _step = 0;
                  _error = null;
                }),
          child: const Text('Use a different email'),
        ),
      ],
    );
  }

  Widget _buildSuccess(JadeColors colors) {
    return Column(
      key: const ValueKey('success-step'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Center(
          child: Container(
            height: 74,
            width: 74,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.check_circle_outline_rounded,
              color: colors.primary,
              size: 42,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          '${_isPin ? 'PIN' : 'Password'} reset',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          'You can sign in now with your new '
          '${_isPin ? 'PIN' : 'password'}.',
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.muted, height: 1.45),
        ),
        const SizedBox(height: 22),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Back to sign in'),
        ),
      ],
    );
  }
}
