import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/management/detail_sheets.dart';
import 'package:material_ui/material_ui.dart';

const _storeId = '11111111-1111-4111-8111-111111111111';

String _jwt() {
  String part(Object v) =>
      base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
  final exp =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
      1000;
  return '${part({'alg': 'HS256'})}.${part({'sub': 'staff-1', 'exp': exp})}.s';
}

http.Response _ok(Object? data) => http.Response(
  jsonEncode({'success': true, 'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _movement(int i) => {
  'id': 'mv-$i',
  'type': i.isEven ? 'sale_out' : 'return_in',
  'quantityBefore': 27,
  'quantityAfter': i.isEven ? 26 : 27,
  'staffName': 'Hannah Aseidu',
  'createdAt': '2026-12-22T12:${(i % 60).toString().padLeft(2, '0')}:00.000Z',
};

/// Stand-in for the real ledger endpoint (`GET inventory/movements/:productId`)
/// which already accepts `page`/`limit` and answers `{data, total, page, limit}`.
class _LedgerServer {
  _LedgerServer({this.total = 45});

  final int total;
  bool failPage2 = false;
  final pages = <int>[];
  final limits = <int>[];

  MockClient get client => MockClient((request) async {
    final path = request.url.path.replaceFirst(RegExp(r'^/api/v1/?'), '');
    if (path == 'inventory/products/prod-1') {
      return _ok({
        'id': 'prod-1',
        'name': 'Orgain Creatine',
        'sku': 'ORGAINCR-XKWO-1KDB-3',
        'sellingPricePesewas': 25000,
        'costPricePesewas': 18000,
        'type': 'supplement',
        'reorderPoint': 5,
      });
    }
    if (path == 'inventory/stock/prod-1') {
      return _ok({'quantityOnHand': 27});
    }
    if (path == 'inventory/movements/prod-1') {
      final page =
          int.tryParse(request.url.queryParameters['page'] ?? '1') ?? 1;
      final limit =
          int.tryParse(request.url.queryParameters['limit'] ?? '20') ?? 20;
      pages.add(page);
      limits.add(limit);
      if (failPage2 && page == 2) {
        return http.Response(
          jsonEncode({'success': false, 'message': 'Ledger temporarily down'}),
          503,
          headers: {'content-type': 'application/json'},
        );
      }
      final start = (page - 1) * limit;
      final end = (start + limit).clamp(0, total);
      final rows = [for (var i = start; i < end; i++) _movement(i)];
      return _ok({'data': rows, 'total': total, 'page': page, 'limit': limit});
    }
    return _ok(const []);
  });
}

Future<SessionController> _session(_LedgerServer server) async {
  FlutterSecureStorage.setMockInitialValues({
    'jx_access_token': _jwt(),
    'jx_refresh_token': 'r',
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

Future<void> _pumpSheet(
  WidgetTester tester,
  _LedgerServer server, {
  Size size = const Size(375, 667),
  double scale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final session = await _session(server);
  addTearDown(session.dispose);

  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.light(),
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: Scaffold(
          body: ProductDetailSheet(
            row: const {
              'id': 'prod-1',
              'name': 'Orgain Creatine',
              'sellingPricePesewas': 25000,
              'costPricePesewas': 18000,
              'reorderPoint': 5,
            },
            session: session,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder get _tiles => find.textContaining('→');

void main() {
  testWidgets('first page is 20 of 45 and load more walks the rest', (
    tester,
  ) async {
    final server = _LedgerServer(total: 45);
    await _pumpSheet(tester, server);

    expect(find.text('STOCK LEDGER'), findsOneWidget);
    expect(find.text('20 of 45'), findsOneWidget);
    expect(_tiles, findsNWidgets(20));
    expect(find.text('Load older movements'), findsOneWidget);
    expect(server.pages, [1]);
    expect(server.limits, [20]);

    await tester.ensureVisible(find.text('Load older movements'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load older movements'));
    await tester.pumpAndSettle();

    expect(find.text('40 of 45'), findsOneWidget);
    expect(_tiles, findsNWidgets(40));
    expect(find.text('Load older movements'), findsOneWidget);
    expect(server.pages, [1, 2]);

    await tester.ensureVisible(find.text('Load older movements'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load older movements'));
    await tester.pumpAndSettle();

    expect(find.text('45 of 45'), findsOneWidget);
    expect(_tiles, findsNWidgets(45));
    expect(find.text('Load older movements'), findsNothing);
    expect(find.text('All 45 movements loaded'), findsOneWidget);
    expect(server.pages, [1, 2, 3]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed page keeps loaded rows and offers a retry', (
    tester,
  ) async {
    final server = _LedgerServer(total: 45)..failPage2 = true;
    await _pumpSheet(tester, server);

    await tester.ensureVisible(find.text('Load older movements'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load older movements'));
    await tester.pumpAndSettle();

    // Nothing loaded is thrown away; the failure is explained in place.
    expect(_tiles, findsNWidgets(20));
    expect(find.text('20 of 45'), findsOneWidget);
    expect(find.text('Retry older movements'), findsOneWidget);
    expect(
      find.textContaining('Older movements could not be loaded'),
      findsOneWidget,
    );
    expect(server.pages, [1, 2]);

    server.failPage2 = false;
    await tester.ensureVisible(find.text('Retry older movements'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry older movements'));
    await tester.pumpAndSettle();

    expect(_tiles, findsNWidgets(40));
    expect(find.text('40 of 45'), findsOneWidget);
    expect(find.text('Retry older movements'), findsNothing);
    expect(find.text('Load older movements'), findsOneWidget);
    expect(server.pages, [1, 2, 2]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short ledger has no load-more footer', (tester) async {
    final server = _LedgerServer(total: 3);
    await _pumpSheet(tester, server);

    expect(find.text('3 of 3'), findsOneWidget);
    expect(_tiles, findsNWidgets(3));
    expect(find.text('Load older movements'), findsNothing);
    expect(find.textContaining('movements loaded'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('paginated ledger fits a small phone at 1.3x text scale', (
    tester,
  ) async {
    final server = _LedgerServer(total: 25);
    await _pumpSheet(tester, server, size: const Size(320, 568), scale: 1.3);

    await tester.ensureVisible(find.text('Load older movements'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load older movements'));
    await tester.pumpAndSettle();

    expect(find.text('25 of 25'), findsOneWidget);
    expect(find.text('All 25 movements loaded'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
