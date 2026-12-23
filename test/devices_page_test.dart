import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/profile/devices_sheet.dart';
import 'package:material_ui/material_ui.dart';

const _storeId = '11111111-1111-4111-8111-111111111111';

/// The page's vertical scroller — the filter chips add a second,
/// horizontal Scrollable inside the same ListView.
Finder get _pageScroll => find.byWidgetPredicate(
  (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
);

String _jwt() {
  String part(Object v) =>
      base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
  final exp =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
      1000;
  return '${part({'alg': 'HS256'})}.${part({'sub': 'staff-1', 'exp': exp})}.s';
}

class _SessionsServer {
  _SessionsServer({int otherCount = 23}) {
    final now = DateTime.now().toUtc();
    _rows = [
      {
        'id': 'sess-current',
        'device': 'JadeXpress app',
        'userAgent': 'Dart/3.14 (dart:io) iPhone',
        'ip': '154.160.10.1',
        'signedInAt': now.subtract(const Duration(hours: 2)).toIso8601String(),
        'lastUsedAt': now
            .subtract(const Duration(minutes: 2))
            .toIso8601String(),
        'expiresAt': now.add(const Duration(days: 7)).toIso8601String(),
        'current': true,
      },
      for (var i = 1; i <= otherCount; i++)
        {
          'id': 'sess-$i',
          'device': i.isEven ? 'Chrome' : 'JadeXpress app',
          'userAgent': i.isEven
              ? 'Mozilla/5.0 (Macintosh; Intel Mac OS X) Chrome/130.0.$i'
              : 'Dart/3.14 (dart:io) Android',
          'ip': '154.160.20.$i',
          'signedInAt': now.subtract(Duration(hours: 3 + i)).toIso8601String(),
          'lastUsedAt': now.subtract(Duration(hours: 2 + i)).toIso8601String(),
          'expiresAt': now.add(Duration(days: 7, hours: -i)).toIso8601String(),
          'current': false,
        },
    ];
  }

  late List<Map<String, dynamic>> _rows;
  final revokedIds = <String>[];

  MockClient get client => MockClient((request) async {
    final path = request.url.path.replaceFirst(RegExp(r'^/api/v1/?'), '');
    if (request.method == 'GET' && path == 'auth/sessions') {
      return http.Response(
        jsonEncode({'success': true, 'data': _rows}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (request.method == 'DELETE' && path.startsWith('auth/sessions/')) {
      final id = path.substring('auth/sessions/'.length);
      revokedIds.add(id);
      _rows.removeWhere((row) => row['id'] == id);
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {'revoked': true},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response(jsonEncode({'success': true, 'data': {}}), 200);
  });
}

Future<SessionController> _session(_SessionsServer server) async {
  FlutterSecureStorage.setMockInitialValues({
    'jx_access_token': _jwt(),
    'jx_refresh_token': 'refresh',
    'jx_staff': jsonEncode({
      'id': 'staff-1',
      'firstName': 'Hannah',
      'lastName': 'Aseidu',
      'role': 'owner',
      'storeId': _storeId,
    }),
    'jx_active_store_id': _storeId,
  });
  final session = SessionController(httpClient: server.client);
  await session.bootstrap();
  return session;
}

Future<void> _pumpPage(
  WidgetTester tester,
  _SessionsServer server, {
  Size size = const Size(390, 844),
  double scale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final session = await _session(server);
  addTearDown(session.dispose);

  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.light(),
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: DevicesPage(session: session),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'DevicesPage paginates other devices 10 at a time and opens DeviceDetailPage',
    (tester) async {
      final server = _SessionsServer(otherCount: 23);
      await _pumpPage(tester, server);

      expect(find.text('24 active sessions'), findsOneWidget);
      expect(find.text('Showing 10 of 23'), findsOneWidget);
      expect(find.text('154.160.20.11'), findsNothing);

      // Load page 2 (10 → 20).
      await tester.scrollUntilVisible(
        find.text('Load 10 more devices (13 remaining)'),
        240,
        scrollable: _pageScroll,
      );
      await tester.tap(find.text('Load 10 more devices (13 remaining)'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Showing 20 of 23'),
        -400,
        scrollable: _pageScroll,
      );
      expect(find.text('Showing 20 of 23'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Load 3 more devices (3 remaining)'),
        400,
        scrollable: _pageScroll,
      );
      expect(find.text('Load 3 more devices (3 remaining)'), findsOneWidget);

      // Load page 3 (20 → 23).
      await tester.scrollUntilVisible(
        find.text('Load 3 more devices (3 remaining)'),
        240,
        scrollable: _pageScroll,
      );
      await tester.tap(find.text('Load 3 more devices (3 remaining)'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Showing 23 of 23'),
        -400,
        scrollable: _pageScroll,
      );
      expect(find.text('Showing 23 of 23'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('All 23 other devices shown'),
        400,
        scrollable: _pageScroll,
      );
      expect(find.text('All 23 other devices shown'), findsOneWidget);

      // Open detail page for session 1 and sign it out from the detail screen.
      await tester.scrollUntilVisible(
        find.text('154.160.20.1'),
        -300,
        scrollable: _pageScroll,
      );
      await tester.tap(find.text('154.160.20.1'));
      await tester.pumpAndSettle();

      expect(find.text('Device details'), findsOneWidget);
      expect(find.text('sess-1'), findsOneWidget);
      expect(find.text('Dart/3.14 (dart:io) Android'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Sign out this device'),
        200,
        scrollable: _pageScroll,
      );
      await tester.tap(find.text('Sign out this device'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out').last);
      await tester.pumpAndSettle();

      expect(server.revokedIds, ['sess-1']);
      await tester.scrollUntilVisible(
        find.text('23 active sessions'),
        -500,
        scrollable: _pageScroll,
      );
      expect(find.text('23 active sessions'), findsOneWidget);
    },
  );

  testWidgets('DevicesPage fits a 320x568 phone at 1.3x text scale', (
    tester,
  ) async {
    final server = _SessionsServer(otherCount: 4);
    await _pumpPage(tester, server, size: const Size(320, 568), scale: 1.3);

    expect(tester.takeException(), isNull);
    expect(find.text('5 active sessions'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('154.160.20.1'),
      300,
      scrollable: _pageScroll,
    );
    // scrollUntilVisible can leave the IP half-clipped at the fold —
    // ensureVisible guarantees the tap target is fully on screen.
    await tester.ensureVisible(find.text('154.160.20.1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('154.160.20.1'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Device details'), findsOneWidget);
  });
}
