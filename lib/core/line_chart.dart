import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'theme.dart';

/// One line on a [JadeLineChart]. Values are in the series' own unit
/// (pesewas for money); [format] turns one into the readout text.
class ChartSeries {
  const ChartSeries({
    required this.label,
    required this.color,
    required this.values,
    this.fill = false,
    this.format = money,
  });

  final String label;
  final Color color;
  final List<num> values;
  final bool fill;
  final String Function(num) format;
}

/// Dependency-free line/area chart for time series.
///
/// * draws itself in from left to right (skipped under reduced motion);
/// * every point is reachable — no "last 14 days" cap like the bar chart;
/// * drag or tap anywhere to scrub; the readout above names the day and every
///   series' value, so colour is never the only cue;
/// * handles negative values (net cash flow) with a zero baseline.
class JadeLineChart extends StatefulWidget {
  const JadeLineChart({
    super.key,
    required this.dates,
    required this.series,
    this.height = 220,
    this.emptyMessage = 'Nothing recorded in this period yet.',
  });

  /// One ISO date (or label) per point, shared by every series.
  final List<String> dates;
  final List<ChartSeries> series;
  final double height;
  final String emptyMessage;

  @override
  State<JadeLineChart> createState() => _JadeLineChartState();
}

class _JadeLineChartState extends State<JadeLineChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );
  int? _selected;

  int get _length => widget.dates.length;

  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _reveal.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.of(context).disableAnimations;
    if (_reduceMotion) _reveal.value = 1;
  }

  @override
  void didUpdateWidget(JadeLineChart old) {
    super.didUpdateWidget(old);
    if (old.dates.length != widget.dates.length ||
        old.dates.firstOrNull != widget.dates.firstOrNull) {
      _selected = null;
      if (!_reduceMotion) _reveal.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  void _scrub(Offset local, double width) {
    if (_length == 0) return;
    final plotWidth = width - _ChartPainter.leftGutter;
    final dx = (local.dx - _ChartPainter.leftGutter).clamp(0.0, plotWidth);
    final index = _length == 1
        ? 0
        : (dx / plotWidth * (_length - 1)).round().clamp(0, _length - 1);
    if (index != _selected) {
      HapticFeedback.selectionClick();
      setState(() => _selected = index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    if (_length == 0 || widget.series.every((s) => s.values.isEmpty)) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text(
            widget.emptyMessage,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.muted),
          ),
        ),
      );
    }
    final active = (_selected ?? _length - 1).clamp(0, _length - 1);
    final isLatest = active == _length - 1;

    return Semantics(
      label:
          'Chart of ${widget.series.map((s) => s.label).join(' and ')} '
          'over $_length days',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Readout(
            date: widget.dates[active],
            isLatest: isLatest,
            entries: [
              for (final s in widget.series)
                if (active < s.values.length)
                  (s.label, s.color, s.format(s.values[active])),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: math.max(130, widget.height - 64),
            child: LayoutBuilder(
              builder: (context, box) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _scrub(d.localPosition, box.maxWidth),
                onHorizontalDragStart: (d) =>
                    _scrub(d.localPosition, box.maxWidth),
                onHorizontalDragUpdate: (d) =>
                    _scrub(d.localPosition, box.maxWidth),
                child: AnimatedBuilder(
                  animation: _reveal,
                  builder: (context, _) => CustomPaint(
                    size: Size(box.maxWidth, box.maxHeight),
                    painter: _ChartPainter(
                      series: widget.series,
                      dates: widget.dates,
                      progress: Curves.easeOutCubic.transform(_reveal.value),
                      selected: _selected == null ? null : active,
                      grid: colors.line,
                      muted: colors.muted,
                      surface: Theme.of(context).colorScheme.surface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Readout extends StatelessWidget {
  const _Readout({
    required this.date,
    required this.isLatest,
    required this.entries,
  });

  final String date;
  final bool isLatest;
  final List<(String, Color, String)> entries;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isLatest ? 'Latest · ${shortDayLabel(date)}' : shortDayLabel(date),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: colors.muted,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              for (final (label, color, value) in entries)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '$label ',
                      style: TextStyle(fontSize: 12.5, color: colors.muted),
                    ),
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: colors.primaryStrong,
                        fontFeatures: JadeTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.series,
    required this.dates,
    required this.progress,
    required this.selected,
    required this.grid,
    required this.muted,
    required this.surface,
  });

  static const leftGutter = 46.0;
  static const bottomGutter = 22.0;

  final List<ChartSeries> series;
  final List<String> dates;
  final double progress;
  final int? selected;
  final Color grid;
  final Color muted;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTWH(
      leftGutter,
      6,
      size.width - leftGutter,
      size.height - bottomGutter - 6,
    );
    final all = [for (final s in series) ...s.values];
    if (all.isEmpty) return;
    var lo = math.min(0, all.reduce(math.min)).toDouble();
    var hi = all.reduce(math.max).toDouble();
    if (hi == lo) hi = lo + 1;
    final pad = (hi - lo) * 0.08;
    hi += pad;
    if (lo < 0) lo -= pad;

    double y(num v) => plot.bottom - (v - lo) / (hi - lo) * plot.height;
    double x(int i) => dates.length == 1
        ? plot.center.dx
        : plot.left + i / (dates.length - 1) * plot.width;

    // Gridlines with compact labels: three steps plus the zero line.
    final gridPaint = Paint()
      ..color = grid.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    final labelStyle = TextStyle(
      color: muted,
      fontSize: 10.5,
      fontFeatures: JadeTheme.tabularFigures,
    );
    final format = series.first.format == money
        ? compactMoney
        : series.first.format;
    for (var step = 0; step <= 3; step++) {
      final value = lo + (hi - lo) * step / 3;
      final gy = y(value);
      canvas.drawLine(Offset(plot.left, gy), Offset(plot.right, gy), gridPaint);
      _text(
        canvas,
        format(value),
        Offset(0, gy - 7),
        labelStyle,
        leftGutter - 6,
      );
    }
    if (lo < 0) {
      canvas.drawLine(
        Offset(plot.left, y(0)),
        Offset(plot.right, y(0)),
        Paint()
          ..color = muted.withValues(alpha: 0.7)
          ..strokeWidth = 1.2,
      );
    }

    // X labels: first, middle, last — enough to orient without crowding.
    final ticks = <int>{0, (dates.length - 1) ~/ 2, dates.length - 1};
    for (final i in ticks) {
      final label = _dayTick(dates[i]);
      final tp = TextPainter(
        text: TextSpan(text: label, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = (x(i) - tp.width / 2).clamp(plot.left, plot.right - tp.width);
      tp.paint(canvas, Offset(dx, plot.bottom + 6));
    }

    // Reveal: clip everything plotted to the animated fraction of the width.
    canvas.save();
    canvas.clipRect(
      Rect.fromLTRB(0, 0, plot.left + plot.width * progress + 2, size.height),
    );
    for (final s in series) {
      if (s.values.isEmpty) continue;
      final points = [
        for (var i = 0; i < s.values.length && i < dates.length; i++)
          Offset(x(i), y(s.values[i])),
      ];
      final path = _smooth(points);
      if (s.fill && points.length > 1) {
        final area = Path.from(path)
          ..lineTo(points.last.dx, y(math.max(lo, 0)))
          ..lineTo(points.first.dx, y(math.max(lo, 0)))
          ..close();
        canvas.drawPath(
          area,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                s.color.withValues(alpha: 0.28),
                s.color.withValues(alpha: 0.02),
              ],
            ).createShader(plot),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      if (points.length == 1) {
        canvas.drawCircle(points.first, 4, Paint()..color = s.color);
      }
    }
    canvas.restore();

    // Crosshair + markers for the scrubbed day.
    final i = selected;
    if (i != null && progress >= 0.999) {
      canvas.drawLine(
        Offset(x(i), plot.top),
        Offset(x(i), plot.bottom),
        Paint()
          ..color = muted.withValues(alpha: 0.55)
          ..strokeWidth = 1.2,
      );
      for (final s in series) {
        if (i >= s.values.length) continue;
        final c = Offset(x(i), y(s.values[i]));
        canvas.drawCircle(c, 6.5, Paint()..color = surface);
        canvas.drawCircle(c, 4.5, Paint()..color = s.color);
      }
    }
  }

  /// Monotone-ish cubic through the points: control handles are a third of
  /// the way to the neighbours horizontally, so the curve never overshoots
  /// into a value the shop did not actually record.
  Path _smooth(List<Offset> p) {
    final path = Path();
    if (p.isEmpty) return path;
    path.moveTo(p.first.dx, p.first.dy);
    for (var i = 0; i < p.length - 1; i++) {
      final a = p[i];
      final b = p[i + 1];
      final dx = (b.dx - a.dx) / 3;
      path.cubicTo(a.dx + dx, a.dy, b.dx - dx, b.dy, b.dx, b.dy);
    }
    return path;
  }

  String _dayTick(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const m = [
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
    return '${d.day} ${m[d.month - 1]}';
  }

  void _text(Canvas c, String s, Offset at, TextStyle style, double width) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.right,
      maxLines: 1,
      ellipsis: '…',
    )..layout(minWidth: width, maxWidth: width);
    tp.paint(c, at);
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.progress != progress ||
      old.selected != selected ||
      old.series != series ||
      old.dates != dates ||
      old.grid != grid;
}

/// Turns sparse API day rows into a dense, gap-free series: days with no
/// sales are real zeros on a line chart, not missing points.
({List<String> dates, Map<String, List<num>> values}) denseDaily(
  List<Map<String, dynamic>> rows, {
  required List<String> keys,
  DateTime? from,
  DateTime? to,
}) {
  DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  final byDay = <DateTime, Map<String, dynamic>>{};
  for (final r in rows) {
    final d = DateTime.tryParse('${r['date'] ?? ''}');
    if (d != null) byDay[day(d)] = r;
  }
  if (byDay.isEmpty && (from == null || to == null)) {
    return (dates: const [], values: {for (final k in keys) k: const []});
  }
  final sorted = byDay.keys.toList()..sort();
  var start = day(from ?? sorted.first);
  var end = day(to ?? sorted.last);
  // A fixed window can start before the first sale; clamp absurd spans.
  if (end.difference(start).inDays > 400) {
    start = end.subtract(const Duration(days: 400));
  }
  if (end.isBefore(start)) end = start;
  final dates = <String>[];
  final values = {for (final k in keys) k: <num>[]};
  for (
    var d = start;
    !d.isAfter(end);
    d = DateTime(d.year, d.month, d.day + 1)
  ) {
    dates.add(
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}',
    );
    final r = byDay[d];
    for (final k in keys) {
      values[k]!.add(r == null ? 0 : (pickAmount(r, [k]) ?? 0));
    }
  }
  return (dates: dates, values: values);
}
