import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/auth/pin_pad.dart';
import 'package:jadexpress_mobile/features/auth/pin_stage.dart';
import 'package:material_ui/material_ui.dart';

/// The PIN pad owns the thumb zone of the login screen, so the two things that
/// matter are that every key still works and that four rows never overflow a
/// bounded sheet — from a 5" 360×640 phone up to a tablet.
void main() {
  Widget harness(Widget child) => MaterialApp(
    theme: JadeTheme.light(),
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(width: 320, child: child),
      ),
    ),
  );

  /// Drives the real stage at an exact viewport, so the dense/fill decisions
  /// and the keypad budget are exercised the way an Android device would.
  Future<void> pumpStage(
    WidgetTester tester,
    Size viewport, {
    int pinLength = 0,
    String? error,
    bool busy = false,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: JadeTheme.light(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: Scaffold(
            body: Container(
              decoration: const BoxDecoration(gradient: JadeTheme.heroGradient),
              child: SafeArea(
                child: PinStage(
                  firstName: 'Hanson',
                  lastName: 'Aseidu',
                  roleLabel: 'super admin',
                  roleLevel: 9,
                  pinLength: pinLength,
                  error: error,
                  busy: busy,
                  onDigit: (_) {},
                  onBackspace: () {},
                  onSubmit: () {},
                  onBack: () {},
                  onForgot: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // Not pumpAndSettle: the busy spinner animates forever.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
  }

  testWidgets('keypad rows fit every bounded sheet height', (tester) async {
    // 320dp-wide sheet at the heights left over on small, regular and large
    // Android phones once the identity block and prompt are drawn.
    for (final height in [236.0, 260.0, 300.0, 360.0, 460.0]) {
      await tester.pumpWidget(
        harness(
          SizedBox(
            height: height,
            child: PinPad(
              onDigit: (_) {},
              onBackspace: () {},
              onSubmit: () {},
              canSubmit: true,
            ),
          ),
        ),
      );
      expect(
        tester.takeException(),
        isNull,
        reason: 'keypad overflowed a ${height}dp sheet',
      );
    }
  });

  testWidgets('digits, backspace and enter stay wired', (tester) async {
    final digits = <int>[];
    var backspaces = 0;
    var submits = 0;
    await tester.pumpWidget(
      harness(
        SizedBox(
          height: 300,
          child: PinPad(
            onDigit: digits.add,
            onBackspace: () => backspaces++,
            onSubmit: () => submits++,
            canSubmit: true,
          ),
        ),
      ),
    );

    await tester.tap(find.text('1'));
    await tester.tap(find.text('2'));
    await tester.tap(find.text('3'));
    await tester.tap(find.text('4'));
    await tester.tap(find.text('5'));
    await tester.tap(find.text('6'));
    await tester.tap(find.text('7'));
    await tester.tap(find.text('8'));
    await tester.tap(find.text('9'));
    await tester.tap(find.text('0'));
    await tester.tap(find.byIcon(Icons.backspace_outlined));
    await tester.tap(find.byIcon(Icons.check_rounded));
    await tester.pump();

    expect(digits, [1, 2, 3, 4, 5, 6, 7, 8, 9, 0]);
    expect(backspaces, 1);
    expect(submits, 1);
  });

  testWidgets('enter key ignores taps until the PIN is long enough', (
    tester,
  ) async {
    var submits = 0;
    await tester.pumpWidget(
      harness(
        SizedBox(
          height: 300,
          child: PinPad(
            onDigit: (_) {},
            onBackspace: () {},
            onSubmit: () => submits++,
          ),
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.check_rounded));
    await tester.pump();
    expect(submits, 0);
  });

  testWidgets('slotted field grows 4 → 6 without overflowing', (tester) async {
    for (var length = 0; length <= 6; length++) {
      await tester.pumpWidget(
        harness(
          Center(
            child: PinField(length: length, shakeTick: length),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: 'PIN field overflowed at length $length',
      );
    }
  });

  testWidgets('whole stage fits small to large Android viewports', (
    tester,
  ) async {
    // Portrait viewports: a 5" 360×640 phone, a 6" 360×780, a Pixel-class
    // 412×915, a tablet — plus the landscape split that must at worst scroll.
    const viewports = <Size>[
      Size(360, 640),
      Size(360, 780),
      Size(412, 915),
      Size(800, 1280),
      Size(640, 360),
    ];

    for (final size in viewports) {
      await pumpStage(tester, size);

      expect(
        tester.takeException(),
        isNull,
        reason: 'stage overflowed at ${size.width}×${size.height}',
      );
      expect(find.text('Enter your PIN'), findsOneWidget);

      // On a portrait viewport the pad is fully on screen and every key is
      // reachable. Landscape/split layouts scroll instead of overflowing.
      final pad = tester.getRect(find.byType(PinPad));
      final stageRect = tester.getRect(find.byType(PinStage));
      if (size.height >= size.width) {
        expect(pad.bottom, lessThanOrEqualTo(stageRect.bottom + 0.5));
      } else {
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -400),
        );
        await tester.pump();
      }
      await tester.tap(find.text('7'), warnIfMissed: false);
      await tester.tap(find.byIcon(Icons.backspace_outlined));
      await tester.tap(find.byIcon(Icons.check_rounded));
      await tester.pump();

      expect(
        tester.takeException(),
        isNull,
        reason: 'keys were not reachable at ${size.width}×${size.height}',
      );
    }
  });

  testWidgets('keys stay at least 44dp on a 360×640 phone', (tester) async {
    await pumpStage(tester, const Size(360, 640));

    final key = tester.getSize(
      find.ancestor(of: find.text('5'), matching: find.byType(InkWell)).first,
    );
    expect(key.width, greaterThanOrEqualTo(44));
    expect(key.width, key.height); // circular keys — same dimension
  });

  testWidgets(
    'a server error replaces the prompt without knocking the layout',
    (tester) async {
      await pumpStage(
        tester,
        const Size(360, 640),
        error: 'That PIN is not correct. Please try again.',
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Enter your PIN'), findsNothing);
      expect(
        find.text('That PIN is not correct. Please try again.'),
        findsOneWidget,
      );
      // The pad stays pinned to the bottom of the screen.
      final pad = tester.getRect(find.byType(PinPad));
      final stageRect = tester.getRect(find.byType(PinStage));
      expect(pad.bottom, closeTo(stageRect.bottom, 44));
    },
  );

  testWidgets('busy state keeps the pad on screen', (tester) async {
    await pumpStage(tester, const Size(360, 640), pinLength: 4, busy: true);
    expect(tester.takeException(), isNull);
    expect(find.text('Signing you in…'), findsOneWidget);
    expect(find.byType(PinPad), findsOneWidget);
  });

  testWidgets('large system font scaling never overflows the stage', (
    tester,
  ) async {
    await pumpStage(tester, const Size(360, 640), textScale: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.text('Enter your PIN'), findsOneWidget);
  });
}
