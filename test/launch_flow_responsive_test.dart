import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/onboarding/hero_stage.dart';
import 'package:jadexpress_mobile/features/onboarding/launch_flow.dart';
import 'package:material_ui/material_ui.dart';

/// The boards the team actually carries: old 4.7" handsets, the 16:9
/// Tecno/Infinix screens that dominate the market, modern 20:9 Samsungs, a
/// once-common 480dp Galaxy J, and a landscape fold.
const _phones = <String, Size>{
  '320x568 · old Sony / Moto E': Size(320, 568),
  '360x640 · Tecno / Infinix 16:9': Size(360, 640),
  '360x800 · Camon / Note 20:9': Size(360, 800),
  '412x915 · Pixel / Galaxy A': Size(412, 915),
  '480x800 · Galaxy J': Size(480, 800),
  '780x360 · landscape': Size(780, 360),
};

Widget _app(Widget child, {double scale = 1}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: JadeTheme.light(),
  builder: (context, inner) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: inner!,
  ),
  home: child,
);

Future<void> _pump(
  WidgetTester tester,
  Size size,
  Widget child, {
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(child, scale: scale));
  // Not pumpAndSettle: the splash spinner never settles by design.
  await tester.pump(const Duration(milliseconds: 900));
}

void main() {
  testWidgets('the splash holds its lockup on every board', (tester) async {
    for (final entry in _phones.entries) {
      for (final scale in [1.0, 1.3]) {
        await _pump(tester, entry.value, const SplashScreen(), scale: scale);
        expect(
          tester.takeException(),
          isNull,
          reason: '${entry.key} at ${scale}x',
        );
        expect(find.text('JadeXpress'), findsOneWidget, reason: entry.key);
        expect(
          find.text('ENTERPRISE IN YOUR PALM'),
          findsOneWidget,
          reason: entry.key,
        );
      }
    }
  });

  testWidgets('onboarding fits every board, including 1.3x text', (
    tester,
  ) async {
    final controller = PageController();
    addTearDown(controller.dispose);

    for (final entry in _phones.entries) {
      for (final scale in [1.0, 1.3]) {
        await _pump(
          tester,
          entry.value,
          OnboardingView(
            controller: controller,
            step: 0,
            onChanged: (_) {},
            onComplete: () {},
          ),
          scale: scale,
        );
        final reason = '${entry.key} at ${scale}x';
        expect(tester.takeException(), isNull, reason: reason);
        expect(find.text('Continue'), findsOneWidget, reason: reason);
        expect(
          find.textContaining('Know the business'),
          findsOneWidget,
          reason: reason,
        );

        // The one control that has to be reachable with a thumb, always.
        final button = tester.getSize(
          find.widgetWithText(FilledButton, 'Continue'),
        );
        expect(button.height, greaterThanOrEqualTo(48), reason: reason);
        expect(button.width, greaterThanOrEqualTo(200), reason: reason);
      }
    }
  });

  testWidgets('the last slide offers the workspace, not a dead Continue', (
    tester,
  ) async {
    final controller = PageController();
    addTearDown(controller.dispose);
    await _pump(
      tester,
      const Size(360, 640),
      OnboardingView(
        controller: controller,
        step: 2,
        onChanged: (_) {},
        onComplete: () {},
      ),
      scale: 1.3,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Enter your workspace'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
  });

  testWidgets('the hero stack scales with the board and caps on tablets', (
    tester,
  ) async {
    Future<double> heightAt(double width) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          Center(
            child: SizedBox(width: width, child: const HeroStage(index: 0)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '${width}dp');
      return tester.getSize(find.byType(HeroStage)).height;
    }

    final small = await heightAt(320);
    final typical = await heightAt(390);
    final large = await heightAt(430);
    final tablet = await heightAt(900);

    expect(small, lessThan(typical));
    expect(typical, lessThan(large));
    expect(large, lessThan(tablet));
    // Past ~460dp the composition stops growing, so a tablet gets the same
    // phone-shaped stack instead of cards drifting off the screen.
    expect(tablet, await heightAt(1200));
  });
}
