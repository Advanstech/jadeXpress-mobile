import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/features/management/invoice_import_logic.dart';

void main() {
  group('parseOcr', () {
    test('reads the wrapped OCR payload in pesewas', () {
      final parsed = InvoiceImportLogic.parseOcr({
        'extractedData': {
          'vendor': 'BEAUTY JUNCTION WHOLESALE',
          'invoiceNumber': ' INV-204 ',
          'date': '2026-11-30',
          'total': 542400,
          'lineItems': [
            {
              'description': 'olay collagen lotion 502ml',
              'quantity': 24,
              'unitCost': 16500,
              'total': 396000,
              'batchNo': 'B77',
            },
            {'description': '', 'quantity': 1},
          ],
        },
      })!;

      expect(parsed.vendor, 'Beauty Junction Wholesale');
      expect(parsed.invoiceNumber, 'INV-204');
      expect(parsed.date, DateTime(2026, 11, 30));
      expect(parsed.totalPesewas, 542400);
      expect(parsed.lines, hasLength(1), reason: 'blank lines are dropped');
      final line = parsed.lines.single;
      expect(line.quantity, 24);
      expect(line.unitCostPesewas, 16500);
      expect(line.sellingPricePesewas, 23100, reason: '40% default markup');
      expect(line.batchNumber, 'B77');
      expect(line.isNew, isTrue);
    });

    test('derives the unit cost when only a line total is printed', () {
      final line = InvoiceImportLogic.parseOcr({
        'lineItems': [
          {'description': 'Gloves', 'quantity': '4', 'total': '2,000'},
        ],
      })!.lines.single;
      expect(line.unitCostPesewas, 500);
    });

    test('nothing readable is null, not an empty invoice', () {
      expect(InvoiceImportLogic.parseOcr({'extractedData': {}}), isNull);
      expect(InvoiceImportLogic.parseOcr('garbage'), isNull);
    });
  });

  group('matchSupplier', () {
    final suppliers = [
      {'id': 's1', 'name': 'Beauty Junction Wholesale'},
      {'id': 's2', 'name': 'East Cantonments Pharmacy'},
    ];

    test('matches through spacing, case and partial names', () {
      expect(
        InvoiceImportLogic.matchSupplier('BEAUTY JUNCTION', suppliers)?['id'],
        's1',
      );
      expect(
        InvoiceImportLogic.matchSupplier(
          'East Cantonments Pharmacy Ltd',
          suppliers,
        )?['id'],
        's2',
      );
    });

    test('an unrelated vendor is a new supplier', () {
      expect(InvoiceImportLogic.matchSupplier('Kasapreko', suppliers), isNull);
      expect(InvoiceImportLogic.matchSupplier('', suppliers), isNull);
    });
  });

  group('matchProduct', () {
    final catalogue = [
      {'id': 'p1', 'name': 'Olay Collagen Peptide Firming Body Lotion (502ml)'},
      {'id': 'p2', 'name': 'Olay Regenerist Cream', 'sku': 'OLA-REG-50'},
    ];

    test('needs every invoice word in the product name', () {
      expect(
        InvoiceImportLogic.matchProduct(
          'Olay Collagen Lotion',
          catalogue,
        )?['id'],
        'p1',
      );
      expect(
        InvoiceImportLogic.matchProduct('Olay Collagen Shampoo', catalogue),
        isNull,
      );
    });

    test('an exact SKU wins', () {
      expect(
        InvoiceImportLogic.matchProduct('OLA-REG-50', catalogue)?['id'],
        'p2',
      );
    });
  });

  test('new SKUs carry the name prefix and the line index', () {
    final sku = InvoiceImportLogic.newSku(
      'Olay Collagen 502ml',
      3,
      random: math.Random(1),
    );
    expect(sku, matches(RegExp(r'^OLAYCOLL-[0-9A-Z]{4}-[0-9A-Z]{4}-3$')));
  });
}
