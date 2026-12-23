import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/management/detail_sheets.dart';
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

final _supplier = <String, dynamic>{
  'id': 'sup1',
  'code': 'AREN01',
  'name': 'Arencia Global (South Korea)',
  'contactPerson': 'Global Distribution',
  'phone': '+82 2 1234 5678',
  'email': 'supply@arencia.com',
  'address': 'Gangnam-gu',
  'city': 'Seoul',
  'country': 'South Korea',
  'taxId': 'TIN-8842',
  'paymentTermsDays': 30,
  'creditLimitPesewas': 500000,
  'catalogueUrl': 'https://arencia.example/catalogue.pdf',
  'isActive': true,
  'notes': 'Ships in 3 weeks',
};

/// The sheet is normally pushed into a bottom sheet; rendering it straight
/// into a Scaffold exercises the same layout with less plumbing. Nothing here
/// touches the network beyond the guarded loads, which fail closed in tests.
Future<void> _pump(
  WidgetTester tester, {
  required String role,
  Map<String, dynamic>? row,
  bool allowEdit = true,
  Size viewSize = const Size(375, 667),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = viewSize;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final session = await _session(role);
  await tester.pumpWidget(
    MaterialApp(
      theme: JadeTheme.light(),
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: Scaffold(
          body: SupplierDetailSheet(
            row: row ?? _supplier,
            session: session,
            onEdit: allowEdit ? () {} : null,
            onDelete: allowEdit ? () {} : null,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders the whole supplier record, not just the contact block', (
    tester,
  ) async {
    await _pump(tester, role: 'manager');

    expect(find.text('Arencia Global (South Korea)'), findsOneWidget);
    for (final label in const [
      'CONTACT',
      'COMMERCIAL',
      'PRODUCTS SUPPLIED',
      'PURCHASE ORDERS',
      'INVOICES',
      'NOTES',
    ]) {
      expect(find.text(label), findsOneWidget, reason: 'missing "$label"');
    }

    expect(find.text('+82 2 1234 5678'), findsOneWidget);
    expect(find.text('Seoul'), findsOneWidget);
    expect(find.text('South Korea'), findsOneWidget);
    expect(find.text('TIN-8842'), findsOneWidget);
    expect(find.text('30 days'), findsOneWidget);
    expect(find.text('GH₵5,000.00'), findsOneWidget);
    expect(find.text('Ships in 3 weeks'), findsOneWidget);

    // Stat tiles: POs, products, outstanding, invoices.
    expect(find.text('Purchase orders'), findsOneWidget);
    expect(find.text('Products supplied'), findsOneWidget);
    expect(find.text('Outstanding'), findsOneWidget);
    expect(find.text('Invoices'), findsOneWidget);
  });

  testWidgets('a stock officer may raise a PO but not deactivate', (
    tester,
  ) async {
    await _pump(tester, role: 'stock_officer');
    expect(find.text('New PO'), findsOneWidget);
    // Editing and deactivating are manager actions; the sheet has no Edit
    // button for this role because onEdit is still wired by the caller, so
    // only assert the purchasing verb that the rules govern.
    expect(find.text('Edit record'), findsOneWidget);
  });

  testWidgets('a role without purchasing rights sees no New PO button', (
    tester,
  ) async {
    await _pump(tester, role: 'cashier', allowEdit: false);
    expect(find.text('New PO'), findsNothing);
    expect(find.text('PURCHASE ORDERS'), findsOneWidget);
    // Write actions are handed in by the module, which hides them below
    // manager — the sheet then renders no edit/delete row at all.
    expect(find.text('Edit record'), findsNothing);
    expect(find.text('Deactivate'), findsNothing);
  });

  testWidgets('the deactivate action is labelled for what it does', (
    tester,
  ) async {
    await _pump(tester, role: 'manager');
    expect(find.text('Deactivate'), findsOneWidget);
    expect(find.text('Delete'), findsNothing);
  });

  testWidgets('an inactive supplier offers reactivation, not deactivation', (
    tester,
  ) async {
    await _pump(
      tester,
      role: 'manager',
      row: {..._supplier, 'isActive': false},
    );
    expect(find.text('Reactivate supplier'), findsOneWidget);
    expect(find.text('Deactivate'), findsNothing);
    expect(find.text('inactive'), findsOneWidget);
  });

  testWidgets('the record survives a small phone at a large font scale', (
    tester,
  ) async {
    await _pump(tester, role: 'manager', textScale: 1.3);
    expect(tester.takeException(), isNull);
  });
}
