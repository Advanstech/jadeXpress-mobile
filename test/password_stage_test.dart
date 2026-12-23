import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/auth/password_stage.dart';
import 'package:material_ui/material_ui.dart';

class StageHarness {
  final formKey = GlobalKey<FormState>();
  final email = TextEditingController();
  final password = TextEditingController();
  int submitted = 0;
  int back = 0;
  int forgot = 0;
  int toggled = 0;
  bool showPassword = false;
  bool busy = false;
  String? error;

  Widget build() {
    return StatefulBuilder(
      builder: (context, setState) => PasswordStage(
        formKey: formKey,
        emailController: email,
        passwordController: password,
        showPassword: showPassword,
        busy: busy,
        error: error,
        onSubmit: () {
          submitted++;
          formKey.currentState?.validate();
        },
        onBack: () => back++,
        onForgotPassword: () => forgot++,
        onTogglePassword: () {
          toggled++;
          setState(() => showPassword = !showPassword);
        },
      ),
    );
  }
}

Future<void> pumpStage(
  WidgetTester tester,
  Size size,
  StageHarness h, {
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.dark(),
      home: Scaffold(
        body: Container(
          decoration: const BoxDecoration(gradient: JadeTheme.heroGradient),
          child: SafeArea(
            child: MediaQuery.withClampedTextScaling(
              minScaleFactor: textScale,
              maxScaleFactor: textScale,
              child: h.build(),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('PasswordStage', () {
    testWidgets('fits common Android sizes with the form on screen', (
      tester,
    ) async {
      for (final size in [
        const Size(360, 640),
        const Size(375, 667),
        const Size(412, 915),
        const Size(600, 960),
      ]) {
        final h = StageHarness();
        await pumpStage(tester, size, h);
        expect(tester.takeException(), isNull, reason: '$size');
        expect(find.text('Use your password'), findsOneWidget);
        final button = tester.getRect(
          find.widgetWithText(FilledButton, 'Enter workspace'),
        );
        expect(
          button.bottom,
          lessThanOrEqualTo(size.height),
          reason: 'sign-in button cut off at $size',
        );
      }
    });

    testWidgets('validates empty fields instead of submitting silently', (
      tester,
    ) async {
      final h = StageHarness();
      await pumpStage(tester, const Size(375, 667), h);
      await tester.tap(find.widgetWithText(FilledButton, 'Enter workspace'));
      await tester.pumpAndSettle();
      expect(h.submitted, 1);
      expect(find.text('Enter your work email.'), findsOneWidget);
      expect(find.text('Enter your password.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('password visibility toggle and recovery actions work', (
      tester,
    ) async {
      final h = StageHarness();
      await pumpStage(tester, const Size(375, 667), h);
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(h.toggled, 1);
      expect(h.showPassword, isTrue);

      await tester.tap(find.text('Forgot password?'));
      expect(h.forgot, 1);

      await tester.tap(find.byTooltip('Back to PIN sign-in'));
      expect(h.back, 1);
    });

    testWidgets('error state still fits above the bottom-anchored form', (
      tester,
    ) async {
      final h = StageHarness()
        ..error = 'The password does not match this email.';
      await pumpStage(tester, const Size(375, 667), h);
      expect(find.text('Sign-in unsuccessful'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final button = tester.getRect(
        find.widgetWithText(FilledButton, 'Enter workspace'),
      );
      expect(button.bottom, lessThanOrEqualTo(667));
    });

    testWidgets('keyboard-open viewport scrolls to the form', (tester) async {
      final h = StageHarness();
      await pumpStage(tester, const Size(375, 340), h);
      expect(tester.takeException(), isNull);

      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -420),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Enter workspace'));
      expect(h.submitted, 1);
    });

    testWidgets('larger system font never overflows', (tester) async {
      final h = StageHarness();
      await pumpStage(tester, const Size(360, 640), h, textScale: 1.3);
      expect(tester.takeException(), isNull);
    });
  });
}
