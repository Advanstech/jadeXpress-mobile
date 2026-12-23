import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:jadexpress_mobile/core/format.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/core/ui.dart';
import 'package:jadexpress_mobile/core/visuals.dart';
import 'package:jadexpress_mobile/features/auth/login_page.dart';
import 'package:jadexpress_mobile/features/auth/recovery_sheet.dart';
import 'package:jadexpress_mobile/features/more/more_page.dart';
import 'package:jadexpress_mobile/features/profile/profile_page.dart';
import 'package:jadexpress_mobile/features/shell/home_shell.dart';
import 'package:jadexpress_mobile/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('money', () {
    test('formats integer pesewas as cedis', () {
      expect(money(18000), contains('180'));
      expect(money(0), contains('0'));
    });

    test('renders a dash when the API has no amount', () {
      expect(money(null), '—');
    });

    test('compactMoney shortens large totals cleanly', () {
      expect(compactMoney(125000000), 'GH₵1.3M');
      expect(compactMoney(125000000000), 'GH₵1.3B');
      expect(compactMoney(null), '—');
    });
  });

  group('pickAmount', () {
    test('accepts the first numeric or numeric-string key', () {
      expect(
        pickAmount({'total': '21500', 'other': 1}, ['missing', 'total']),
        21500,
      );
      expect(pickAmount({'missing': null}, ['total']), isNull);
    });
  });

  testWidgets(
    'RevenueTrendChart accepts numeric-string values and tap selection',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: JadeTheme.light(),
          home: const Scaffold(
            body: RevenueTrendChart(
              rows: [
                {'date': '2026-11-25', 'revenue': '108000', 'count': '2'},
                {'date': '2026-11-26', 'revenue': 54000, 'count': 1},
                {'date': '2026-11-27', 'revenue': 'invalid', 'count': null},
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final messages = tester
          .widgetList<Tooltip>(find.byType(Tooltip))
          .map((tooltip) => tooltip.message)
          .toList();
      expect(messages, hasLength(3));
      expect(messages[0], contains('1,080'));
      expect(messages[0], contains('2 sales'));
      expect(messages[1], contains('540'));
      expect(messages[1], contains('1 sale'));
      expect(messages[2], contains('0 sales'));

      // Tap the first day bar and verify the selected callout updates.
      await tester.tap(find.text('25'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1,080'), findsOneWidget);
    },
  );

  group('StaffMember', () {
    StaffMember staff(String role) => StaffMember(
      id: 's1',
      firstName: 'Hannah',
      lastName: 'Aseidu',
      role: role,
      storeId: 'store-1',
    );

    test('only approving roles may sign off', () {
      expect(staff('owner').canApprove, isTrue);
      expect(staff('manager').canApprove, isTrue);
      expect(staff('cashier').canApprove, isFalse);
    });

    test('only the owner family may switch branches', () {
      expect(staff('owner').canSwitchBranches, isTrue);
      expect(staff('manager').canSwitchBranches, isFalse);
    });

    test('role labels drop the underscore', () {
      expect(staff('super_admin').roleLabel, 'super admin');
    });
  });

  group('theme mode', () {
    test('defaults to system and persists every explicit choice', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final session = SessionController();
      await session.bootstrap();
      expect(session.themeMode, ThemeMode.system);

      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await session.setThemeMode(mode);
        expect(session.themeMode, mode);
        expect(
          await const FlutterSecureStorage().read(key: 'jx_theme_mode'),
          mode.name,
        );

        final restored = SessionController();
        await restored.bootstrap();
        expect(restored.themeMode, mode);
      }
    });

    testWidgets('app follows system, light and dark selections', (
      tester,
    ) async {
      FlutterSecureStorage.setMockInitialValues({
        'jx_onboarding_seen_v1': 'yes',
      });
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      final session = SessionController();
      await session.bootstrap();
      await tester.pumpWidget(JadeXpressApp(session: session));
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pumpAndSettle();

      Brightness activeBrightness() =>
          Theme.of(tester.element(find.byType(LoginPage))).brightness;

      expect(session.themeMode, ThemeMode.system);
      expect(activeBrightness(), Brightness.dark);

      await session.setThemeMode(ThemeMode.light);
      await tester.pumpAndSettle();
      expect(activeBrightness(), Brightness.light);

      await session.setThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();
      expect(activeBrightness(), Brightness.dark);

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await session.setThemeMode(ThemeMode.system);
      await tester.pumpAndSettle();
      expect(activeBrightness(), Brightness.light);
    });

    testWidgets('Profile exposes a working three-way theme selector', (
      tester,
    ) async {
      FlutterSecureStorage.setMockInitialValues({});
      tester.view.physicalSize = const Size(1200, 2800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final session = SessionController();
      await session.bootstrap();
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: session,
          builder: (context, _) => MaterialApp(
            theme: JadeTheme.light(),
            darkTheme: JadeTheme.dark(),
            themeMode: session.themeMode,
            home: Scaffold(body: ProfilePage(session: session)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final selector = find.byType(SegmentedButton<ThemeMode>);
      expect(find.text('System'), findsOneWidget);
      expect(find.text('Light'), findsOneWidget);
      expect(find.text('Dark'), findsOneWidget);
      expect(tester.widget<SegmentedButton<ThemeMode>>(selector).selected, {
        ThemeMode.system,
      });

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(session.themeMode, ThemeMode.dark);
      expect(tester.widget<SegmentedButton<ThemeMode>>(selector).selected, {
        ThemeMode.dark,
      });
      expect(
        Theme.of(tester.element(find.byType(ProfilePage))).brightness,
        Brightness.dark,
      );
    });

    testWidgets(
      'Appearance theme labels stay on one line on a narrow scaled phone',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({});
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final session = SessionController();
        await session.bootstrap();
        addTearDown(session.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: JadeTheme.light(),
            home: MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.3,
              maxScaleFactor: 1.3,
              child: Scaffold(body: ProfilePage(session: session)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byType(SegmentedButton<ThemeMode>),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        for (final label in const ['System', 'Light', 'Dark']) {
          final size = tester.getSize(find.text(label));
          expect(
            size.height,
            lessThan(30),
            reason:
                '$label wrapped onto multiple lines (height=${size.height})',
          );
        }
      },
    );
  });

  testWidgets('StatusChip humanises an approval status', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: StatusChip(status: 'pending_approval')),
      ),
    );
    expect(find.text('pending approval'), findsOneWidget);
  });

  testWidgets('shell renders its four destinations', (tester) async {
    final session = SessionController();
    await tester.pumpWidget(
      MaterialApp(
        theme: JadeTheme.light(),
        home: HomeShell(session: session),
      ),
    );
    await tester.pump();
    expect(find.byType(NavigationBar), findsOneWidget);
    for (final label in ['Overview', 'Approvals', 'Sales', 'More']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('More lists executive and live management modules for owner', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    FlutterSecureStorage.setMockInitialValues({
      'jx_access_token': 'tok',
      'jx_staff': jsonEncode({
        'id': 'u1',
        'firstName': 'Hannah',
        'lastName': 'A',
        'role': 'owner',
        'storeId': 's1',
      }),
    });
    final session = SessionController();
    await session.bootstrap();

    await tester.pumpWidget(
      MaterialApp(
        theme: JadeTheme.light(),
        home: Scaffold(
          body: MorePage(session: session, onBranchSwitched: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in [
      'Analytics',
      'Audit log',
      'Branches',
      'Inventory',
      'Suppliers',
      'Finance',
      'Users',
      'Expenses',
      'Alerts',
      'Payment rail',
      'Profile',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets(
    'Narrow Android phone with 1.35x text scale renders without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });

      FlutterSecureStorage.setMockInitialValues({
        'jx_access_token': 'tok',
        'jx_staff': jsonEncode({
          'id': 'u1',
          'firstName': 'Hannah',
          'lastName': 'A',
          'role': 'owner',
          'storeId': 's1',
        }),
      });
      final session = SessionController();
      await session.bootstrap();

      await tester.pumpWidget(
        MaterialApp(
          theme: JadeTheme.light(),
          home: Scaffold(
            body: MorePage(session: session, onBranchSwitched: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('RecoverySheet fits cleanly with Android keyboard open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.reset);

    final session = SessionController();
    await tester.pumpWidget(
      MaterialApp(
        theme: JadeTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showRecoverySheet(
                  context,
                  api: session.api,
                  kind: RecoveryKind.password,
                ),
                child: const Text('Recover'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Recover'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Reset your password'), findsOneWidget);
  });
}
