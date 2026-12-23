import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

/// The PIN display — a large slotted field, not a row of tiny dots.
///
/// Each digit lands in its own rounded slot so the entry reads like a real
/// input from across the counter, the next slot is lit in gold, and the whole
/// field shakes on a failed attempt ([shakeTick] increments).
class PinField extends StatefulWidget {
  const PinField({
    super.key,
    required this.length,
    this.maxLength = 6,
    this.shakeTick = 0,
    this.error = false,
  });

  final int length;
  final int maxLength;
  final int shakeTick;
  final bool error;

  @override
  State<PinField> createState() => _PinFieldState();
}

class _PinFieldState extends State<PinField>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );

  @override
  void didUpdateWidget(PinField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shakeTick != oldWidget.shakeTick) {
      _shake.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // PINs are 4–6 digits, so the slots grow with the input: a 4-digit PIN
    // fills every visible slot — the visual signal that the entry is complete
    // and the enter key is ready. Typing a 5th or 6th digit grows the row.
    final slots = (widget.length < 4 ? 4 : widget.length).clamp(
      4,
      widget.maxLength,
    );

    return AnimatedBuilder(
      animation: _shake,
      builder: (context, child) {
        final t = _shake.value;
        final dx = t == 0 ? 0.0 : 16 * (1 - t) * math.sin(t * 4 * math.pi);
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
      child: Semantics(
        label: 'PIN',
        value: '${widget.length} of ${widget.maxLength} digits entered',
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 352),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: widget.error
                    ? const Color(0xFFFF8F8F).withValues(alpha: 0.8)
                    : Colors.white.withValues(alpha: 0.16),
                width: 1.4,
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final gap = slots >= 5 ? 8.0 : 10.0;
                // Half a pixel of slack so fractional slot widths can never
                // round the row past its constraint.
                final slotWidth =
                    ((constraints.maxWidth - gap * (slots - 1) - 0.5) / slots)
                        .clamp(34.0, 54.0);
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < slots; i++) ...[
                      if (i > 0) SizedBox(width: gap),
                      _PinSlot(
                        width: slotWidth,
                        filled: i < widget.length,
                        // Only the slot that will take the next digit glows.
                        active:
                            i == widget.length &&
                            widget.length < widget.maxLength,
                        error: widget.error,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _PinSlot extends StatelessWidget {
  const _PinSlot({
    required this.width,
    required this.filled,
    required this.active,
    required this.error,
  });

  final double width;
  final bool filled;
  final bool active;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final danger = const Color(0xFFFF8F8F);
    final border = error
        ? danger.withValues(alpha: 0.8)
        : filled
        ? JadeTheme.gold.withValues(alpha: 0.7)
        : active
        ? JadeTheme.gold
        : Colors.white.withValues(alpha: 0.16);

    // The size is fixed by the row, so only the decoration animates between
    // empty, active, filled and error — the slot count changes never resize.
    return SizedBox(
      width: width,
      height: 50,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: error
              ? danger.withValues(alpha: 0.12)
              : filled
              ? JadeTheme.gold.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: active ? 0.12 : 0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border, width: active || error ? 1.9 : 1.2),
          boxShadow: active && !error
              ? [
                  BoxShadow(
                    color: JadeTheme.gold.withValues(alpha: 0.22),
                    blurRadius: 14,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Center(
          child: AnimatedScale(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutBack,
            scale: filled ? 1 : 0.01,
            child: Container(
              height: 12,
              width: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: error ? danger : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Numeric keypad with springy press feedback and thumb-natural Android
/// placement (`back` bottom-left, `enter` bottom-right).
///
/// The keys are sized from both the width and the height the parent offers, so
/// the pad is as large as the sheet allows and still fits four rows on every
/// Android viewport — a 5" 360×640 phone, a foldable, or a tablet. Inside an
/// unbounded parent (a scroll fallback) it sizes from the width alone.
class PinPad extends StatelessWidget {
  const PinPad({
    super.key,
    required this.onDigit,
    required this.onBackspace,
    required this.onSubmit,
    this.canSubmit = false,
    this.enabled = true,
    this.maxKeySize = 80,
  });

  final ValueChanged<int> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onSubmit;
  final bool canSubmit;
  final bool enabled;
  final double maxKeySize;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    const gap = 12.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final widthKey = (constraints.maxWidth - gap * 2) / 3;
        final heightKey = constraints.maxHeight.isFinite
            ? (constraints.maxHeight - gap * 3) / 4
            : double.infinity;
        // Never below 44dp — the Android touch-target floor.
        final keySize = math
            .min(math.min(widthKey, heightKey), maxKeySize)
            .clamp(44.0, maxKeySize);

        Widget row(List<Widget> keys) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: keys,
        );

        Widget key(
          String label, {
          IconData? icon,
          String? semanticLabel,
          VoidCallback? onTap,
          bool accent = false,
          Color? color,
        }) => _PadKey(
          size: keySize,
          label: label,
          icon: icon,
          semanticLabel: semanticLabel,
          accent: accent,
          color: color,
          onTap: enabled ? onTap : null,
        );

        final pad = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final digits in const [
              [1, 2, 3],
              [4, 5, 6],
              [7, 8, 9],
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: gap),
                child: row([
                  for (final digit in digits)
                    key('$digit', onTap: () => onDigit(digit)),
                ]),
              ),
            row([
              key(
                'back',
                icon: Icons.backspace_outlined,
                semanticLabel: 'Delete',
                onTap: onBackspace,
                color: colors.muted,
              ),
              key('0', onTap: () => onDigit(0)),
              key(
                'enter',
                icon: Icons.check_rounded,
                semanticLabel: 'Enter',
                accent: true,
                onTap: canSubmit ? onSubmit : null,
              ),
            ]),
          ],
        );

        // Last-resort guard for extreme viewports (large system font scaling,
        // tiny landscape splits): the pad keeps its 44dp keys and scrolls
        // instead of painting an overflow banner.
        final needed = keySize * 4 + gap * 3;
        final mustScroll =
            constraints.maxHeight.isFinite && constraints.maxHeight < needed;

        return Opacity(
          opacity: enabled ? 1 : 0.45,
          child: mustScroll
              ? SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: pad,
                )
              : pad,
        );
      },
    );
  }
}

class _PadKey extends StatefulWidget {
  const _PadKey({
    required this.size,
    required this.label,
    this.icon,
    this.semanticLabel,
    this.onTap,
    this.accent = false,
    this.color,
  });

  final double size;
  final String label;
  final IconData? icon;
  final String? semanticLabel;
  final VoidCallback? onTap;
  final bool accent;
  final Color? color;

  @override
  State<_PadKey> createState() => _PadKeyState();
}

class _PadKeyState extends State<_PadKey> with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 120),
    reverseDuration: const Duration(milliseconds: 200),
  );

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  void _handleTap() {
    HapticFeedback.selectionClick();
    // The key can unmount mid-animation (successful login tears down the
    // tree) — never reverse a disposed controller.
    _press.forward(from: 0).then((_) {
      if (mounted) _press.reverse();
    });
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final enabled = widget.onTap != null;
    final background = widget.accent
        ? (enabled ? JadeTheme.jade : colors.muted.withValues(alpha: 0.22))
        : colors.surfaceAlt;
    final foreground = widget.accent
        ? Colors.white
        : widget.color ?? colors.text;

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: ScaleTransition(
        scale: Tween(
          begin: 1.0,
          end: 0.88,
        ).animate(CurvedAnimation(parent: _press, curve: Curves.easeOut)),
        child: Material(
          color: background,
          shape: const CircleBorder(),
          elevation: widget.accent && enabled ? 3 : 0,
          shadowColor: JadeTheme.jadeDeep.withValues(alpha: 0.4),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: enabled ? _handleTap : null,
            child: SizedBox(
              height: widget.size,
              width: widget.size,
              child: Center(
                child: widget.icon != null
                    ? Icon(
                        widget.icon,
                        size: widget.size * 0.34,
                        color: foreground,
                      )
                    : Text(
                        widget.label,
                        style: TextStyle(
                          fontSize: widget.size * 0.38,
                          fontWeight: FontWeight.w600,
                          color: foreground,
                          fontFeatures: JadeTheme.tabularFigures,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
