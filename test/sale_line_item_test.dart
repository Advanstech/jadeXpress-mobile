import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/product_images.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/core/ui.dart';
import 'package:jadexpress_mobile/features/sales/sales_page.dart';
import 'package:material_ui/material_ui.dart';

Future<void> pumpTile(
  WidgetTester tester,
  Map<String, dynamic> item, {
  double width = 320,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.light(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: SaleLineItemRow(item: item),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('salesListQuery', () {
    test('asks for the branch ledger by default', () {
      expect(salesListQuery(page: 1, limit: 30), {'page': 1, 'limit': 30});
    });

    test('only narrows to one cashier when the toggle is on', () {
      expect(salesListQuery(page: 1, limit: 30, search: 'JX-2026'), {
        'page': 1,
        'limit': 30,
        'search': 'JX-2026',
      });
      expect(salesListQuery(page: 2, limit: 30, cashierId: 'staff-1'), {
        'page': 2,
        'limit': 30,
        'cashierId': 'staff-1',
      });
    });

    test('never sends an empty cashier id', () {
      expect(
        salesListQuery(page: 1, limit: 30, cashierId: ''),
        isNot(contains('cashierId')),
      );
    });

    test('sends the chosen period as from/to', () {
      final range = JadeDateRange.forPreset(
        JadePeriodPreset.today,
        now: DateTime(2026, 12, 3, 9),
      );
      final query = salesListQuery(page: 1, limit: 30, period: range);
      expect(query['from'], range.from!.toUtc().toIso8601String());
      expect(query['to'], range.to!.toUtc().toIso8601String());
    });

    test('all time adds no date keys', () {
      final query = salesListQuery(
        page: 1,
        limit: 30,
        period: JadeDateRange.all,
      );
      expect(query.containsKey('from'), isFalse);
      expect(query.containsKey('to'), isFalse);
    });
  });

  group('SaleLineItemRow', () {
    testWidgets('shows the pack shot, quantity, unit price and line total', (
      tester,
    ) async {
      await pumpTile(tester, {
        'productNameSnapshot': 'Face Facts Facial Serum - Niacinamide (30ml)',
        'quantity': 2,
        'unitPricePesewas': 8000,
        'lineTotalPesewas': 16000,
        'imageUrl': '/products/face-facts-serum.png',
      });
      expect(tester.takeException(), isNull);
      expect(find.byType(ProductImage), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('×2  ·  GH₵80.00 each'), findsOneWidget);
      expect(find.textContaining('160'), findsOneWidget);
    });

    testWidgets('falls back to a placeholder when the product has no photo', (
      tester,
    ) async {
      await pumpTile(tester, {
        'productNameSnapshot': 'Face Facts Blemish Gel Moisturiser 50ml',
        'quantity': 1,
        'unitPricePesewas': 8500,
        'lineTotalPesewas': 8500,
      });
      expect(find.byType(Image), findsNothing);
      expect(find.byIcon(Icons.medication_liquid_outlined), findsOneWidget);
      expect(find.text('GH₵85.00'), findsOneWidget);
    });

    testWidgets('long names wrap to two lines without overflowing', (
      tester,
    ) async {
      await pumpTile(tester, {
        'productNameSnapshot':
            'Now Foods Magnesium Bisglycinate Extra Strength 200mg '
            '180 Vegetarian Capsules (value pack)',
        'quantity': 1,
        'lineTotalPesewas': 24500,
        'imageUrl': '/products/now-magnesium.png',
      }, width: 290);
      expect(tester.takeException(), isNull);
      final name = tester.widget<Text>(
        find.textContaining('Now Foods Magnesium'),
      );
      expect(name.maxLines, 2);
      expect(name.overflow, TextOverflow.ellipsis);
    });
  });

  // The ledger names whoever served the receipt. The API deliberately sends
  // only a name and a role, so the app must read that shape and stay quiet
  // when an older cached row has nothing.
  group('cashierBrief', () {
    test('reads the compact cashier block the sale endpoint returns', () {
      final brief = cashierBrief({
        'id': 'staff-1',
        'firstName': 'Munzurat',
        'lastName': 'Abdullah',
        'role': 'pharmacist',
        'avatarUrl': null,
      });
      expect(brief.first, 'Munzurat');
      expect(brief.last, 'Abdullah');
      expect(brief.role, 'pharmacist');
    });

    test('is empty rather than a stray null when nobody is attached', () {
      expect(cashierBrief(null).first, isEmpty);
      expect(cashierBrief('').role, isEmpty);
      expect(cashierBrief(const <String, dynamic>{}).last, isEmpty);
    });

    test('trims the padding a hand-entered staff name arrives with', () {
      final brief = cashierBrief({'firstName': '  Suweiba ', 'lastName': ''});
      expect(brief.first, 'Suweiba');
      expect('${brief.first} ${brief.last}'.trim(), 'Suweiba');
    });
  });
}
