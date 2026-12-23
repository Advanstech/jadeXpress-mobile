import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/auth/login_page.dart';
import 'package:material_ui/material_ui.dart';

/// The live roster shape: leadership plus floor staff, with the two global
/// admin roles the picker must never show.
const _roster = [
  {
    'id': 'h1',
    'storeId': 's1',
    'firstName': 'Hannah',
    'lastName': 'Aseidu',
    'role': 'owner',
    'pinLength': 6,
  },
  {
    'id': 'h2',
    'storeId': 's1',
    'firstName': 'Hanson',
    'lastName': 'Peprah',
    'role': 'super_admin',
    'pinLength': 6,
  },
  {
    'id': 'h3',
    'storeId': '',
    'firstName': 'Root',
    'lastName': 'Account',
    'role': 'root',
  },
  {
    'id': 'h4',
    'storeId': 's1',
    'firstName': 'SIISI',
    'lastName': 'ADDO',
    'role': 'cashier',
    'pinLength': 4,
  },
];

MockClient _api() => MockClient((request) async {
  final path = request.url.path;
  if (path.endsWith('/staff/roster')) {
    return http.Response(jsonEncode({'success': true, 'data': _roster}), 200);
  }
  if (path.endsWith('/staff/lookup')) {
    final email = request.url.queryParameters['email'] ?? '';
    final found = email == 'ghost@jadexpress.com'
        ? null
        : {
            'id': 'h2',
            'storeId': 's1',
            'firstName': 'Hanson',
            'lastName': 'Peprah',
            'role': 'super_admin',
            'email': email,
          };
    return http.Response(jsonEncode({'success': true, 'data': found}), 200);
  }
  return http.Response(
    jsonEncode({'success': false, 'message': 'unexpected ${request.url}'}),
    404,
  );
});

Future<SessionController> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final session = SessionController(httpClient: _api());
  addTearDown(session.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.light(),
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: inner!,
      ),
      home: LoginPage(session: session),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return session;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('only the owner sits on the front picker; workers stay hidden', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('Hannah Aseidu'), findsOneWidget);
    expect(find.text('SIISI ADDO'), findsNothing);
    expect(find.text('Hanson Peprah'), findsNothing);
    expect(find.text('Root Account'), findsNothing);
    expect(find.text('Name not listed? Access here'), findsOneWidget);
  });

  testWidgets('the footer carries no infrastructure URL', (tester) async {
    await _pump(tester);

    expect(find.text('PRIVATE & ENCRYPTED'), findsOneWidget);
    expect(find.textContaining('railway'), findsNothing);
    expect(find.textContaining('api/v1'), findsNothing);
  });

  testWidgets('the access link resolves an account into the password sheet', (
    tester,
  ) async {
    await _pump(tester);

    await tester.tap(find.text('Name not listed? Access here'));
    await _settle(tester);
    expect(find.text('Access account'), findsOneWidget);
    expect(find.text('Name not listed?'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'hanson@jadexpress.com');
    await tester.tap(find.text('Continue'));
    await _settle(tester);

    // The password sheet now knows who it is signing in — no email typing.
    expect(find.text('Hanson Peprah'), findsOneWidget);
    expect(find.text('Enter workspace'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
  });

  testWidgets('an unknown email stays on the sheet with a plain message', (
    tester,
  ) async {
    await _pump(tester);

    await tester.tap(find.text('Name not listed? Access here'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), 'ghost@jadexpress.com');
    await tester.tap(find.text('Continue'));
    await _settle(tester);

    expect(find.text('No account found with that email.'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Enter workspace'), findsNothing);
  });

  testWidgets('picker and access sheet fit a small board at 1.3x', (
    tester,
  ) async {
    await _pump(tester, size: const Size(320, 568), scale: 1.3);
    expect(tester.takeException(), isNull);

    // On a short board the link lives below the fold — reach it by scrolling,
    // exactly as a thumb would.
    await tester.ensureVisible(find.text('Name not listed? Access here'));
    await tester.pump();
    await tester.tap(find.text('Name not listed? Access here'));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Continue'), findsOneWidget);
  });
}
