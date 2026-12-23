import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'theme.dart';

// ─── DonutChart ──────────────────────────────────────────────────────────────

/// Segment descriptor for [DonutChart].
class DonutSlice {
  const DonutSlice({
    required this.label,
    required this.value,
    required this.color,
    this.valueLabel,
    this.detail,
  });
  final String label;
  final num value;
  final Color color;

  /// Short text shown in the centre while this slice is selected
  /// (e.g. `GH₵215`). Falls back to the slice's share percentage.
  final String? valueLabel;

  /// One-line readout shown beneath the legend while selected
  /// (e.g. `GH₵215.00 · 1 payment · 6%`).
  final String? detail;
}

/// Dependency-free animated donut chart. Renders a ring with a centred
/// figure and label, then a tappable legend row below. Tapping an arc or a
/// legend item selects that slice — the centre swaps to its figure, the ring
/// dims the rest, and a readout line names the amount and share. Tapping the
/// selected slice again returns the centre to the overall total.
///
/// Usage: tender mix on Reports, stock health on Alerts/Overview.
class DonutChart extends StatefulWidget {
  const DonutChart({
    super.key,
    required this.slices,
    this.centreLabel,
    this.centreValue,
    this.size = 148,
    this.strokeWidth = 20,
  });

  final List<DonutSlice> slices;
  final String? centreLabel;
  final String? centreValue;
  final double size;
  final double strokeWidth;

  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 820),
  );

  int _selectedIndex = -1;

  @override
  void initState() {
    super.initState();
    _ctrl.forward();
  }

  @override
  void didUpdateWidget(DonutChart old) {
    super.didUpdateWidget(old);
    if (old.slices.length != widget.slices.length ||
        !_sameSlices(old.slices, widget.slices)) {
      _selectedIndex = -1;
    }
    if (old.slices.length != widget.slices.length) {
      _ctrl.forward(from: 0);
    }
  }

  static bool _sameSlices(List<DonutSlice> a, List<DonutSlice> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].label != b[i].label || a[i].value != b[i].value) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _toggleSlice(int index) {
    if (index < 0 || index >= widget.slices.length) return;
    HapticFeedback.selectionClick();
    setState(() => _selectedIndex = _selectedIndex == index ? -1 : index);
  }

  /// Which slice (if any) sits under [position] on the ring. The hit band is
  /// padded beyond the painted stroke so an arc is easy to hit with a thumb.
  int? _sliceIndexAt(Offset position, double total) {
    if (total <= 0) return null;
    final s = widget.size;
    final center = Offset(s / 2, s / 2);
    final radius = s / 2 - widget.strokeWidth / 2;
    final dist = (position - center).distance;
    if ((dist - radius).abs() > widget.strokeWidth / 2 + 12) return null;

    // Angle measured clockwise from the top of the ring (where arcs start).
    var angle =
        math.atan2(position.dy - center.dy, position.dx - center.dx) +
        math.pi / 2;
    angle = (angle + math.pi * 2) % (math.pi * 2);
    final fraction = angle / (math.pi * 2);

    var cursor = 0.0;
    for (var i = 0; i < widget.slices.length; i++) {
      final sweep = widget.slices[i].value / total;
      if (sweep <= 0) continue;
      final end = cursor + sweep;
      if (fraction >= cursor && fraction < end) return i;
      cursor = end;
    }
    final last = widget.slices.lastIndexWhere((slice) => slice.value > 0);
    return last >= 0 ? last : null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final total = widget.slices.fold<double>(
      0,
      (s, slice) => s + slice.value.toDouble(),
    );

    if (total == 0) {
      return SizedBox(
        height: widget.size + 44,
        child: Center(
          child: Text(
            'No data yet.',
            style: TextStyle(color: colors.muted, fontSize: 13),
          ),
        ),
      );
    }

    final selectedIndex =
        _selectedIndex >= 0 && _selectedIndex < widget.slices.length
        ? _selectedIndex
        : -1;
    final selectedSlice = selectedIndex >= 0
        ? widget.slices[selectedIndex]
        : null;
    final centreValue = selectedSlice == null
        ? widget.centreValue
        : selectedSlice.valueLabel ??
              '${(selectedSlice.value / total * 100).round()}%';
    final centreLabel = selectedSlice == null
        ? widget.centreLabel
        : selectedSlice.label.toUpperCase();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final progress = Curves.easeOutCubic.transform(_ctrl.value);
            return GestureDetector(
              key: const ValueKey('donut-ring'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                final hit = _sliceIndexAt(details.localPosition, total);
                if (hit != null) _toggleSlice(hit);
              },
              child: CustomPaint(
                size: Size(widget.size, widget.size),
                painter: _DonutPainter(
                  slices: widget.slices,
                  total: total,
                  progress: progress,
                  stroke: widget.strokeWidth,
                  baseColor: colors.line,
                  selectedIndex: selectedIndex,
                ),
                child: SizedBox(
                  width: widget.size,
                  height: widget.size,
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(widget.strokeWidth * 1.6),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (centreValue != null)
                              Text(
                                centreValue,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: JadeTheme.tabularFigures,
                                ),
                              ),
                            if (centreLabel != null)
                              Text(
                                centreLabel,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.4,
                                  color: colors.muted,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 14,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < widget.slices.length; i++)
              _DonutLegendItem(
                slice: widget.slices[i],
                pct: total > 0
                    ? (widget.slices[i].value / total * 100).round()
                    : 0,
                selected: i == selectedIndex,
                onTap: () => _toggleSlice(i),
              ),
          ],
        ),
        if (selectedSlice != null) ...[
          const SizedBox(height: 10),
          Container(
            key: const ValueKey('donut-readout'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: colors.surfaceAlt,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Text(
              selectedSlice.detail ??
                  '${selectedSlice.label} · '
                      '${(selectedSlice.value / total * 100).round()}% of total',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: colors.primaryStrong,
                fontFeatures: JadeTheme.tabularFigures,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DonutLegendItem extends StatelessWidget {
  const _DonutLegendItem({
    required this.slice,
    required this.pct,
    required this.selected,
    required this.onTap,
  });
  final DonutSlice slice;
  final int pct;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Semantics(
      button: true,
      selected: selected,
      label: '${slice.label} $pct percent',
      child: GestureDetector(
        key: ValueKey('donut-legend-${slice.label}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: selected ? colors.surfaceAlt : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: slice.color,
                  borderRadius: BorderRadius.circular(3),
                  border: selected
                      ? Border.all(color: colors.text, width: 1.2)
                      : null,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${slice.label} $pct%',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                  color: selected ? colors.primaryStrong : colors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({
    required this.slices,
    required this.total,
    required this.progress,
    required this.stroke,
    required this.baseColor,
    this.selectedIndex = -1,
  });

  final List<DonutSlice> slices;
  final double total;
  final double progress;
  final double stroke;
  final Color baseColor;
  final int selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - stroke / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Base ring
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = baseColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );

    // Animated arcs
    var startAngle = -math.pi / 2;
    final fullSweep = math.pi * 2 * progress;

    for (var i = 0; i < slices.length; i++) {
      final slice = slices[i];
      final sweep = (slice.value / total) * fullSweep;
      if (sweep <= 0) continue;
      final isSelected = selectedIndex == i;
      final dimmed = selectedIndex >= 0 && !isSelected;
      canvas.drawArc(
        rect,
        startAngle,
        sweep - 0.03,
        false,
        Paint()
          ..color = dimmed ? slice.color.withValues(alpha: 0.25) : slice.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? stroke + 4 : stroke
          ..strokeCap = StrokeCap.round,
      );
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.progress != progress ||
      old.slices != slices ||
      old.selectedIndex != selectedIndex;
}

// ─── MiniSparkline ───────────────────────────────────────────────────────────

/// A tiny inline line chart — no axes, no labels, no interaction.
/// Designed to sit inside a card header or hero tile.
class MiniSparkline extends StatefulWidget {
  const MiniSparkline({
    super.key,
    required this.values,
    this.height = 40,
    this.color,
    this.fill = true,
  });

  final List<num> values;
  final double height;
  final Color? color;
  final bool fill;

  @override
  State<MiniSparkline> createState() => _MiniSparklineState();
}

class _MiniSparklineState extends State<MiniSparkline>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..forward();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final baseColor = widget.color ?? context.jadeColors.primary;
    if (widget.values.length < 2) return SizedBox(height: widget.height);

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (ctx, _) => CustomPaint(
        size: Size(double.infinity, widget.height),
        painter: _SparklinePainter(
          values: widget.values,
          progress: Curves.easeOutCubic.transform(_ctrl.value),
          color: baseColor,
          fill: widget.fill,
        ),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({
    required this.values,
    required this.progress,
    required this.color,
    required this.fill,
  });

  final List<num> values;
  final double progress;
  final Color color;
  final bool fill;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final lo = values.reduce(math.min).toDouble();
    var hi = values.reduce(math.max).toDouble();
    if (hi == lo) hi = lo + 1;
    final pad = (hi - lo) * 0.1;
    final top = lo - pad;
    final bot = hi + pad;

    double y(num v) => size.height - (v - top) / (bot - top) * size.height;
    double x(int i) => i / (values.length - 1) * size.width * progress;

    final points = [
      for (var i = 0; i < values.length; i++) Offset(x(i), y(values[i])),
    ];

    // Clamp visible slice
    final maxX = size.width * progress;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, maxX + 2, size.height));

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final b = points[i + 1];
      final dx = (b.dx - a.dx) / 3;
      path.cubicTo(a.dx + dx, a.dy, b.dx - dx, b.dy, b.dx, b.dy);
    }

    if (fill) {
      final area = Path.from(path)
        ..lineTo(points.last.dx, size.height)
        ..lineTo(points.first.dx, size.height)
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: 0.35),
              color.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
      );
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SparklinePainter old) =>
      old.progress != progress || old.values != values;
}

// ─── JadeHeatmap ─────────────────────────────────────────────────────────────

/// Compact dependency-free trading-hours heatmap.
///
/// Rows are weekdays (Mon–Sun), columns are two-hour buckets across the day
/// (00–02 … 22–24), tinted by receipt intensity. Tapping a cell names the
/// slot, its receipts and revenue in a readout above the grid, so colour is
/// never the only cue.
class JadeHeatmap extends StatefulWidget {
  const JadeHeatmap({super.key, required this.rows});

  /// API rows from `reporting/heatmap`: hour, dayOfWeek, count, revenue.
  final List<Map<String, dynamic>> rows;

  @override
  State<JadeHeatmap> createState() => _JadeHeatmapState();
}

class _JadeHeatmapState extends State<JadeHeatmap> {
  (int, int)? _selected; // (dayIndex 0=Mon, bucketIndex)

  static const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  /// [dayOfWeek] from Postgres: 0 = Sunday … 6 = Saturday.
  static int _pgDayToIndex(int pg) => (pg + 6) % 7;

  /// Coerce a value that may arrive as int, double, or JSON-decoded String.
  static int? _toInt(dynamic v) {
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  Map<int, Map<int, Map<String, num>>> get _cells {
    final cells = <int, Map<int, Map<String, num>>>{};
    for (final row in widget.rows) {
      final pgDay = _toInt(row['dayOfWeek']);
      final hour = _toInt(row['hour']);
      if (pgDay == null || hour == null) continue;
      final day = _pgDayToIndex(pgDay);
      final bucket = (hour ~/ 2).clamp(0, 11);
      final cell = cells
          .putIfAbsent(day, () => <int, Map<String, num>>{})
          .putIfAbsent(bucket, () => {'count': 0, 'revenue': 0});
      cell['count'] = (cell['count'] ?? 0) + ((_toInt(row['count']) ?? 0));
      cell['revenue'] =
          (cell['revenue'] ?? 0) + (pickAmount(row, ['revenue']) ?? 0);
    }
    return cells;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final cells = _cells;
    final maxCount = cells.values.fold<int>(
      0,
      (m, buckets) => buckets.values.fold<int>(
        m,
        (b, c) => math.max(b, (c['count'] ?? 0).toInt()),
      ),
    );

    if (widget.rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Text(
          'No trading hours recorded in this period yet.',
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.muted, fontSize: 13),
        ),
      );
    }

    final selectedCell = _selected == null
        ? null
        : cells[_selected!.$1]?[_selected!.$2];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_selected != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: colors.surfaceAlt,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Text(
                '${_dayNames[_selected!.$1]} '
                '${(_selected!.$2 * 2).toString().padLeft(2, '0')}:00–'
                '${((_selected!.$2 + 1) * 2).toString().padLeft(2, '0')}:00 · '
                '${selectedCell?['count'] ?? 0} receipts · '
                '${money((selectedCell?['revenue'] ?? 0))}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: colors.primaryStrong,
                  fontFeatures: JadeTheme.tabularFigures,
                ),
              ),
            ),
          ),
        Column(
          children: [
            for (var day = 0; day < 7; day++)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 34,
                      child: Text(
                        _dayNames[day],
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: colors.muted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Row(
                        children: [
                          for (var bucket = 0; bucket < 12; bucket++)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 1.5,
                                ),
                                child: _HeatCell(
                                  intensity: maxCount == 0
                                      ? 0
                                      : ((cells[day]?[bucket]?['count'] ?? 0) /
                                            maxCount),
                                  label:
                                      '${_dayNames[day]} ${bucket * 2}:00–${(bucket + 1) * 2}:00',
                                  count: (cells[day]?[bucket]?['count'] ?? 0)
                                      .toInt(),
                                  onTap: () =>
                                      setState(() => _selected = (day, bucket)),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(
              'QUIET',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: colors.muted,
              ),
            ),
            const SizedBox(width: 6),
            for (var step = 1; step <= 5; step++)
              Container(
                width: 18,
                height: 8,
                margin: const EdgeInsets.only(right: 3),
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: step / 5 * 0.9),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            Text(
              'BUSY',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: colors.muted,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _HeatCell extends StatelessWidget {
  const _HeatCell({
    required this.intensity,
    required this.label,
    required this.count,
    required this.onTap,
  });

  final double intensity;
  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Semantics(
      button: true,
      label: '$label · $count receipts',
      child: GestureDetector(
        key: ValueKey('heat-cell-$label'),
        onTap: onTap,
        child: Container(
          height: 16,
          decoration: BoxDecoration(
            color: intensity <= 0
                ? colors.surfaceAlt
                : colors.primary.withValues(alpha: 0.15 + intensity * 0.8),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }
}

// ─── HorizontalBar ───────────────────────────────────────────────────────────

/// Single labelled horizontal progress bar with an animated fill.
/// Used in the PnL bridge (waterfall rows) and category mix.
class HorizontalBar extends StatelessWidget {
  const HorizontalBar({
    super.key,
    required this.fraction,
    required this.color,
    this.height = 7,
    this.radius = 99,
    this.backgroundColor,
  });

  final double fraction;
  final Color color;
  final double height;
  final double radius;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ?? context.jadeColors.line;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: fraction.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            return Stack(
              children: [
                Container(
                  height: height,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(radius),
                  ),
                ),
                Container(
                  height: height,
                  width: constraints.maxWidth * value,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(radius),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Native, dependency-free revenue bars with staggered entrance animation and
/// real tap-to-inspect selection for touch devices.
class RevenueTrendChart extends StatefulWidget {
  const RevenueTrendChart({super.key, required this.rows, this.height = 205});

  final List<Map<String, dynamic>> rows;
  final double height;

  @override
  State<RevenueTrendChart> createState() => _RevenueTrendChartState();
}

class _RevenueTrendChartState extends State<RevenueTrendChart> {
  int? _selectedIndex;

  @override
  void didUpdateWidget(RevenueTrendChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.rows.length != oldWidget.rows.length) {
      _selectedIndex = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final points = widget.rows.length > 14
        ? widget.rows.sublist(widget.rows.length - 14)
        : widget.rows;
    if (points.isEmpty) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text(
            'Revenue appears here after your first sale.',
            style: TextStyle(color: colors.muted),
          ),
        ),
      );
    }
    final maxValue = points.fold<num>(
      1,
      (max, row) => math.max(max, pickAmount(row, ['revenue']) ?? 0),
    );
    final activeIndex = (_selectedIndex ?? (points.length - 1)).clamp(
      0,
      points.length - 1,
    );
    final activeRow = points[activeIndex];
    final activeValue = (pickAmount(activeRow, ['revenue']) ?? 0).round();
    final activeCount = pickAmount(activeRow, ['count'])?.toInt() ?? 0;
    final activeDate = '${activeRow['date'] ?? ''}';
    final isToday = activeIndex == points.length - 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: colors.surfaceAlt,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: isToday ? JadeTheme.gold : colors.primary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isToday
                      ? 'Latest · ${shortDayLabel(activeDate)}'
                      : shortDayLabel(activeDate),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // The figure and the receipt count are one right-aligned block.
              // They shrink instead of pushing the day off the card when the
              // phone runs at 1.3x or the amount reaches seven figures.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        money(activeValue),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.primaryStrong,
                          fontFeatures: JadeTheme.tabularFigures,
                        ),
                      ),
                      if (activeCount > 0) ...[
                        const SizedBox(width: 6),
                        Text(
                          '· $activeCount',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: colors.muted,
                            fontFeatures: JadeTheme.tabularFigures,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: math.max(120, widget.height - 54),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < points.length; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: i == points.length - 1 ? 0 : 5,
                    ),
                    child: _RevenueBar(
                      row: points[i],
                      maxValue: maxValue,
                      index: i,
                      isToday: i == points.length - 1,
                      selected: i == activeIndex,
                      maxBarHeight: math.max(82, widget.height - 96),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _selectedIndex = i);
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RevenueBar extends StatelessWidget {
  const _RevenueBar({
    required this.row,
    required this.maxValue,
    required this.index,
    required this.isToday,
    required this.selected,
    required this.maxBarHeight,
    required this.onTap,
  });

  final Map<String, dynamic> row;
  final num maxValue;
  final int index;
  final bool isToday;
  final bool selected;
  final double maxBarHeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final value = (pickAmount(row, ['revenue']) ?? 0).toDouble();
    final count = pickAmount(row, ['count'])?.toInt() ?? 0;
    final fraction = (value / maxValue).clamp(0.03, 1.0);
    final date = DateTime.tryParse('${row['date'] ?? ''}');
    final colors = context.jadeColors;
    final highlighted = selected || isToday;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Tooltip(
            message:
                '${money(value.round())}\n$count sale${count == 1 ? '' : 's'}',
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: fraction.toDouble()),
              duration: Duration(milliseconds: 420 + (index * 32)),
              curve: Curves.easeOutCubic,
              builder: (context, animated, _) {
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: maxBarHeight * animated,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: selected
                          ? [JadeTheme.gold, JadeTheme.goldSoft]
                          : isToday
                          ? [
                              JadeTheme.gold.withValues(alpha: 0.7),
                              JadeTheme.goldSoft.withValues(alpha: 0.85),
                            ]
                          : [
                              colors.primaryStrong.withValues(alpha: 0.85),
                              colors.primary.withValues(alpha: 0.55),
                            ],
                    ),
                    borderRadius: BorderRadius.circular(7),
                    border: selected
                        ? Border.all(color: JadeTheme.gold, width: 1.5)
                        : null,
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 7),
          Text(
            date == null ? '' : '${date.day}',
            maxLines: 1,
            style: TextStyle(
              fontSize: 11,
              fontWeight: highlighted ? FontWeight.w800 : FontWeight.w600,
              color: selected
                  ? JadeTheme.gold
                  : isToday
                  ? colors.primaryStrong
                  : colors.muted,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

/// A ring pictogram for inventory health. Colour is paired with a percentage.
class StockHealthRing extends StatelessWidget {
  const StockHealthRing({super.key, required this.percent, this.size = 116});

  final int percent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final normalized = percent.clamp(0, 100) / 100;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: normalized.toDouble()),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _RingPainter(
              value,
              baseColor: colors.primaryContainer,
              primaryColor: colors.primary,
              accentColor: colors.warning,
            ),
            child: Center(
              // The ring is a fixed circle, so the figure and the caps label are
              // scaled down rather than wrapped: the OS text setting can push
              // "STOCK HEALTH" past the inner diameter on a narrow board.
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: size * 0.15),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${(value * 100).round()}%',
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          fontFeatures: JadeTheme.tabularFigures,
                        ),
                      ),
                      Text(
                        'STOCK HEALTH',
                        style: TextStyle(
                          color: colors.muted,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(
    this.value, {
    required this.baseColor,
    required this.primaryColor,
    required this.accentColor,
  });
  final double value;
  final Color baseColor;
  final Color primaryColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 7;
    final base = Paint()
      ..color = baseColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round;
    final active = Paint()
      ..shader = SweepGradient(
        colors: [
          primaryColor,
          primaryColor.withValues(alpha: 0.55),
          accentColor,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, base);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * value,
      false,
      active,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.baseColor != baseColor ||
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.accentColor != accentColor;
}
