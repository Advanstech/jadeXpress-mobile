import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'format.dart';

/// A cedi figure that always fits the width it is given.
///
/// A wide amount compacts to `GH₵854.2K` / `GH₵1.2M` instead of shrinking into
/// unreadable type, and tapping swaps between the compact and the exact figure
/// (`GH₵854,172.19`). The exact figure is scaled down, never allowed to
/// overflow, so the same widget is safe at 320 dp and on a tablet.
///
/// Use it for headline figures — KPI tiles, hero cards, branch summaries. Flat
/// lists, receipts and ledger rows should keep plain `money()` text: there the
/// exact figure is the point.
///
/// ```dart
/// MoneyText(row['accountsPayablePesewas'], style: const TextStyle(fontSize: 24))
/// ```
class MoneyText extends StatefulWidget {
  const MoneyText(
    this.pesewas, {
    super.key,
    this.style,
    this.expandable = true,
    this.emptyLabel = '—',
  });

  /// Amount in pesewas, exactly as the API returns it.
  final num? pesewas;

  /// Merged over the ambient text style.
  final TextStyle? style;

  /// Whether a compacted figure can be tapped to reveal the exact amount.
  final bool expandable;

  /// Shown when [pesewas] is null.
  final String emptyLabel;

  @override
  State<MoneyText> createState() => _MoneyTextState();
}

class _MoneyTextState extends State<MoneyText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final exact = widget.pesewas == null
        ? widget.emptyLabel
        : money(widget.pesewas);
    final compact = widget.pesewas == null
        ? widget.emptyLabel
        : compactMoney(widget.pesewas);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final exactFits = _fits(context, exact, style, width);

        // Nothing to shorten, or the exact figure already fits.
        if (compact == exact || exactFits) {
          return _fitted(exact, style, fits: exactFits);
        }

        // Not interactive: keep the readable compact figure instead of
        // shrinking the exact one into unreadable type.
        if (!widget.expandable) {
          return _fitted(
            compact,
            style,
            fits: _fits(context, compact, style, width),
          );
        }

        final showExact = _expanded;
        final iconSize = math.max(
          11.0,
          math.min(18.0, (style.fontSize ?? 14) * 0.6),
        );
        final figure = _fitted(
          showExact ? exact : compact,
          style,
          fits: showExact ? exactFits : true,
        );

        return Semantics(
          button: true,
          label: showExact
              ? '$exact. Tap for the compact figure'
              : '$compact. Tap for the exact amount',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Only wrap in Flexible when the width is bounded, so the
                // widget stays safe inside horizontally scrolling parents.
                if (width.isFinite) Flexible(child: figure) else figure,
                SizedBox(width: iconSize * 0.28),
                Icon(
                  showExact
                      ? Icons.unfold_less_rounded
                      : Icons.unfold_more_rounded,
                  size: iconSize,
                  color:
                      (style.color ?? Theme.of(context).colorScheme.onSurface)
                          .withValues(alpha: 0.55),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _fitted(String text, TextStyle style, {required bool fits}) {
    final label = Text(text, maxLines: 1, softWrap: false, style: style);
    if (fits) return label;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: label,
    );
  }

  static bool _fits(
    BuildContext context,
    String text,
    TextStyle style,
    double maxWidth,
  ) {
    if (!maxWidth.isFinite) return true;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final fits = painter.width <= maxWidth + 0.5;
    painter.dispose();
    return fits;
  }
}
