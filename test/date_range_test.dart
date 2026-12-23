import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/core/ui.dart';
import 'package:material_ui/material_ui.dart';

Widget harness(Widget child, {double textScale = 1.0, double width = 360}) {
  return MaterialApp(
    theme: JadeTheme.light(),
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        size: Size(width, 780),
      ),
      child: inner!,
    ),
    home: Scaffold(body: child),
  );
}

void usePhone(WidgetTester tester, {Size size = const Size(360, 780)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('JadeDateRange', () {
    final now = DateTime(2026, 12, 3, 15, 30);

    test('all time sends no bounds at all', () {
      expect(JadeDateRange.all.query, isEmpty);
      expect(JadeDateRange.all.isEmpty, isTrue);
    });

    test('today covers the whole local day', () {
      final range = JadeDateRange.forPreset(JadePeriodPreset.today, now: now);
      expect(range.from, DateTime(2026, 12, 3));
      expect(range.to, DateTime(2026, 12, 3, 23, 59, 59, 999));
      expect(range.label, 'Today');
    });

    test('last 7 days includes today', () {
      final range = JadeDateRange.forPreset(JadePeriodPreset.last7, now: now);
      expect(range.from, DateTime(2026, 11, 27));
      expect(range.to!.hour, 23);
    });

    test('last 30 days reaches back 29 days', () {
      final range = JadeDateRange.forPreset(JadePeriodPreset.last30, now: now);
      expect(range.from, DateTime(2026, 11, 4));
    });

    test('this month starts on the first', () {
      final range = JadeDateRange.forPreset(
        JadePeriodPreset.thisMonth,
        now: now,
      );
      expect(range.from, DateTime(2026, 12, 1));
    });

    test('a custom range closes its last day', () {
      final range = JadeDateRange.custom(
        DateTime(2026, 11, 1, 9, 15),
        DateTime(2026, 11, 12, 8),
      );
      expect(range.from, DateTime(2026, 11, 1));
      expect(range.to, DateTime(2026, 11, 12, 23, 59, 59, 999));
      expect(range.label, '1 Nov – 12 Nov');
    });

    test('query is ISO-8601 UTC so the API reads the same instant', () {
      final range = JadeDateRange.custom(
        DateTime(2026, 11, 1),
        DateTime(2026, 11, 12),
      );
      expect(range.query['from'], range.from!.toUtc().toIso8601String());
      expect(range.query['from'], endsWith('Z'));
      expect(range.query['to'], range.to!.toUtc().toIso8601String());
    });
  });

  group('JadePeriodBar', () {
    testWidgets('shows the presets and reports the tapped one', (tester) async {
      var picked = JadeDateRange.all;
      await tester.pumpWidget(
        harness(
          JadePeriodBar(
            value: JadeDateRange.all,
            onChanged: (value) => picked = value,
          ),
        ),
      );

      expect(find.text('All time'), findsOneWidget);
      expect(find.text('Custom'), findsOneWidget);

      await tester.tap(find.text('Today'));
      await tester.pump();

      expect(picked.preset, JadePeriodPreset.today);
    });

    testWidgets('marks the active custom range instead of "Custom"', (
      tester,
    ) async {
      final range = JadeDateRange.custom(
        DateTime(2026, 11, 1),
        DateTime(2026, 11, 12),
      );
      await tester.pumpWidget(
        harness(JadePeriodBar(value: range, onChanged: (_) {})),
      );

      expect(find.text('1 Nov – 12 Nov'), findsOneWidget);
      expect(find.text('Custom'), findsNothing);
    });

    testWidgets('survives 1.3x text on a 360dp phone', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(
        harness(
          JadePeriodBar(value: JadeDateRange.all, onChanged: (_) {}),
          textScale: 1.3,
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('reopening the picker on a stored range does not assert', (
      tester,
    ) async {
      usePhone(tester);
      final today = DateTime.now();
      final range = JadeDateRange.custom(
        today.subtract(const Duration(days: 10)),
        today,
      );
      await tester.pumpWidget(
        harness(
          JadePeriodBar(
            value: range,
            presets: const [JadePeriodPreset.today],
            onChanged: (_) {},
          ),
        ),
      );

      await tester.tap(find.text(range.label));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Choose a period'), findsOneWidget);
    });

    testWidgets('can hide the unbounded preset for reporting', (tester) async {
      await tester.pumpWidget(
        harness(
          JadePeriodBar(
            value: JadeDateRange.forPreset(JadePeriodPreset.last7),
            presets: const [JadePeriodPreset.today, JadePeriodPreset.last7],
            onChanged: (_) {},
          ),
        ),
      );

      expect(find.text('All time'), findsNothing);
      expect(find.text('Last 7 days'), findsOneWidget);
    });
  });

  group('JadeSearchField', () {
    testWidgets('submits the trimmed text on the keyboard search key', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      String? searched;

      await tester.pumpWidget(
        harness(
          JadeSearchField(
            controller: controller,
            onSearch: (value) => searched = value,
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), '  JX-261130  ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(searched, 'JX-261130');
    });

    testWidgets('clear empties the field and asks for the unfiltered list', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'JX-261130');
      addTearDown(controller.dispose);
      final searched = <String>[];

      await tester.pumpWidget(
        harness(
          JadeSearchField(controller: controller, onSearch: searched.add),
        ),
      );

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();

      expect(controller.text, isEmpty);
      expect(searched, ['']);
    });

    testWidgets('turns off autocorrect and suggestions', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        harness(JadeSearchField(controller: controller, onSearch: (_) {})),
      );

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.autocorrect, isFalse);
      expect(field.enableSuggestions, isFalse);
      expect(field.textInputAction, TextInputAction.search);
    });
  });
}
