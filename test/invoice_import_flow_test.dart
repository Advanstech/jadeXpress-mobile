import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/management/invoice_import_page.dart';
import 'package:material_ui/material_ui.dart';

class _FakePicker extends ImagePicker {
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async => XFile.fromData(
    // A real 1x1 PNG, so Image.memory can decode the preview.
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
    ),
    name: 'invoice.png',
  );
}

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'photo → OCR → review → books the invoice and receives the stock',
    (tester) async {
      final calls = <String>[];
      final bodies = <String, Map<String, dynamic>>{};
      FlutterSecureStorage.setMockInitialValues({
        'jx_access_token': _jwt(),
        'jx_refresh_token': 'r',
        'jx_staff': jsonEncode({
          'id': 'staff-1',
          'firstName': 'Hannah',
          'lastName': 'O',
          'role': 'manager',
          'storeId': '11111111-1111-1111-1111-111111111111',
        }),
      });
      final session = SessionController(
        httpClient: MockClient((request) async {
          final path = request.url.path.split('/api/v1/').last;
          final key = '${request.method} $path';
          calls.add(key);
          if (request.body.isNotEmpty) {
            bodies[key] = jsonDecode(request.body) as Map<String, dynamic>;
          }
          return switch (key) {
            'POST ai/ocr' => _ok({
              'extractedData': {
                'vendor': 'BEAUTY JUNCTION',
                'invoiceNumber': 'INV-9',
                'date': '2026-12-01',
                'total': 456000,
                'lineItems': [
                  {
                    'description': 'Olay Collagen Lotion',
                    'quantity': 24,
                    'unitCost': 16500,
                  },
                  {
                    'description': 'Brand New Serum',
                    'quantity': 6,
                    'unitCost': 10000,
                  },
                ],
              },
            }),
            'GET suppliers' => _ok({
              'data': [
                {'id': 'sup-1', 'name': 'Beauty Junction Wholesale'},
              ],
            }),
            'GET inventory/products' => _ok({
              'data': [
                {
                  'id': 'prod-1',
                  'name': 'Olay Collagen Peptide Firming Body Lotion (502ml)',
                  'sellingPricePesewas': 24000,
                  'costPricePesewas': 16500,
                },
              ],
              'meta': {'totalPages': 1},
            }),
            // AI matcher down: the local matcher must still link prod-1.
            'POST ai/match-products' => http.Response('{}', 503),
            'GET suppliers/invoices/check' => _ok({'exists': false}),
            'POST inventory/products' => _ok({
              'id': 'prod-new',
              'name': 'Brand New Serum',
            }),
            'POST uploads/image' => _ok({'url': 'https://cdn.test/inv.jpg'}),
            'POST suppliers/purchase-orders' => _ok({
              'id': '22222222-2222-2222-2222-222222222222',
              'poNumber': 'PO-0042',
              'items': [
                {'id': 'pi-1', 'productId': 'prod-1', 'quantityOrdered': 24},
                {'id': 'pi-2', 'productId': 'prod-new', 'quantityOrdered': 6},
              ],
            }),
            'POST suppliers/purchase-orders/receive' => _ok({'ok': true}),
            _ => http.Response('{"message":"unexpected $key"}', 404),
          };
        }),
      );
      await session.bootstrap();

      await tester.pumpWidget(
        MaterialApp(
          theme: JadeTheme.light(),
          home: InvoiceImportPage(session: session, picker: _FakePicker()),
        ),
      );
      await tester.tap(find.text('Choose from photos'));
      await tester.pumpAndSettle();

      // Review: supplier fuzzy-matched, one line linked, one new.
      expect(find.text('Check what was read'), findsOneWidget);
      expect(find.text('Beauty Junction Wholesale'), findsOneWidget);
      expect(find.text('2 lines · 1 matched · 1 new'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('New product'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('New product'), findsOneWidget);

      await tester.tap(find.text('Record invoice'));
      await tester.pumpAndSettle();

      expect(find.text('Invoice booked & stock received'), findsOneWidget);
      expect(
        calls,
        isNot(contains('POST suppliers')),
        reason: 'the matched supplier is reused, not re-created',
      );
      expect(
        calls.where((c) => c == 'POST inventory/products'),
        hasLength(1),
        reason: 'only the unmatched line creates a product',
      );
      expect(
        calls,
        isNot(contains('PUT inventory/products/prod-1')),
        reason: 'shelf price and cost unchanged — no silent re-price',
      );

      final po = bodies['POST suppliers/purchase-orders']!;
      expect(po['supplierId'], 'sup-1');
      expect(po['invoiceNumber'], 'INV-9');
      expect(po['invoiceDate'], '2026-12-01');
      expect(po['invoiceImageUrl'], 'https://cdn.test/inv.jpg');
      expect(po['ocrExtracted'], isTrue);
      expect(po['items'], [
        {
          'productId': 'prod-1',
          'quantityOrdered': 24,
          'unitCostPesewas': 16500,
          'isNew': false,
        },
        {
          'productId': 'prod-new',
          'quantityOrdered': 6,
          'unitCostPesewas': 10000,
          'isNew': true,
        },
      ]);
      final created = bodies['POST inventory/products']!;
      expect(created['sellingPricePesewas'], 14000, reason: '40% markup');
      expect(created['primarySupplierId'], 'sup-1');

      final receive = bodies['POST suppliers/purchase-orders/receive']!;
      expect(receive['items'], [
        {'purchaseItemId': 'pi-1', 'quantityReceived': 24},
        {'purchaseItemId': 'pi-2', 'quantityReceived': 6},
      ]);
    },
  );
}
