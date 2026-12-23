import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/reports/daily_sales_report_page.dart';
import 'package:jadexpress_mobile/features/reports/profit_loss_report_page.dart';
import 'package:jadexpress_mobile/features/reports/report_hub_page.dart';
import 'package:material_ui/material_ui.dart';

const _storeId = '11111111-1111-4111-8111-111111111111';

const _branches = [
  {
    'id': _storeId,
    'code': 'DZW',
    'name': 'Dzorwulu Branch',
    'status': 'active',
  },
  {
    'id': '22222222-2222-4222-8222-222222222222',
    'code': 'ISR',
    'name': 'Israel Park (Accra)',
    'status': 'active',
  },
];

const _summary = {
  'totalRevenuePesewas': 1250000,
  'totalSales': 18,
  'avgOrderValuePesewas': 69444,
  'totalDiscountsPesewas': 4500,
};

const _byDay = [
  {'date': '2026-12-17', 'revenue': 650000, 'count': 10, 'avgOrder': 65000},
  {'date': '2026-12-18', 'revenue': 600000, 'count': 8, 'avgOrder': 75000},
];

String _envelope(Object? data) =>
    jsonEncode({'success': true, 'data': data, 'timestamp': '2026-12-23'});

http.Client _mockClient() {
  return MockClient((request) async {
    final path = request.url.path.replaceFirst(RegExp(r'^/api/v1/?'), '');
    final body = switch (path) {
      'reporting/summary' => _envelope(_summary),
      'reporting/by-day' => _envelope(_byDay),
      'branches' => _envelope(_branches),
      _ => _envelope(const <dynamic>[]),
    };
    return http.Response(
      body,
      200,
      headers: {'content-type': 'application/json'},
    );
  });
}

Future<SessionController> _session(String role) async {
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
  final session = SessionController(httpClient: _mockClient());
  await session.bootstrap();
  return session;
}

Future<void> _pumpHub(
  WidgetTester tester, {
  required String role,
  Size size = const Size(390, 844),
  double scale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final session = await _session(role);
  addTearDown(session.dispose);

  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.light(),
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: ReportHubPage(session: session),
      ),
    ),
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  testWidgets('floor staff are stopped at the report centre gate', (
    tester,
  ) async {
    await _pumpHub(tester, role: 'cashier');

    expect(find.text('Management access required'), findsOneWidget);
    expect(find.text('Sales & performance'), findsNothing);
  });

  testWidgets('hub lists every report group for a manager', (tester) async {
    await _pumpHub(tester, role: 'manager');

    expect(find.textContaining('REPORT CENTRE'), findsOneWidget);
    expect(tester.takeException(), isNull);

    for (final label in const [
      'Sales & revenue',
      'Stock & supply',
      'Finance',
      'Operations',
    ]) {
      await tester.scrollUntilVisible(
        find.text(label),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(label), findsOneWidget, reason: 'missing "$label"');
    }
    await tester.scrollUntilVisible(
      find.text('Branch network'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Sales & performance'), findsOneWidget);
    expect(find.text('End of day'), findsOneWidget);
  });

  testWidgets('profit & loss is locked for supervisors, open for managers', (
    tester,
  ) async {
    await _pumpHub(tester, role: 'supervisor');
    await tester.scrollUntilVisible(
      find.text('Profit & loss'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Managers and owners only'), findsOneWidget);
    await tester.ensureVisible(find.text('Profit & loss'));
    await tester.pump();
    await tester.tap(find.text('Profit & loss'));
    await tester.pumpAndSettle();
    expect(find.byType(ReportHubPage), findsOneWidget);
    expect(find.byType(ProfitLossReportPage), findsNothing);

    await _pumpHub(tester, role: 'manager');
    await tester.scrollUntilVisible(
      find.text('Profit & loss'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Managers and owners only'), findsNothing);
    await tester.ensureVisible(find.text('Profit & loss'));
    await tester.pump();
    await tester.tap(find.text('Profit & loss'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ProfitLossReportPage), findsOneWidget);
  });

  testWidgets('a report opens with the hub period already applied', (
    tester,
  ) async {
    await _pumpHub(tester, role: 'manager');
    await tester.scrollUntilVisible(
      find.text('Daily sales'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Daily sales'));
    await tester.pump();
    await tester.tap(find.text('Daily sales'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(DailySalesReportPage), findsOneWidget);
  });

  testWidgets('hub survives a small phone and a large system font', (
    tester,
  ) async {
    await _pumpHub(
      tester,
      role: 'manager',
      size: const Size(360, 640),
      scale: 1.3,
    );
    for (var i = 0; i < 8; i++) {
      expect(tester.takeException(), isNull);
      await tester.drag(
        find.byType(Scrollable).first,
        const Offset(0, -320),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(tester.takeException(), isNull);
  });
}
