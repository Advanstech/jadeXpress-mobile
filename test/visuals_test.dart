import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/core/visuals.dart';
import 'package:material_ui/material_ui.dart';

Widget _frame(Widget child) => MaterialApp(
  theme: JadeTheme.light(),
  home: Scaffold(body: child),
);

void main() {
  testWidgets('DonutChart renders slices, centre figure and legend', (
    tester,
  ) async {
    await tester.pumpWidget(
      _frame(
        const DonutChart(
          slices: [
            DonutSlice(label: 'Cash', value: 60000, color: JadeTheme.jade),
            DonutSlice(label: 'MoMo', value: 25000, color: JadeTheme.gold),
            DonutSlice(label: 'Card', value: 15000, color: Color(0xFF7C6AF4)),
          ],
          centreValue: 'GH₵1.0K',
          centreLabel: 'TOTAL',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cash 60%'), findsOneWidget);
    expect(find.text('MoMo 25%'), findsOneWidget);
    expect(find.text('Card 15%'), findsOneWidget);
    expect(find.text('TOTAL'), findsOneWidget);
  });

  testWidgets('DonutChart shows the empty message when total is zero', (
    tester,
  ) async {
    await tester.pumpWidget(
      _frame(
        const DonutChart(
          slices: [DonutSlice(label: 'Cash', value: 0, color: JadeTheme.jade)],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No data yet.'), findsOneWidget);
    expect(find.text('Cash 0%'), findsNothing);
  });

  testWidgets('DonutChart selects a slice from the legend and back', (
    tester,
  ) async {
    await tester.pumpWidget(
      _frame(
        const DonutChart(
          slices: [
            DonutSlice(
              label: 'Cash',
              value: 60000,
              color: JadeTheme.jade,
              valueLabel: 'GH₵600',
              detail: 'GH₵600.00 · 1 payment · 60%',
            ),
            DonutSlice(
              label: 'Visa',
              value: 40000,
              color: Color(0xFF1A56DB),
              valueLabel: 'GH₵400',
              detail: 'GH₵400.00 · 1 payment · 40%',
            ),
          ],
          centreValue: 'GH₵1.0K',
          centreLabel: 'TOTAL',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('GH₵1.0K'), findsOneWidget);
    expect(find.text('TOTAL'), findsOneWidget);
    expect(find.byKey(const ValueKey('donut-readout')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('donut-legend-Visa')));
    await tester.pumpAndSettle();

    expect(find.text('GH₵400'), findsOneWidget);
    expect(find.text('VISA'), findsOneWidget);
    expect(find.textContaining('GH₵400.00 · 1 payment · 40%'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('donut-legend-Visa')));
    await tester.pumpAndSettle();

    expect(find.text('GH₵1.0K'), findsOneWidget);
    expect(find.text('TOTAL'), findsOneWidget);
    expect(find.byKey(const ValueKey('donut-readout')), findsNothing);
  });

  testWidgets('DonutChart selects a slice by tapping the ring arc', (
    tester,
  ) async {
    await tester.pumpWidget(
      _frame(
        const Center(
          child: DonutChart(
            slices: [
              DonutSlice(label: 'Cash', value: 50, color: JadeTheme.jade),
              DonutSlice(label: 'MoMo', value: 50, color: JadeTheme.gold),
            ],
            centreValue: '100',
            centreLabel: 'TOTAL',
            size: 160,
            strokeWidth: 20,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Top of the ring is the start of the first slice (Cash).
    final ring = tester.getRect(find.byKey(const ValueKey('donut-ring')));
    await tester.tapAt(Offset(ring.center.dx, ring.top + 10));
    await tester.pumpAndSettle();

    expect(find.text('50%'), findsOneWidget);
    expect(find.text('CASH'), findsOneWidget);
    expect(find.textContaining('Cash · 50% of total'), findsOneWidget);

    // Tapping the same arc again returns the centre to the total. Re-read the
    // ring rect because the readout below grows the card and re-centres it.
    final shiftedRing = tester.getRect(
      find.byKey(const ValueKey('donut-ring')),
    );
    await tester.tapAt(Offset(shiftedRing.center.dx, shiftedRing.top + 10));
    await tester.pumpAndSettle();

    expect(find.text('100'), findsOneWidget);
    expect(find.text('TOTAL'), findsOneWidget);
  });

  testWidgets('MiniSparkline renders for a multi-point series', (tester) async {
    await tester.pumpWidget(
      _frame(
        const SizedBox(
          width: 240,
          child: MiniSparkline(values: [10, 24, 8, 30, 22, 40]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MiniSparkline), findsOneWidget);
  });

  testWidgets('HorizontalBar animates to the given fraction without overflow', (
    tester,
  ) async {
    await tester.pumpWidget(
      _frame(
        const SizedBox(
          width: 200,
          child: HorizontalBar(fraction: 0.42, color: JadeTheme.jade),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('JadeHeatmap aggregates rows and exposes a tappable cell', (
    tester,
  ) async {
    // Postgres dow: 0=Sunday, 4=Thursday; hour 9 → bucket 4 (08–10).
    final rows = [
      <String, dynamic>{
        'dayOfWeek': 4,
        'hour': 9,
        'count': 3,
        'revenue': 120000,
      },
      <String, dynamic>{
        'dayOfWeek': 4,
        'hour': 8,
        'count': 2,
        'revenue': 80000,
      },
      <String, dynamic>{
        'dayOfWeek': 1,
        'hour': 10,
        'count': 1,
        'revenue': 40000,
      },
    ];
    await tester.pumpWidget(_frame(JadeHeatmap(rows: rows)));
    await tester.pumpAndSettle();

    expect(find.text('Mon'), findsOneWidget);
    expect(find.text('Thu'), findsOneWidget);
    expect(
      find.text('No trading hours recorded in this period yet.'),
      findsNothing,
    );

    // Tap any heat cell → the readout names the slot, receipts and revenue.
    // Cell keys use the unpadded label form ("Thu 8:00–10:00"); the readout
    // itself renders the padded, human-readable slot.
    await tester.tap(find.byKey(const ValueKey('heat-cell-Thu 8:00–10:00')));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Thu 08:00–10:00 · 5 receipts · GH₵2,000.00'),
      findsOneWidget,
    );
  });

  testWidgets('JadeHeatmap shows its empty state for no rows', (tester) async {
    await tester.pumpWidget(_frame(const JadeHeatmap(rows: [])));
    await tester.pumpAndSettle();

    expect(
      find.text('No trading hours recorded in this period yet.'),
      findsOneWidget,
    );
  });
}
