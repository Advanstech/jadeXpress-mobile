import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/management/management_workspace.dart';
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

/// The live table held the 10 org-wide defaults five times over (the seed's
/// `ON CONFLICT DO NOTHING` had no unique index to hit); the picker listed
/// every name five times.
final _duplicatedCategories = [
  for (var copy = 0; copy < 5; copy++) ...[
    {'id': 'reg-$copy', 'name': 'Regulatory & Fees'},
    {'id': 'rent-$copy', 'name': 'Rent & Premises'},
  ],
  {'id': 'util-0', 'name': 'Utilities'},
];

MockClient _client() => MockClient((request) async {
  final path = request.url.path.replaceFirst(RegExp(r'^/api/v1/?'), '');
  if (path == 'expenses/categories') return _ok(_duplicatedCategories);
  return _ok(const []);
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

ModuleSpec _expenseSpec() => ModuleSpec(
  title: 'Expenses',
  singular: 'expense',
  endpoint: 'expenses',
  icon: Icons.receipt_long_outlined,
  canDelete: false,
  titleOf: (row) => '${row['description'] ?? 'Expense'}',
  subtitleOf: (row) => '${row['vendor'] ?? 'No vendor'}',
  fields: const [
    FieldSpec('description', 'Description'),
    FieldSpec(
      'categoryId',
      'Expense category',
      optionsEndpoint: 'expenses/categories',
    ),
    FieldSpec('amountPesewas', 'Amount (GH₵)', money: true),
  ],
);

void main() {
  test('dedupeOptions keeps the first option per label', () {
    final options = [
      for (var i = 0; i < 5; i++) SelectOption('id-$i', 'Regulatory & Fees'),
      const SelectOption('u', 'Utilities'),
      const SelectOption('r', 'rent & premises'),
    ];
    final out = dedupeOptions(options);
    expect(out.map((o) => o.value).toList(), ['id-0', 'u', 'r']);
  });

  test('dedupeOptions ignores surrounding whitespace and case on labels', () {
    final out = dedupeOptions(const [
      SelectOption('a', ' Transport '),
      SelectOption('b', 'transport'),
      SelectOption('c', 'Insurance'),
    ]);
    expect(out.map((o) => o.value).toList(), ['a', 'c']);
  });

  testWidgets('expense form shows each category once', (tester) async {
    // 480px wide: the Ahem test font draws each glyph ~16px wide, so the
    // 18-char label would overflow a 375px field for reasons no real font has.
    tester.view.physicalSize = const Size(480, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final session = await _session();
    addTearDown(session.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: JadeTheme.light(),
        home: Scaffold(
          body: RecordEditor(session: session, spec: _expenseSpec()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Inspect the items the picker actually holds rather than opening the
    // overlay: the Ahem test font is ~16px per glyph, so a long label would
    // overflow the menu at 375px for reasons no real font has.
    final dropdown = tester.widget<DropdownButton<String>>(
      find.byType(DropdownButton<String>),
    );
    expect(dropdown.items!.map((item) => (item.child as Text).data).toList(), [
      'Regulatory & Fees',
      'Rent & Premises',
      'Utilities',
    ]);
    expect(tester.takeException(), isNull);
  });
}
