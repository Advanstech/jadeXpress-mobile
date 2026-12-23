import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/format.dart';
import 'package:jadexpress_mobile/core/money_text.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:material_ui/material_ui.dart';

const _style = TextStyle(fontSize: 22, fontWeight: FontWeight.w800);

Future<void> pumpMoney(
  WidgetTester tester,
  num? pesewas, {
  double width = 320,
  bool expandable = true,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: MoneyText(pesewas, style: _style, expandable: expandable),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('compactMoney', () {
    test('keeps full precision under a thousand cedis', () {
      expect(compactMoney(99900), 'GH₵999.00');
      expect(compactMoney(0), 'GH₵0.00');
      expect(compactMoney(1250), 'GH₵12.50');
    });

    test('compacts thousands, millions and billions', () {
      expect(compactMoney(100000), 'GH₵1K');
      expect(compactMoney(50000000), 'GH₵500K');
      expect(compactMoney(85417219), 'GH₵854.2K');
      expect(compactMoney(120000000), 'GH₵1.2M');
      expect(compactMoney(50000000000), 'GH₵500M');
      expect(compactMoney(1000000000000), 'GH₵10B');
    });

    test('climbs a tier instead of reading 1000K', () {
      expect(compactMoney(99950000), 'GH₵999.5K');
      expect(compactMoney(99995000), 'GH₵1M');
      expect(compactMoney(99995000000), 'GH₵1B');
    });

    test('keeps the sign in front of the symbol', () {
      expect(compactMoney(-85417219), '-GH₵854.2K');
    });

    test('handles missing amounts', () {
      expect(compactMoney(null), '—');
      expect(money(null), '—');
    });

    test('the exact figure is still available', () {
      expect(money(85417219), 'GH₵854,172.19');
    });
  });

  group('MoneyText', () {
    testWidgets('shows the exact figure when it fits', (tester) async {
      await pumpMoney(tester, 85417219, width: 400);

      expect(find.text('GH₵854,172.19'), findsOneWidget);
      expect(find.byIcon(Icons.unfold_more_rounded), findsNothing);
    });

    testWidgets('compacts and reveals the exact figure on tap', (tester) async {
      await pumpMoney(tester, 85417219, width: 90);

      expect(find.text('GH₵854.2K'), findsOneWidget);
      expect(find.text('GH₵854,172.19'), findsNothing);
      expect(find.byIcon(Icons.unfold_more_rounded), findsOneWidget);

      await tester.tap(find.byType(MoneyText));
      await tester.pump();

      expect(find.text('GH₵854,172.19'), findsOneWidget);
      expect(find.byIcon(Icons.unfold_less_rounded), findsOneWidget);

      await tester.tap(find.byType(MoneyText));
      await tester.pump();

      expect(find.text('GH₵854.2K'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('never overflows a 320dp phone, even when expanded', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await pumpMoney(tester, 85417219, width: 120, textScale: 1.3);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(MoneyText));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('small amounts stay exact and are not tappable', (
      tester,
    ) async {
      await pumpMoney(tester, 1250, width: 90);

      expect(find.text('GH₵12.50'), findsOneWidget);
      expect(find.byIcon(Icons.unfold_more_rounded), findsNothing);
    });

    testWidgets('a disabled expandable renders the compact figure only', (
      tester,
    ) async {
      await pumpMoney(tester, 85417219, width: 90, expandable: false);

      expect(find.text('GH₵854.2K'), findsOneWidget);
      expect(find.byIcon(Icons.unfold_more_rounded), findsNothing);
    });

    testWidgets('missing amounts fall back to a dash', (tester) async {
      await pumpMoney(tester, null, width: 200);

      expect(find.text('—'), findsOneWidget);
      expect(find.byIcon(Icons.unfold_more_rounded), findsNothing);
    });
  });
}
