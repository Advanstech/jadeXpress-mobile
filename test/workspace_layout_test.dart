import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/alerts/alerts_page.dart';
import 'package:jadexpress_mobile/features/finance/finance_workspace.dart';
import 'package:material_ui/material_ui.dart';

const _storeId = '11111111-1111-4111-8111-111111111111';

const _kpis = {
  'today': {'revenuePesewas': 842650, 'saleCount': 27},
  'month': {'revenuePesewas': 18426500, 'netProfitPesewas': 3920400},
  'inventory': {
    'stockHealthIndex': 92,
    'lowStockProducts': 6,
    'lowStockItems': 6,
    'totalProducts': 684,
  },
  'finance': {
    'accountsPayablePesewas': 1284000,
    'overduePayablesCount': 12,
    'paymentRequestsPending': 3,
  },
};

const _pl = {
  'revenuePesewas': 18426500,
  'grossProfitPesewas': 6240800,
  'netProfitPesewas': 3920400,
  'grossMargin': 33.9,
  'taxCollectedPesewas': 812400,
  'incomePesewas': 18426500,
  'expensePesewas': 14506100,
};

String _envelope(Object? data) =>
    jsonEncode({'success': true, 'data': data, 'timestamp': '2026-12-04'});

http.Client _mockClient() {
  return MockClient((request) async {
    final path = request.url.path.replaceFirst(RegExp(r'^/api/v1/?'), '');
    final body = switch (path) {
      'dashboard/kpis' => _envelope(_kpis),
      'accounting/pl' => _envelope(_pl),
      'accounting/ledger' => _envelope({'data': const <dynamic>[]}),
      'dashboard/live-feed' => _envelope(const <dynamic>[]),
      _ => _envelope(const <dynamic>[]),
    };
    return http.Response(
      body,
      200,
      headers: {'content-type': 'application/json'},
    );
  });
}

Future<SessionController> _session() async {
  FlutterSecureStorage.setMockInitialValues({
    'jx_access_token': 'token',
    'jx_refresh_token': 'refresh',
    'jx_staff': jsonEncode({
      'id': 's1',
      'firstName': 'Hannah',
      'lastName': 'Aseidu',
      'role': 'manager',
      'storeId': _storeId,
    }),
    'jx_active_store_id': _storeId,
  });
  final session = SessionController(httpClient: _mockClient());
  await session.bootstrap();
  return session;
}

/// Pumps a full page on a phone-sized board and walks it top to bottom.
/// Every card is built as it scrolls in, which is when a too-small constraint
/// shows up as "A RenderFlex overflowed…".
Future<void> _sweep(
  WidgetTester tester,
  Size size,
  double scale,
  Widget Function(SessionController) page,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final session = await _session();
  addTearDown(session.dispose);

  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.light(),
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: page(session),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }

  final scrollable = find.byType(Scrollable);
  for (var stop = 0; stop < 8 && scrollable.evaluate().isNotEmpty; stop++) {
    expect(
      tester.takeException(),
      isNull,
      reason: 'page threw while laying out at scroll stop $stop',
    );
    await tester.drag(
      scrollable.first,
      const Offset(0, -380),
      warnIfMissed: false,
    );
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }
  expect(tester.takeException(), isNull);
}

void main() {
  for (final size in const [Size(320, 568), Size(360, 640), Size(412, 915)]) {
    for (final scale in const [1.0, 1.3]) {
      final label = '${size.width.toInt()}x${size.height.toInt()} @${scale}x';

      testWidgets('alerts page fits $label', (tester) async {
        await _sweep(
          tester,
          size,
          scale,
          (session) => AlertsPage(session: session),
        );
      });

      testWidgets('finance workspace fits $label', (tester) async {
        await _sweep(
          tester,
          size,
          scale,
          (session) => FinanceWorkspace(session: session),
        );
      });
    }
  }
}
