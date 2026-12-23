import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/profile/profile_page.dart';
import 'package:jadexpress_mobile/features/shell/workspace_drawer.dart';
import 'package:material_ui/material_ui.dart';

Future<SessionController> _session(String role) async {
  FlutterSecureStorage.setMockInitialValues({
    'jx_access_token': 'token',
    'jx_refresh_token': 'refresh',
    'jx_staff': jsonEncode({
      'id': 's1',
      'firstName': 'Hanson',
      'lastName': 'Peprah',
      'role': role,
      'storeId': 'st1',
    }),
  });
  final session = SessionController();
  await session.bootstrap();
  return session;
}

class DrawerHarness {
  const DrawerHarness(this.tabs);

  final List<int> tabs;
}

Future<DrawerHarness> pumpDrawer(
  WidgetTester tester, {
  required String role,
  int pending = 0,
  int currentIndex = 0,
  Size viewSize = const Size(375, 667),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = viewSize;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final session = await _session(role);
  final tabs = <int>[];
  final key = GlobalKey<ScaffoldState>();

  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.light(),
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: Scaffold(
          key: key,
          drawer: WorkspaceDrawer(
            session: session,
            onSelectTab: tabs.add,
            onBranchSwitched: () {},
            currentIndex: currentIndex,
            pendingCount: pending,
          ),
          body: const SizedBox.shrink(),
        ),
      ),
    ),
  );
  key.currentState!.openDrawer();
  await tester.pumpAndSettle();
  return DrawerHarness(tabs);
}

void main() {
  testWidgets('manager sees every destination, with the pending count', (
    tester,
  ) async {
    await pumpDrawer(tester, role: 'super_admin', pending: 43);

    for (final label in const [
      'Overview',
      'Approvals',
      'Sales ledger',
      'Analytics',
      'Inventory',
      'Suppliers',
      'Finance',
      'Team & access',
      'Audit log',
      'Alerts',
      'Branches',
    ]) {
      expect(find.text(label), findsOneWidget, reason: 'missing "$label"');
    }

    // The pending line lives in the header, above the fold. It is asserted
    // before the footer scroll: the drawer list recycles off-screen rows, so
    // the header is gone from the tree once the footer is scrolled into view
    // (the whole card no longer fits a 667dp board at the larger type ramp).
    expect(find.text('43 decisions need attention'), findsOneWidget);
    expect(find.text('43'), findsOneWidget);

    // The quiet footer sits past the fold on a short phone.
    await tester.scrollUntilVisible(
      find.text('Profile & security'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Payment rail'), findsOneWidget);
    expect(find.text('Profile & security'), findsOneWidget);
  });

  testWidgets('only Overview and Approvals carry a helper line', (
    tester,
  ) async {
    await pumpDrawer(tester, role: 'super_admin', pending: 2);

    // First-week orientation stays on the two tabs people get wrong.
    expect(find.text('Live sales pulse and charts'), findsOneWidget);
    expect(find.text('EOD, refunds, POs, expenses'), findsOneWidget);
    // Sales ledger is self-explanatory — no second line under it.
    expect(
      find.descendant(
        of: find
            .ancestor(of: find.text('Sales ledger'), matching: find.byType(Row))
            .first,
        matching: find.byType(Text),
      ),
      findsOneWidget,
    );
  });

  testWidgets('floor staff lose the management-only tiles', (tester) async {
    await pumpDrawer(tester, role: 'cashier');

    expect(find.text('Analytics'), findsNothing);
    expect(find.text('Audit log'), findsNothing);
    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('Sales ledger'), findsOneWidget);
    expect(find.text('Nothing is waiting on you'), findsOneWidget);
  });

  testWidgets('the drawer fits a small phone and a large system font', (
    tester,
  ) async {
    await pumpDrawer(
      tester,
      role: 'super_admin',
      pending: 7,
      viewSize: const Size(360, 640),
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);

    await pumpDrawer(
      tester,
      role: 'super_admin',
      viewSize: const Size(412, 915),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the current tab is the only one marked, and taps switch tabs', (
    tester,
  ) async {
    final harness = await pumpDrawer(
      tester,
      role: 'super_admin',
      currentIndex: 1,
    );

    // Exactly one row carries the "you are here" tick.
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);

    await tester.tap(find.text('Sales ledger'));
    await tester.pumpAndSettle();
    expect(harness.tabs, [2]);
  });

  testWidgets('the identity card opens the profile', (tester) async {
    await pumpDrawer(tester, role: 'owner');

    await tester.tap(find.text('Hanson Peprah'));
    await tester.pumpAndSettle();

    expect(find.byType(ProfilePage), findsOneWidget);
  });
}
