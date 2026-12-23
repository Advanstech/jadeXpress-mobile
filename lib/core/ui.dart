import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Shared page geometry helpers so screens look balanced on narrow Android
/// phones (360dp), large phones, foldables, and tablets with gesture insets.
class ResponsiveLayout {
  static const double maxContentWidth = 760;

  /// Horizontal gutter for page content. In landscape the notch / camera
  /// cutout (and any side gesture inset) sits on the left or right edge and
  /// reaches the app as [MediaQueryData.padding]; the gutter never drops below
  /// that inset plus breathing room, and stays symmetric so centred content
  /// remains centred.
  static double horizontalPadding(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final double base;
    if (width >= 900) {
      base = math.max(24, (width - maxContentWidth) / 2);
    } else if (width >= 600) {
      base = math.max(24, (width - 620) / 2);
    } else {
      base = 18;
    }
    final display = MediaQuery.paddingOf(context);
    final cutout = math.max(display.left, display.right);
    if (cutout <= 0) return base;
    return math.max(base, cutout + 12);
  }

  static EdgeInsets listPadding(
    BuildContext context, {
    double top = 16,
    double bottom = 28,
    bool includeBottomSafeArea = true,
  }) {
    final h = horizontalPadding(context);
    final safeBottom = includeBottomSafeArea
        ? MediaQuery.paddingOf(context).bottom
        : 0.0;
    return EdgeInsets.fromLTRB(h, top, h, bottom + safeBottom);
  }
}

/// The leaf mark sits inside an emerald squircle so it stays sharp and well-
/// integrated on both light and dark surfaces. `logo-leaf.png` is trimmed to
/// the leaf, and the 18% inset matches the leaf's share of the launcher icon.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 44, this.onDark = false});

  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: size,
      width: size,
      padding: EdgeInsets.all(size * 0.18),
      decoration: BoxDecoration(
        gradient: onDark ? null : JadeTheme.heroGradient,
        color: onDark ? Colors.white.withValues(alpha: 0.12) : null,
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(
          color: onDark
              ? JadeTheme.goldSoft.withValues(alpha: 0.28)
              : JadeTheme.gold.withValues(alpha: 0.35),
        ),
        boxShadow: onDark
            ? null
            : [
                BoxShadow(
                  color: JadeTheme.jadeDeep.withValues(alpha: 0.18),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Image.asset('assets/branding/logo-leaf.png', fit: BoxFit.contain),
    );
  }
}

class BrandLockup extends StatelessWidget {
  const BrandLockup({super.key, this.onDark = false, this.markSize = 42});

  final bool onDark;
  final double markSize;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final foreground = onDark ? Colors.white : colors.text;
    // On a 320dp board with the OS at 1.3x the wordmark alone can outgrow its
    // slot. It shrinks a hair instead of pushing whatever sits beside it off
    // the screen — the same rule as the page titles.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          BrandMark(size: markSize, onDark: onDark),
          const SizedBox(width: 11),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'JadeXpress',
                style: TextStyle(
                  color: foreground,
                  fontSize: 19,
                  height: 1.12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.35,
                ),
              ),
              Text(
                'EXECUTIVE',
                style: TextStyle(
                  color: onDark ? JadeTheme.goldSoft : colors.primary,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2.0,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class PageIntro extends StatelessWidget {
  const PageIntro({
    super.key,
    required this.title,
    required this.subtitle,
    this.eyebrow,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final String? eyebrow;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (eyebrow != null) ...[
                // The kicker above every page title. It used to be 10px with
                // 1.35 tracking, the first thing a low-vision reader loses.
                Text(
                  eyebrow!.toUpperCase(),
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
              ],
              Text(title, style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: TextStyle(color: colors.muted, height: 1.45),
              ),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 12), trailing!],
      ],
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: TextStyle(fontSize: 13, color: colors.muted),
                ),
              ],
            ],
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ],
    );
  }
}

/// Two or three headline metrics inside one card, split by painted hairlines.
///
/// This is deliberately **not** `IntrinsicHeight(Row(...))`. The figures inside
/// a metric tile are `MoneyText`s, and MoneyText measures its own width with a
/// `LayoutBuilder`; a `LayoutBuilder` cannot answer an intrinsic-height query,
/// so an `IntrinsicHeight` above one aborts the whole layout with
/// `RenderBox was not laid out` (the overview dashboard crash of 2026-12-04).
/// One card, a plain `Row` and foreground-painted dividers give the same aligned
/// strip without measuring anything's intrinsic size.
class JadeMetricRow extends StatelessWidget {
  const JadeMetricRow({
    super.key,
    required this.children,
    this.flexes,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
  });

  final List<Widget> children;

  /// Relative widths; defaults to an even split.
  final List<int>? flexes;

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final flex = flexes ?? List<int>.filled(children.length, 1);
    assert(flex.length == children.length, 'one flex per metric');
    final total = flex.fold<int>(0, (sum, value) => sum + value);
    var seen = 0;
    final splits = <double>[];
    for (final value in flex.take(flex.length - 1)) {
      seen += value;
      splits.add(seen / total);
    }
    return Card(
      child: CustomPaint(
        foregroundPainter: _MetricDividers(color: colors.line, splits: splits),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < children.length; i++)
                Expanded(
                  flex: flex[i],
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      i == 0 ? padding.left : padding.left - 4,
                      padding.top,
                      i == children.length - 1
                          ? padding.right
                          : padding.right - 4,
                      padding.bottom,
                    ),
                    child: children[i],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hairlines between the cells of a [JadeMetricRow]. Painting them keeps the
/// card height driven by content, so nothing has to measure the tallest cell.
class _MetricDividers extends CustomPainter {
  const _MetricDividers({required this.color, required this.splits});

  final Color color;
  final List<double> splits;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (final split in splits) {
      final x = size.width * split;
      canvas.drawLine(
        Offset(x, 10),
        Offset(x, math.max(10, size.height - 10)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_MetricDividers oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.splits.length != splits.length ||
      !_sameSplits(oldDelegate.splits, splits);

  static bool _sameSplits(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class JadeIconBox extends StatelessWidget {
  const JadeIconBox(
    this.icon, {
    super.key,
    this.size = 44,
    this.color,
    this.background,
  });

  final IconData icon;
  final double size;
  final Color? color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      height: size,
      width: size,
      decoration: BoxDecoration(
        color: background ?? colors.primaryContainer,
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(icon, size: size * 0.48, color: color ?? colors.primary),
    );
  }
}

class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({
    super.key,
    required this.firstName,
    required this.lastName,
    this.radius = 24,
    this.onDark = false,
  });

  final String? firstName;
  final String? lastName;
  final double radius;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final first = (firstName ?? '').trim();
    final last = (lastName ?? '').trim();
    final value =
        '${first.isEmpty ? '' : first[0]}${last.isEmpty ? '' : last[0]}';
    return CircleAvatar(
      radius: radius,
      backgroundColor: onDark
          ? Colors.white.withValues(alpha: 0.14)
          : colors.primaryContainer,
      child: Text(
        value.isEmpty ? 'JX' : value.toUpperCase(),
        style: TextStyle(
          color: onDark ? Colors.white : colors.onPrimaryContainer,
          fontSize: radius * 0.65,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Executive authority pill for owners, managers, and supervisors.
class RoleBadge extends StatelessWidget {
  const RoleBadge({
    super.key,
    required this.roleLabel,
    required this.roleLevel,
    this.onDark = false,
  });

  final String roleLabel;
  final int roleLevel;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final isExecutive = roleLevel >= 5;
    final icon = isExecutive
        ? Icons.workspace_premium_rounded
        : roleLevel >= 4
        ? Icons.shield_outlined
        : Icons.verified_user_outlined;
    final fg = onDark
        ? JadeTheme.goldSoft
        : (isExecutive ? JadeTheme.jadeDeep : colors.onPrimaryContainer);
    final bg = onDark
        ? Colors.white.withValues(alpha: 0.12)
        : (isExecutive ? JadeTheme.goldSoft : colors.primaryContainer);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: onDark
              ? JadeTheme.goldSoft.withValues(alpha: 0.25)
              : (isExecutive
                    ? JadeTheme.gold.withValues(alpha: 0.45)
                    : colors.line),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 5),
          Text(
            roleLabel.toUpperCase(),
            style: TextStyle(
              color: fg,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.75,
            ),
          ),
        ],
      ),
    );
  }
}

/// Week-over-week or period delta pill.
class TrendBadge extends StatelessWidget {
  const TrendBadge({
    super.key,
    required this.percent,
    this.suffix = 'vs last wk',
    this.onDark = false,
  });

  final int percent;
  final String suffix;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final positive = percent >= 0;
    final fg = onDark
        ? (positive ? JadeTheme.goldSoft : const Color(0xFFFFB4B4))
        : (positive ? colors.primaryStrong : colors.danger);
    final bg = onDark
        ? Colors.white.withValues(alpha: 0.12)
        : (positive
              ? colors.primaryContainer
              : colors.danger.withValues(alpha: 0.12));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            positive ? Icons.trending_up_rounded : Icons.trending_down_rounded,
            size: 13,
            color: fg,
          ),
          const SizedBox(width: 4),
          Text(
            '${positive ? '+' : ''}$percent% $suffix',
            style: TextStyle(
              color: fg,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

/// A quietly pulsing block that sketches a piece of the page still arriving.
///
/// It is deliberately a plain `Container` with an animated colour, not a
/// shimmer shader: the manager app runs on cheap phones, and a screenful of
/// `SaveLayer`s for a two-second wait is not worth the frame budget.
class JadeSkeleton extends StatefulWidget {
  const JadeSkeleton({
    super.key,
    this.height = 16,
    this.width,
    this.radius = 12,
  });

  final double height;
  final double? width;
  final double radius;

  @override
  State<JadeSkeleton> createState() => _JadeSkeletonState();
}

class _JadeSkeletonState extends State<JadeSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_pulse.value);
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Color.lerp(colors.surfaceAlt, colors.line, 0.15 + t * 0.55),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        );
      },
    );
  }
}

/// The waiting state for a first fetch: a sketch of the card layout that is
/// about to appear, so the page never flashes a spinner over empty cream.
class LoadingState extends StatelessWidget {
  const LoadingState({super.key, this.label = 'Getting the latest…'});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return SingleChildScrollView(
      // Scrollable purely as an overflow guard: on a short board the sketch is
      // taller than the viewport and must never throw a layout error.
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const JadeSkeleton(height: 92, radius: 20),
                const SizedBox(height: 14),
                const Row(
                  children: [
                    Expanded(child: JadeSkeleton(height: 84, radius: 18)),
                    SizedBox(width: 12),
                    Expanded(child: JadeSkeleton(height: 84, radius: 18)),
                  ],
                ),
                const SizedBox(height: 20),
                const JadeSkeleton(width: 132, height: 15, radius: 8),
                const SizedBox(height: 12),
                for (var i = 0; i < 3; i++) ...[
                  const JadeSkeleton(height: 62, radius: 16),
                  const SizedBox(height: 12),
                ],
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: colors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 56, 28, 28),
      children: [
        const SizedBox(height: 12),
        Center(child: JadeIconBox(icon, size: 68, color: colors.muted)),
        const SizedBox(height: 20),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (message != null) ...[
          const SizedBox(height: 8),
          Text(
            message!,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.muted, height: 1.5),
          ),
        ],
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: 22),
          Center(
            child: OutlinedButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(actionLabel!),
            ),
          ),
        ],
      ],
    );
  }
}

class InlineError extends StatelessWidget {
  const InlineError({
    super.key,
    required this.message,
    this.onRetry,
    this.title = 'We couldn’t load this',
  });

  final String message;
  final VoidCallback? onRetry;
  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.danger.withValues(alpha: 0.055),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.danger.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline, color: colors.danger, size: 20),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.danger,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(message, style: const TextStyle(height: 1.45)),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Try again'),
            ),
          ],
        ],
      ),
    );
  }
}

/// An amber advisory — the data loaded fine, but it needs attention.
/// `InlineError` is reserved for failed requests.
class InlineWarning extends StatelessWidget {
  const InlineWarning({super.key, required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.warning.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: colors.warning, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: colors.warning,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(message, style: const TextStyle(height: 1.45)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Colour is always paired with text and a dot, never used as the only cue.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status, this.compact = false});

  final String? status;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final value = (status ?? '').toLowerCase();
    if (value.isEmpty) return const SizedBox.shrink();

    final color = switch (value) {
      'completed' ||
      'approved' ||
      'captured' ||
      'authorized' ||
      'active' ||
      'paid' ||
      'live' => colors.primary,
      'failed' ||
      'rejected' ||
      'cancelled' ||
      'voided' ||
      'expired' ||
      'coming_soon' => colors.danger,
      _ => colors.warning,
    };
    final label = value.replaceAll('_', ' ');

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 4 : 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: 5,
            width: 5,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// The one search field used across the app.
///
/// It is deliberately plain: a real keyboard search key instead of a fake
/// arrow button, no autocorrect or smart quotes (this searches codes, names and
/// invoice numbers), a clear button that appears only once something is typed,
/// and tapping anywhere outside dismisses the keyboard.
class JadeSearchField extends StatelessWidget {
  const JadeSearchField({
    super.key,
    required this.controller,
    required this.onSearch,
    this.onChanged,
    this.hintText = 'Search',
    this.autofocus = false,
  });

  final TextEditingController controller;

  /// Fired with the trimmed text on the keyboard's search key, on the clear
  /// button, and with `''` when the field is emptied.
  final ValueChanged<String> onSearch;

  /// Optional live filtering while typing; omit to search on submit only.
  final ValueChanged<String>? onChanged;

  final String hintText;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        return TextField(
          controller: controller,
          textInputAction: TextInputAction.search,
          keyboardType: TextInputType.text,
          textCapitalization: TextCapitalization.none,
          autocorrect: false,
          enableSuggestions: false,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          autofocus: autofocus,
          onChanged: onChanged,
          onSubmitted: (raw) => onSearch(raw.trim()),
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          decoration: InputDecoration(
            hintText: hintText,
            prefixIcon: const Icon(Icons.search_rounded, size: 22),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      controller.clear();
                      onChanged?.call('');
                      onSearch('');
                    },
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
          ),
        );
      },
    );
  }
}

/// Which preset produced a [JadeDateRange]; the bar highlights the match.
enum JadePeriodPreset { all, today, last7, last30, thisMonth, custom }

/// A closed date window translated once into the `from`/`to` query the API
/// already understands. Days are local: "today" ends at 23:59:59.999 local, so
/// a sale rung up at 22:10 is still in the report.
class JadeDateRange {
  const JadeDateRange._(this.preset, this.from, this.to);

  static const all = JadeDateRange._(JadePeriodPreset.all, null, null);

  static JadeDateRange forPreset(JadePeriodPreset preset, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final startOfToday = DateTime(today.year, today.month, today.day);
    final endOfToday = DateTime(
      today.year,
      today.month,
      today.day,
      23,
      59,
      59,
      999,
    );
    return switch (preset) {
      JadePeriodPreset.all => all,
      JadePeriodPreset.today => JadeDateRange._(
        JadePeriodPreset.today,
        startOfToday,
        endOfToday,
      ),
      JadePeriodPreset.last7 => JadeDateRange._(
        JadePeriodPreset.last7,
        startOfToday.subtract(const Duration(days: 6)),
        endOfToday,
      ),
      JadePeriodPreset.last30 => JadeDateRange._(
        JadePeriodPreset.last30,
        startOfToday.subtract(const Duration(days: 29)),
        endOfToday,
      ),
      JadePeriodPreset.thisMonth => JadeDateRange._(
        JadePeriodPreset.thisMonth,
        DateTime(today.year, today.month),
        endOfToday,
      ),
      JadePeriodPreset.custom => all,
    };
  }

  /// A window straight from the range picker. The end is pushed to the last
  /// millisecond of the chosen day so that day is included whole.
  factory JadeDateRange.custom(DateTime from, DateTime to) => JadeDateRange._(
    JadePeriodPreset.custom,
    DateTime(from.year, from.month, from.day),
    DateTime(to.year, to.month, to.day, 23, 59, 59, 999),
  );

  final JadePeriodPreset preset;
  final DateTime? from;
  final DateTime? to;

  bool get isEmpty => from == null;

  /// Only the bounds that exist, so "all time" sends no date filter at all.
  Map<String, String> get query => {
    if (from != null) 'from': from!.toUtc().toIso8601String(),
    if (to != null) 'to': to!.toUtc().toIso8601String(),
  };

  String get label => switch (preset) {
    JadePeriodPreset.all => 'All time',
    JadePeriodPreset.today => 'Today',
    JadePeriodPreset.last7 => 'Last 7 days',
    JadePeriodPreset.last30 => 'Last 30 days',
    JadePeriodPreset.thisMonth => 'This month',
    JadePeriodPreset.custom => '${_shortDay(from!)} – ${_shortDay(to!)}',
  };

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String _shortDay(DateTime day) =>
      '${day.day} ${_months[day.month - 1]}';
}

/// A native-feeling period selector: one horizontal row of chips plus the
/// platform range picker for anything custom. Chips instead of a dropdown so
/// the window currently being viewed is always visible.
class JadePeriodBar extends StatelessWidget {
  const JadePeriodBar({
    super.key,
    required this.value,
    required this.onChanged,
    this.padding = EdgeInsets.zero,
    this.presets = _presets,
  });

  final JadeDateRange value;
  final ValueChanged<JadeDateRange> onChanged;

  /// Screens whose API always needs a bounded window (reporting) leave out
  /// [JadePeriodPreset.all] so the chips can never produce an open range.
  final List<JadePeriodPreset> presets;

  /// Scroll padding only; callers that already inset the page leave this at
  /// zero so the first chip lines up with the content above it.
  final EdgeInsets padding;

  static const _presets = [
    JadePeriodPreset.all,
    JadePeriodPreset.today,
    JadePeriodPreset.last7,
    JadePeriodPreset.last30,
    JadePeriodPreset.thisMonth,
  ];

  /// A selection tick on the Taptic Engine (iOS) / light haptic (Android) —
  /// the same feedback the login keypad already gives, so picking a period
  /// feels like the rest of the app rather than a silent tap.
  void _select(JadeDateRange range) {
    HapticFeedback.selectionClick();
    onChanged(range);
  }

  Future<void> _pickCustom(BuildContext context) async {
    final now = DateTime.now();
    // Day-only values: a stored range ends at 23:59:59.999, and the picker
    // asserts its initial end is not after `lastDate` (today, mid-morning).
    DateTime dayOf(DateTime value) =>
        DateTime(value.year, value.month, value.day);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: dayOf(now),
      initialDateRange: value.preset == JadePeriodPreset.custom
          ? DateTimeRange(start: dayOf(value.from!), end: dayOf(value.to!))
          : null,
      helpText: 'Choose a period',
      saveText: 'Apply',
    );
    if (picked == null) return;
    _select(JadeDateRange.custom(picked.start, picked.end));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final isCustom = value.preset == JadePeriodPreset.custom;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        children: [
          for (final preset in presets) ...[
            ChoiceChip(
              label: Text(JadeDateRange.forPreset(preset).label),
              selected: value.preset == preset,
              onSelected: (_) => _select(JadeDateRange.forPreset(preset)),
            ),
            const SizedBox(width: 8),
          ],
          ChoiceChip(
            avatar: isCustom
                ? null
                : Icon(Icons.date_range_rounded, size: 18, color: colors.muted),
            label: Text(isCustom ? value.label : 'Custom'),
            selected: isCustom,
            onSelected: (_) => _pickCustom(context),
          ),
        ],
      ),
    );
  }
}
