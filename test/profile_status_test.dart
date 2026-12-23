import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/profile/profile_page.dart';
import 'package:material_ui/material_ui.dart';

String _jwt() {
  String part(Object v) =>
      base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
  final exp =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
      1000;
  return '${part({'alg': 'HS256'})}.${part({'sub': 'staff-1', 'exp': exp})}.s';
}

http.Response _ok(Object data) => http.Response(
  jsonEncode({'success': true, 'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

Future<SessionController> _session({
  required bool Function() networkUp,
  bool Function()? accountActive,
}) async {
  FlutterSecureStorage.setMockInitialValues({
    'jx_access_token': _jwt(),
    'jx_refresh_token': 'r',
    'jx_staff': jsonEncode({
      'id': 'staff-1',
      'firstName': 'Hannah',
      'lastName': 'Aseidu',
      'role': 'owner',
      'storeId': 'store-1',
      'isActive': true,
    }),
  });
  final client = MockClient((request) async {
    if (!networkUp()) {
      throw http.ClientException('fetch failed', Uri.parse('x'));
    }
    if (request.url.path.endsWith('/auth/me')) {
      return _ok({
        'id': 'staff-1',
        'firstName': 'Hannah',
        'lastName': 'Aseidu',
        'role': 'owner',
        'storeId': 'store-1',
        'isActive': accountActive?.call() ?? true,
      });
    }
    return _ok(const []);
  });
  final session = SessionController(httpClient: client);
  await session.bootstrap();
  return session;
}

Future<void> _pumpProfile(
  WidgetTester tester,
  SessionController session, {
  Size size = const Size(480, 1600),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(session.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.light(),
      home: ProfilePage(session: session),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'online profile shows staff and API status without staff id or URL',
    (tester) async {
      final session = await _session(networkUp: () => true);
      await _pumpProfile(tester, session);

      expect(find.text('Staff status'), findsOneWidget);
      expect(find.text('Online'), findsOneWidget);
      expect(
        find.text('Active account · signed in on this device.'),
        findsOneWidget,
      );

      expect(find.text('API connection'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Connected to JadeXpress — live data.'), findsOneWidget);

      expect(find.textContaining('Staff ID'), findsNothing);
      expect(find.textContaining('staff-1'), findsNothing);
      expect(find.textContaining('http://'), findsNothing);
      expect(find.textContaining('https://'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unreachable API shows Offline on staff and API tiles', (
    tester,
  ) async {
    final session = await _session(networkUp: () => false);
    await _pumpProfile(tester, session);

    expect(session.api.offline.value, isTrue);
    expect(
      find.text('No connection right now — showing saved data.'),
      findsOneWidget,
    );
    expect(
      find.text('Not connected to JadeXpress — tap to recheck.'),
      findsOneWidget,
    );
    // Both the staff status pill and the API connection pill read Offline.
    expect(find.text('Offline'), findsNWidgets(2));
    expect(find.text('Online'), findsNothing);
    expect(find.text('Active'), findsNothing);
  });

  testWidgets('a deactivated account reads Deactivated', (tester) async {
    final session = await _session(
      networkUp: () => true,
      accountActive: () => false,
    );
    await _pumpProfile(tester, session);

    expect(session.staff?.isActive, isFalse);
    expect(find.text('Deactivated'), findsOneWidget);
    expect(
      find.text(
        'This account has been deactivated. Contact an owner to restore access.',
      ),
      findsOneWidget,
    );
    expect(find.text('Online'), findsNothing);
    // The API is still reachable even though the account is deactivated.
    expect(find.text('Active'), findsOneWidget);
  });

  testWidgets('tapping API connection rechecks and reports success', (
    tester,
  ) async {
    var up = false;
    final session = await _session(networkUp: () => up);
    await _pumpProfile(tester, session);
    expect(find.text('Offline'), findsNWidgets(2));

    up = true;
    await tester.tap(find.text('API connection'));
    await tester.pumpAndSettle();

    expect(session.api.offline.value, isFalse);
    expect(find.text('Connected — live data.'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
  });

  testWidgets('workspace card stays overflow-free on a narrow scaled phone', (
    tester,
  ) async {
    final session = await _session(networkUp: () => true);
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: JadeTheme.light(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: 1.3,
          maxScaleFactor: 1.3,
          child: ProfilePage(session: session),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('API connection'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('API connection'), findsOneWidget);
  });

  test('refreshAccountStatus persists a live deactivation', () async {
    final session = await _session(
      networkUp: () => true,
      accountActive: () => false,
    );
    expect(session.staff?.isActive, isTrue);

    expect(await session.refreshAccountStatus(), isTrue);
    expect(session.staff?.isActive, isFalse);

    final stored = jsonDecode(
      (await const FlutterSecureStorage().read(key: 'jx_staff'))!,
    ) as Map<String, dynamic>;
    expect(stored['isActive'], isFalse);
  });
}
