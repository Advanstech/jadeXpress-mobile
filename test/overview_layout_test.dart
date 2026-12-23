import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/core/ui.dart';
import 'package:jadexpress_mobile/features/overview/overview_page.dart';
import 'package:material_ui/material_ui.dart';

const _storeId = '11111111-1111-4111-8111-111111111111';

const _branches = [
  {
    'id': _storeId,
    'code': 'DZW',
    'name': 'Dzorwulu Branch',
    'status': 'active',
    'todaySalesRevenuePesewas': 0,
    'totalRetailValuePesewas': 110000000,
  },
  {
    'id': '22222222-2222-4222-8222-222222222222',
    'code': 'SWT',
    'name': 'Sowutuom',
    'status': 'coming_soon',
    'todaySalesRevenuePesewas': 0,
    'totalRetailValuePesewas': 0,
  },
  {
    'id': '33333333-3333-4333-8333-333333333333',
    'code': 'ISR',
    'name': 'Israel Park (Accra)',
    'status': 'active',
    'todaySalesRevenuePesewas': 4575000,
    'totalRetailValuePesewas': 110000000,
  },
];

const _kpis = {
  'today': {'revenuePesewas': 842650, 'saleCount': 27},
  'month': {'revenuePesewas': 18426500, 'netProfitPesewas': 3920400},
  'inventory': {
    'stockHealthIndex': 92,
    'lowStockProducts': 6,
    'totalProducts': 684,
  },
  'finance': {'accountsPayablePesewas': 1284000, 'overduePayablesCount': 2},
};

final _sparkline = [
  for (var i = 0; i < 14; i++)
    {
      'date': '2026-11-${(15 + i).toString().padLeft(2, '0')}',
      'revenue': 612400 + i * 18000,
      'count': 19 + i,
    },
];

const _liveFeed = [
  {
    'type': 'sale',
    'severity': 'info',
    'text': 'Card sale completed at the Dzorwulu till',
    'amountPesewas': 18600,
  },
  {
    'type': 'stock_alert',
    'severity': 'warning',
    'text': 'Vitamin C 1000mg is below its reorder level',
  },
];

String _envelope(Object? data) =>
    jsonEncode({'success': true, 'data': data, 'timestamp': '2026-12-04'});

http.Client _mockClient({List<Map<String, dynamic>> branches = const []}) {
  return MockClient((request) async {
    final path = request.url.path.replaceFirst(RegExp(r'^/api/v1/?'), '');
    final body = switch (path) {
      'dashboard/kpis' => _envelope(_kpis),
      'dashboard/sparkline' => _envelope(_sparkline),
      'dashboard/live-feed' => _envelope(_liveFeed),
      'branches' => _envelope(branches),
      _ => _envelope(const <dynamic>[]),
    };
    return http.Response(
      body,
      200,
      headers: {'content-type': 'application/json'},
    );
  });
}

Future<SessionController> _session({
  String role = 'manager',
  List<Map<String, dynamic>> branches = const [],
}) async {
  FlutterSecureStorage.setMockInitialValues({
    'jx_access_token': 'token',
    'jx_refresh_token': 'refresh',
    'jx_staff': jsonEncode({
      'id': 's1',
      'firstName': 'Hannah',
      'lastName': 'Aseidu',
      'role': role,
      'storeId': _storeId,
    }),
    'jx_active_store_id': _storeId,
  });
  final session = SessionController(
    httpClient: _mockClient(branches: branches),
  );
  await session.bootstrap();
  return session;
}

/// The dashboard mounts six parallel requests plus the bar-chart tweens, so it
/// is pumped a few beats rather than settled: `pumpAndSettle` would never
/// return on the (deliberately) looping loading sketch.
Future<void> _pumpOverview(
  WidgetTester tester,
  Size size,
  double scale, {
  String role = 'manager',
  List<Map<String, dynamic>> branches = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final session = await _session(role: role, branches: branches);
  addTearDown(session.dispose);

  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.light(),
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: Scaffold(
          body: OverviewPage(session: session, onOpenApprovals: () {}),
        ),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

/// Walks the whole board; every card is built as it scrolls into view, which is
/// exactly when a broken constraint composition throws.
Future<bool> _scrollThrough(WidgetTester tester) async {
  var sawMetricRow = false;
  for (var i = 0; i < 10; i++) {
    if (find.byType(JadeMetricRow).evaluate().isNotEmpty) sawMetricRow = true;
    expect(
      tester.takeException(),
      isNull,
      reason: 'the dashboard threw while laying out at scroll stop $i',
    );
    await tester.drag(
      find.byType(Scrollable).first,
      const Offset(0, -420),
      warnIfMissed: false,
    );
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }
  if (find.byType(JadeMetricRow).evaluate().isNotEmpty) sawMetricRow = true;
  expect(tester.takeException(), isNull);
  return sawMetricRow;
}

void main() {
  // The dashboard used to compose its metric pairs as
  // `IntrinsicHeight(Row([Card(MoneyText), Card(MoneyText)]))`. MoneyText
  // measures itself with a LayoutBuilder, which cannot answer an intrinsic
  // query, so the whole board came up `size: MISSING` and every later frame
  // threw "Cannot hit test a render box with no size". These pumps are the
  // regression gate for that crash at the app's real type ramp.
  for (final size in const [Size(320, 568), Size(360, 640), Size(412, 915)]) {
    for (final scale in const [1.0, 1.3]) {
      testWidgets(
        'dashboard lays out on ${size.width.toInt()}x${size.height.toInt()} '
        'at ${scale}x',
        (tester) async {
          await _pumpOverview(tester, size, scale);

          expect(tester.takeException(), isNull, reason: 'layout threw');
          expect(
            await _scrollThrough(tester),
            isTrue,
            reason: 'the Branch pulse pair never reached the screen',
          );
        },
      );
    }
  }

  // The network pulse card shows one aligned tile per branch: the label and
  // figure must never spill out of the card, wrap into ragged rows, or collide
  // with the header, even on a 320dp board with the OS at 1.3x.
  for (final size in const [Size(320, 568), Size(360, 640), Size(412, 915)]) {
    for (final scale in const [1.0, 1.3]) {
      testWidgets(
        'network pulse branches fit on ${size.width.toInt()}x${size.height.toInt()} '
        'at ${scale}x',
        (tester) async {
          await _pumpOverview(
            tester,
            size,
            scale,
            role: 'owner',
            branches: _branches,
          );

          for (var i = 0; i < 8; i++) {
            if (find.text('Network pulse').evaluate().isNotEmpty) break;
            await tester.drag(
              find.byType(Scrollable).first,
              const Offset(0, -220),
              warnIfMissed: false,
            );
            for (var frame = 0; frame < 3; frame++) {
              await tester.pump(const Duration(milliseconds: 80));
            }
          }

          expect(find.text('Network pulse'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'layout threw');
          expect(find.text('NETWORK SALES TODAY'), findsOneWidget);
          expect(find.text('Opening soon'), findsOneWidget);
          expect(
            find.byIcon(Icons.check_circle_rounded),
            findsOneWidget,
            reason: 'only the active branch carries the check',
          );

          final dzw = tester.getRect(find.text('DZW'));
          final swt = tester.getRect(find.text('SWT'));
          final isr = tester.getRect(find.text('ISR'));
          expect((dzw.top - swt.top).abs(), lessThan(1));
          expect((swt.top - isr.top).abs(), lessThan(1));
          expect(dzw.left, lessThan(swt.left));
          expect(swt.left, lessThan(isr.left));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
