import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/features/auth/login_page.dart';
import 'package:jadexpress_mobile/features/auth/pin_keyboard.dart';
import 'package:material_ui/material_ui.dart';

/// A phone with a Bluetooth keyboard, a POS terminal, and the Chrome harness
/// all type the PIN. These tests pin that behaviour down.
void main() {
  late List<int> digits;
  late int backspaces;
  late int submits;
  late int backTaps;

  Widget harness({bool enabled = true, Widget? child}) {
    digits = <int>[];
    backspaces = 0;
    submits = 0;
    backTaps = 0;
    return MaterialApp(
      home: Scaffold(
        body: PinKeyboardScope(
          enabled: enabled,
          onDigit: digits.add,
          onBackspace: () => backspaces++,
          onSubmit: () => submits++,
          onBack: () => backTaps++,
          child: child ?? const SizedBox.expand(),
        ),
      ),
    );
  }

  testWidgets('digits on the number row reach the pad', (tester) async {
    await tester.pumpWidget(harness());

    for (final key in [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit7,
    ]) {
      await tester.sendKeyEvent(key);
    }

    expect(digits, [1, 3, 7]);
  });

  testWidgets('the numeric keypad reaches the pad too', (tester) async {
    await tester.pumpWidget(harness());

    await tester.sendKeyEvent(LogicalKeyboardKey.numpad4);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad0);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad9);

    expect(digits, [4, 0, 9]);
  });

  testWidgets('backspace deletes, Enter submits, Escape goes back', (
    tester,
  ) async {
    await tester.pumpWidget(harness());

    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);

    expect(backspaces, 1);
    expect(submits, 1);
    expect(backTaps, 1);
  });

  testWidgets('no keys are consumed while the pad is disabled', (tester) async {
    await tester.pumpWidget(harness(enabled: false));

    await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);

    expect(digits, isEmpty);
    expect(submits, 0);
  });

  testWidgets('a focused text field keeps its own digits', (tester) async {
    await tester.pumpWidget(harness(child: const TextField(autofocus: true)));
    await tester.tap(find.byType(TextField));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.digit8);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);

    expect(digits, isEmpty, reason: 'the PIN pad must not steal form input');
    expect(submits, 0);
  });

  group('auto-submit length', () {
    test('signs in at exactly 4 or 6 digits', () {
      expect(pinTargetFor(4), 4);
      expect(pinTargetFor(6), 6);
    });

    test('never guesses for an unknown or invalid length', () {
      // Legacy accounts: the API learns the length on the first successful
      // sign-in, so the pad must wait for the explicit check mark until then.
      expect(pinTargetFor(null), isNull);
      expect(pinTargetFor(5), isNull);
      expect(pinTargetFor(0), isNull);
    });
  });
}
