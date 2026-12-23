import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/money_text.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/core/ui.dart';
import 'package:material_ui/material_ui.dart';

/// The overview dashboard used to crash with
/// `RenderIntrinsicHeight ... size: MISSING` / `RenderBox was not laid out`.
///
/// Cause: `IntrinsicHeight(Row(Expanded(Card(MoneyText))))`. MoneyText measures
/// its own width with a `LayoutBuilder`, and a LayoutBuilder cannot answer an
/// intrinsic-height query, so the whole frame aborted. [JadeMetricRow] is the
/// replacement, and these tests keep it free of that dependency.
Widget _tile({required num? amount, required String caption}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Payables',
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 14),
      MoneyText(
        amount,
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 4),
      Text(caption, maxLines: 2, overflow: TextOverflow.ellipsis),
    ],
  );
}

Future<void> _pump(
  WidgetTester tester,
  Size size, {
  double scale = 1,
  int cells = 2,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.light(),
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: inner!,
      ),
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            JadeMetricRow(
              children: [
                for (var i = 0; i < cells; i++)
                  _tile(
                    amount: 128400000 + i,
                    caption: i == 0
                        ? '2 overdue balances'
                        : 'after cost of goods and every expense',
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  const phones = <String, Size>{
    '320x568': Size(320, 568),
    '360x640': Size(360, 640),
    '412x915': Size(412, 915),
  };

  for (final entry in phones.entries) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('metric strip renders on ${entry.key} at ${scale}x', (
        tester,
      ) async {
        await _pump(tester, entry.value, scale: scale);
        expect(tester.takeException(), isNull);
        expect(find.byType(MoneyText), findsNWidgets(2));
      });
    }
  }

  testWidgets('three cells share one card without measuring intrinsics', (
    tester,
  ) async {
    await _pump(tester, const Size(360, 640), scale: 1.3, cells: 3);
    expect(tester.takeException(), isNull);
    expect(find.byType(MoneyText), findsNWidgets(3));
    expect(find.byType(Card), findsOneWidget);
  });

  testWidgets('the strip stays inside the page width', (tester) async {
    await _pump(tester, const Size(320, 568));
    final card = tester.getRect(find.byType(Card));
    expect(card.left, greaterThanOrEqualTo(0));
    expect(card.right, lessThanOrEqualTo(320));
  });
}
