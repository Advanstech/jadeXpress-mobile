import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

/// The onboarding first impression: real-looking product photography and the
/// actual operations cards (till totals, receipt, stock, approvals) floating in
/// perspective on the brand gradient.
///
/// Everything is drawn by Flutter — no rendered mockup images — so the type is
/// crisp at every density, the copy is translatable, and the cards stay in the
/// same visual language as the app the customer is about to open.
///
/// The tilt uses a real perspective matrix (`setEntry(3, 2, …)`) rather than a
/// flat skew, which is what makes the stack read as depth instead of decoration.
/// The entrance is a single one-shot tween: no repeating animation, so the page
/// stays cheap on a low-end Android and `pumpAndSettle` never hangs.
class HeroStage extends StatelessWidget {
  const HeroStage({super.key, required this.index, this.compact = false});

  final int index;
  final bool compact;

  static const _descriptions = [
    'A live sales dashboard for the Dzorwulu branch: today’s revenue, basket '
        'size and stock warnings, taken from the same ledger the till writes.',
    'A product card for Vitamin C serum with its pack shot, price and '
        'stock count, next to a supplier restock request.',
    'The approval queue on a phone: a refund to review, a purchase order to '
        'clear and an end-of-day report that balanced at zero variance.',
  ];

  /// Compose at a 390dp design width, then let the stack breathe with the
  /// phone: 320dp boards (older Sony/Motorola) shrink to 0.84, 430–470dp
  /// Samsung/Pixel boards grow to 1.16, and anything wider stops at the
  /// phone-sized 460dp so the cards never drift apart on a tablet.
  static const _designWidth = 390.0;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: _descriptions[index % _descriptions.length],
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stageWidth = constraints.maxWidth.clamp(280.0, 460.0);
            final widthScale = (stageWidth / _designWidth).clamp(0.84, 1.16);
            final scale = (compact ? 0.84 : 1.0) * widthScale;
            return SizedBox(
              height: 258 * scale,
              width: double.infinity,
              child: Center(
                child: SizedBox(
                  width: stageWidth,
                  height: 258 * scale,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('hero-$index'),
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 860),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, _) => Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        _Halo(scale: scale, tilt: t),
                        ...switch (index % 3) {
                          0 => _dashboard(t, scale),
                          1 => _catalogue(t, scale),
                          _ => _triage(t, scale),
                        },
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // ── Page 1 · live branch intelligence ─────────────────────────────────────

  List<Widget> _dashboard(double t, double scale) => [
    _layer(
      t: t,
      delay: 0.24,
      scale: scale,
      alignment: const Alignment(0.74, -0.52),
      rotY: -0.30,
      rotX: 0.06,
      rotZ: 0.05,
      child: const _ReceiptCard(width: 158),
    ),
    _layer(
      t: t,
      delay: 0.10,
      scale: scale,
      alignment: const Alignment(-0.16, 0.10),
      rotY: 0.20,
      rotX: -0.05,
      rotZ: -0.015,
      child: const _DashboardCard(width: 246),
    ),
    _layer(
      t: t,
      delay: 0.42,
      scale: scale,
      alignment: const Alignment(-1.0, 0.86),
      rotY: 0.16,
      child: const _StageChip(
        icon: Icons.bolt_rounded,
        label: 'Live · same ledger as the till',
      ),
    ),
  ];

  // ── Page 2 · the product and its supply ───────────────────────────────────

  List<Widget> _catalogue(double t, double scale) => [
    _layer(
      t: t,
      delay: 0.22,
      scale: scale,
      alignment: const Alignment(0.80, -0.42),
      rotY: -0.26,
      rotX: 0.05,
      rotZ: 0.04,
      child: const _RestockCard(width: 158),
    ),
    _layer(
      t: t,
      delay: 0.08,
      scale: scale,
      alignment: const Alignment(-0.34, 0.06),
      rotY: 0.22,
      rotX: -0.04,
      rotZ: -0.02,
      child: const _ProductCard(width: 188),
    ),
    _layer(
      t: t,
      delay: 0.40,
      scale: scale,
      alignment: const Alignment(-1.0, 0.88),
      rotY: 0.16,
      child: const _StageChip(
        icon: Icons.event_busy_outlined,
        label: 'Expiry watch',
      ),
    ),
  ];

  // ── Page 3 · what needs the manager ───────────────────────────────────────

  List<Widget> _triage(double t, double scale) => [
    _layer(
      t: t,
      delay: 0.24,
      scale: scale,
      alignment: const Alignment(0.82, -0.50),
      rotY: -0.28,
      rotX: 0.05,
      rotZ: 0.05,
      child: const _EodCard(width: 156),
    ),
    _layer(
      t: t,
      delay: 0.08,
      scale: scale,
      alignment: const Alignment(-0.18, 0.08),
      rotY: 0.19,
      rotX: -0.05,
      rotZ: -0.012,
      child: const _ApprovalsCard(width: 236),
    ),
    _layer(
      t: t,
      delay: 0.40,
      scale: scale,
      alignment: const Alignment(-1.0, 0.88),
      rotY: 0.16,
      child: const _StageChip(
        icon: Icons.verified_rounded,
        label: 'Zero variance',
      ),
    ),
  ];

  /// One perspective layer of the stack. `delay` staggers it behind the front
  /// card so the eye lands on the important thing first.
  Widget _layer({
    required double t,
    required double delay,
    required double scale,
    required Alignment alignment,
    required Widget child,
    double rotY = 0,
    double rotX = 0,
    double rotZ = 0,
  }) {
    final p = Curves.easeOutCubic.transform(
      ((t - delay) / (1 - delay)).clamp(0.0, 1.0),
    );
    // The card starts further turned away and flattens as it arrives.
    final settle = 1.35 - (0.35 * p);
    return Align(
      alignment: alignment,
      child: Transform.translate(
        offset: Offset(0, (1 - p) * 26 * scale),
        child: Transform.scale(
          scale: (0.92 + 0.08 * p) * scale,
          child: Opacity(
            opacity: p,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0016)
                ..rotateX(rotX * settle)
                ..rotateY(rotY * settle)
                ..rotateZ(rotZ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Stage furniture ─────────────────────────────────────────────────────────

class _Halo extends StatelessWidget {
  const _Halo({required this.scale, required this.tilt});

  final double scale;
  final double tilt;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Transform.scale(
        scale: (0.86 + 0.14 * tilt) * scale,
        child: Container(
          width: 232,
          height: 232,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                JadeTheme.gold.withValues(alpha: 0.20 * tilt),
                JadeTheme.gold.withValues(alpha: 0.02 * tilt),
              ],
            ),
          ),
          child: Center(
            child: Container(
              width: 200,
              height: 200,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: JadeTheme.goldSoft.withValues(alpha: 0.26 * tilt),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The shared card shell: white surface, hairline edge, and two shadows — a
/// tight contact shadow plus a soft ambient one. That pairing is what stops a
/// floating card from looking like a sticker.
class _StageCard extends StatelessWidget {
  const _StageCard({
    required this.child,
    required this.width,
    this.padding = const EdgeInsets.all(13),
  });

  final Widget child;
  final double width;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.75)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF04241A).withValues(alpha: 0.30),
            blurRadius: 26,
            offset: const Offset(0, 16),
          ),
          BoxShadow(
            color: const Color(0xFF04241A).withValues(alpha: 0.16),
            blurRadius: 5,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }
}

const _ink = JadeTheme.jadeDeep;
const _mutedInk = Color(0xFF6F8079);
const _hairline = Color(0xFFE7EDE9);

class _Kicker extends StatelessWidget {
  const _Kicker(this.text, {this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            text.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.1,
              color: _mutedInk,
            ),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

/// Fixed-width mock cards must survive any font metrics (the test font is far
/// wider than the real one, and a customer can raise the system text size).
/// Shrinking to fit keeps the mock readable instead of throwing an overflow.
class _Fit extends StatelessWidget {
  const _Fit({required this.child, this.alignment = Alignment.centerLeft});

  final Widget child;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: child);
  }
}

class _DashboardCard extends StatelessWidget {
  const _DashboardCard({required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    return _StageCard(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Kicker(
            'Today · DZW',
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFE4F2E8),
                borderRadius: BorderRadius.circular(7),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.trending_up_rounded, size: 9, color: _ink),
                  SizedBox(width: 2),
                  Text(
                    '12.4%',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          const _Fit(
            child: Text(
              'GH₵ 4,820.50',
              softWrap: false,
              style: TextStyle(
                fontSize: 22.5,
                height: 1.05,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
                color: _ink,
                fontFeatures: JadeTheme.tabularFigures,
              ),
            ),
          ),
          const SizedBox(height: 9),
          SizedBox(
            height: 42,
            child: CustomPaint(
              painter: _SparklinePainter(
                values: [
                  0.22,
                  0.34,
                  0.28,
                  0.52,
                  0.46,
                  0.64,
                  0.58,
                  0.82,
                  0.74,
                  0.95,
                ],
              ),
              child: SizedBox.expand(),
            ),
          ),
          const SizedBox(height: 9),
          const _Fit(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MiniStat(value: '48', label: 'baskets'),
                SizedBox(width: 12),
                _MiniStat(value: 'GH₵ 100', label: 'per basket'),
                SizedBox(width: 12),
                _MiniStat(value: '3', label: 'low stock', alert: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.value,
    required this.label,
    this.alert = false,
  });

  final String value;
  final String label;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: alert ? const Color(0xFFB4541F) : _ink,
            fontFeatures: JadeTheme.tabularFigures,
          ),
        ),
        Text(label, style: const TextStyle(fontSize: 8.5, color: _mutedInk)),
      ],
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({required this.values});

  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = JadeTheme.jade
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    final stepX = size.width / (values.length - 1);
    Offset point(int i) =>
        Offset(stepX * i, size.height - (values[i] * (size.height - 6)) - 3);

    path.moveTo(point(0).dx, point(0).dy);
    for (var i = 1; i < values.length; i++) {
      final prev = point(i - 1);
      final curr = point(i);
      final midX = (prev.dx + curr.dx) / 2;
      path.cubicTo(midX, prev.dy, midX, curr.dy, curr.dx, curr.dy);
    }

    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            JadeTheme.jade.withValues(alpha: 0.26),
            JadeTheme.jade.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(path, stroke);

    final last = point(values.length - 1);
    canvas.drawCircle(last, 3.4, Paint()..color = Colors.white);
    canvas.drawCircle(last, 2.2, Paint()..color = JadeTheme.jade);
  }

  @override
  bool shouldRepaint(_SparklinePainter oldDelegate) =>
      oldDelegate.values != values;
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    return _StageCard(
      width: width,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Kicker('Receipt · 1042'),
          const SizedBox(height: 7),
          const _ReceiptLine(label: 'Vitamin C serum', value: '220.00'),
          const SizedBox(height: 4),
          const _ReceiptLine(label: 'Cicaplast B5+', value: '250.00'),
          const SizedBox(height: 7),
          Container(height: 1, color: _hairline),
          const SizedBox(height: 7),
          const Row(
            children: [
              Text(
                'TOTAL',
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1,
                  color: _mutedInk,
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _Fit(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'GH₵ 470.00',
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                        fontFeatures: JadeTheme.tabularFigures,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReceiptLine extends StatelessWidget {
  const _ReceiptLine({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 9.5, color: _mutedInk),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          value,
          style: const TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: _ink,
            fontFeatures: JadeTheme.tabularFigures,
          ),
        ),
      ],
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    return _StageCard(
      width: width,
      padding: const EdgeInsets.all(11),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 108,
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF3F7F1), Color(0xFFE7EFE6)],
              ),
            ),
            padding: const EdgeInsets.all(6),
            child: Image.asset(
              'assets/products/vitamin-c-serum.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
            ),
          ),
          const SizedBox(height: 9),
          const Text(
            'Vitamin C Serum',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.25,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
              color: _ink,
            ),
          ),
          const SizedBox(height: 5),
          const Row(
            children: [
              Expanded(
                child: _Fit(
                  child: Text(
                    'GH₵ 220.00',
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                      fontFeatures: JadeTheme.tabularFigures,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 6),
              _Pill(text: '12 left'),
            ],
          ),
        ],
      ),
    );
  }
}

class _RestockCard extends StatelessWidget {
  const _RestockCard({required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    return _StageCard(
      width: width,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Kicker('Restock · PO 318'),
          const SizedBox(height: 6),
          const Text(
            'Biotin 10,000 mcg',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: _ink,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            '24 units · supplier confirmed',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 9, color: _mutedInk),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _ink,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              'Receive',
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ApprovalsCard extends StatelessWidget {
  const _ApprovalsCard({required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    return _StageCard(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Kicker('Needs you', trailing: const _Pill(text: '3', gold: true)),
          const SizedBox(height: 8),
          const _ApprovalRow(
            icon: Icons.undo_rounded,
            title: 'Refund · GH₵ 120',
            meta: 'Munzurat · 6 min ago',
            action: 'Review',
          ),
          const SizedBox(height: 7),
          Container(height: 1, color: _hairline),
          const SizedBox(height: 7),
          const _ApprovalRow(
            icon: Icons.inventory_2_outlined,
            title: 'Stock transfer · DZW',
            meta: 'Suweiba · 14 min ago',
            action: 'Clear',
          ),
        ],
      ),
    );
  }
}

class _ApprovalRow extends StatelessWidget {
  const _ApprovalRow({
    required this.icon,
    required this.title,
    required this.meta,
    required this.action,
  });

  final IconData icon;
  final String title;
  final String meta;
  final String action;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: const Color(0xFFEAF3EC),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 13, color: JadeTheme.jade),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: _ink,
                ),
              ),
              Text(
                meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 8.5, color: _mutedInk),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFE4F2E8),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            action,
            style: const TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w800,
              color: _ink,
            ),
          ),
        ),
      ],
    );
  }
}

class _EodCard extends StatelessWidget {
  const _EodCard({required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    return _StageCard(
      width: width,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Kicker('Day closed'),
          const SizedBox(height: 6),
          const _Fit(
            child: Text(
              'GH₵ 3,912.00',
              softWrap: false,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: _ink,
                fontFeatures: JadeTheme.tabularFigures,
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Row(
            children: [
              Icon(Icons.check_circle_rounded, size: 12, color: _ink),
              SizedBox(width: 4),
              Flexible(
                child: Text(
                  'Balanced · 0 variance',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, this.gold = false});
  final String text;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: gold ? JadeTheme.goldSoft : const Color(0xFFE9F1EA),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          color: gold ? JadeTheme.jadeDeep : _ink,
        ),
      ),
    );
  }
}

/// The one gold element per page, so the eye always has an anchor.
class _StageChip extends StatelessWidget {
  const _StageChip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: JadeTheme.goldSoft,
        borderRadius: BorderRadius.circular(13),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF04241A).withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: JadeTheme.jadeDeep),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: JadeTheme.jadeDeep,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
