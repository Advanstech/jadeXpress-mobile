import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/reports/reports_page.dart';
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

MockClient _client() => MockClient((request) async {
  final path = request.url.path.replaceFirst(RegExp(r'^/api/v1/?'), '');
  switch (path) {
    case 'reporting/summary':
      return _ok({
        'totalRevenuePesewas': 1000000,
        'totalSales': 6,
        'avgOrderValuePesewas': 166667,
        'totalDiscountsPesewas': 0,
      });
    case 'reporting/by-tender':
      // Mirrors what the API now returns: real tender components, gateway
      // cards split into Visa / Mastercard.
      return _ok([
        {'type': 'cash', 'revenue': 600000, 'count': 3},
        {'type': 'momo', 'revenue': 250000, 'count': 2},
        {'type': 'visa', 'revenue': 150000, 'count': 1},
      ]);
    default:
      return _ok(const []);
  }
});

Future<SessionController> _session() async {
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
  final session = SessionController(httpClient: _client());
  await session.bootstrap();
  return session;
}

void main() {
  testWidgets('tender mix shows every tender and is interactive', (
    tester,
  ) async {
    // Tall surface so the whole analytics ListView builds in one pump; wide
    // enough for the Ahem test font's ~16px glyphs on the detail readout.
    tester.view.physicalSize = const Size(520, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final session = await _session();
    addTearDown(session.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: JadeTheme.light(),
        home: ReportsPage(session: session),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cash 60%'), findsOneWidget);
    expect(find.text('MoMo 25%'), findsOneWidget);
    expect(find.text('Visa 15%'), findsOneWidget);
    expect(find.text('GH₵10K'), findsOneWidget);
    expect(find.text('TOTAL'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('donut-legend-Visa')));
    await tester.pumpAndSettle();

    expect(find.text('VISA'), findsOneWidget);
    expect(find.text('GH₵1.5K'), findsOneWidget);
    expect(
      find.textContaining('GH₵1,500.00 · 1 payment · 15%'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('donut-legend-Visa')));
    await tester.pumpAndSettle();

    expect(find.text('TOTAL'), findsOneWidget);
    expect(find.text('GH₵10K'), findsOneWidget);
    expect(find.byKey(const ValueKey('donut-readout')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
