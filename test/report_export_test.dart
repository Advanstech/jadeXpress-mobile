import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/features/reports/report_export.dart';

ReportDocument _sample() {
  const longTitle =
      'A very long table title that must be truncated to thirty one';
  return ReportDocument(
    title: 'Profit & loss report',
    subtitle: 'Revenue, margins, tax and cash flow',
    periodLabel: 'Last 7 days',
    scopeLabel: 'Dzorwulu Branch',
    generatedAt: DateTime(2026, 12, 23, 9, 5),
    kpis: const [
      ReportKpi(
        label: 'Revenue',
        cell: ReportCell.money(125000),
        caption: 'POS sales',
      ),
      ReportKpi(
        label: 'Net profit',
        cell: ReportCell.money(-4500, tone: ReportTone.danger),
        caption: 'loss in the window',
      ),
      ReportKpi(
        label: 'Discounts',
        cell: ReportCell.money(500, tone: ReportTone.warning),
        caption: 'promotions',
      ),
    ],
    tables: [
      const ReportTable(
        title: 'Profit & loss statement',
        description: 'Revenue through to net profit.',
        headers: ['Line item', 'Amount (GH₵)', '% of revenue'],
        rows: [
          [
            ReportCell.text('Revenue'),
            ReportCell.money(125000),
            ReportCell.percent(1),
          ],
          [
            ReportCell.text('Markup share', tone: ReportTone.gold),
            ReportCell.money(100),
            ReportCell.percent(0.01),
          ],
          [
            ReportCell.text('=SUM(A1)'),
            ReportCell.money(0),
            ReportCell.percent(0),
          ],
          [
            ReportCell.text('-discount'),
            ReportCell.money(0),
            ReportCell.percent(0),
          ],
        ],
        totals: [
          ReportCell.text('Net profit'),
          ReportCell.money(87500, tone: ReportTone.positive),
          ReportCell.percent(0.7),
        ],
      ),
      ReportTable(
        title: longTitle,
        headers: const ['Date', 'Count'],
        rows: [
          [ReportCell.date('2026-12-01'), const ReportCell.integer(3)],
        ],
      ),
    ],
    notes: const ['Revenue is POS sales only.'],
  );
}

void main() {
  group('ReportDocument.toCsv', () {
    test('writes a BOM, header block, plain numbers and totals', () {
      final csv = _sample().toCsv();
      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv, contains('Profit & loss report'));
      expect(csv, contains('Period,Last 7 days'));
      expect(csv, contains('Scope,Dzorwulu Branch'));
      expect(csv, contains('Currency,Ghana Cedi (GH₵)'));
      // Money and percentages stay plain numeric so spreadsheets can sum them.
      expect(csv, contains('Revenue,1250.00,POS sales'));
      expect(csv, contains('Net profit,-45.00,loss in the window'));
      expect(csv, contains('Line item,Amount (GH₵),% of revenue'));
      expect(csv, contains('Revenue,1250.00,100.0%'));
      expect(csv, contains('Net profit,875.00,70.0%'));
    });

    test('neutralises free text that would evaluate as a formula', () {
      final csv = _sample().toCsv();
      expect(csv, contains("'=SUM(A1),0.00,0.0%"));
      expect(csv, contains("'-discount,0.00,0.0%"));
    });
  });

  group('ReportDocument.toXlsx', () {
    test('builds a colour-coded multi-sheet workbook', () {
      final bytes = _sample().toXlsx();
      expect(bytes.length, greaterThan(100));
      expect(bytes[0], 0x50); // 'P'
      expect(bytes[1], 0x4B); // 'K'

      final archive = ZipDecoder().decodeBytes(bytes);
      String part(String name) {
        final file = archive.findFile(name);
        expect(file, isNotNull, reason: 'missing workbook part $name');
        return utf8.decode(file!.content);
      }

      for (final requiredPart in const [
        '[Content_Types].xml',
        '_rels/.rels',
        'docProps/core.xml',
        'docProps/app.xml',
        'xl/workbook.xml',
        'xl/_rels/workbook.xml.rels',
        'xl/styles.xml',
        'xl/worksheets/sheet1.xml',
        'xl/worksheets/sheet2.xml',
        'xl/worksheets/sheet3.xml',
      ]) {
        part(requiredPart);
      }

      final workbook = part('xl/workbook.xml');
      expect(workbook, contains('<sheet name="Summary" sheetId="1"'));
      expect(
        workbook,
        contains('<sheet name="Profit &amp; loss statement" sheetId="2"'),
      );
      const longTitle =
          'A very long table title that must be truncated to thirty one';
      final truncated = longTitle.substring(0, 31).trim();
      expect(workbook, contains('name="$truncated"'));

      final styles = part('xl/styles.xml');
      // Custom currency / integer / decimal / percent formats.
      expect(styles, contains('<numFmt numFmtId="164"'));
      expect(styles, contains('GH₵'));
      expect(styles, contains('<numFmt numFmtId="167" formatCode="0.0%"'));
      // Branded palette: jade header, deep jade title, gold totals, wash
      // stripes and semantic tone colours.
      for (final argb in const [
        'FF0E6B4F', // jade — headers, positive values
        'FF084C3A', // deep jade — title bands
        'FFF4E9CE', // gold soft — totals row
        'FFE3F3EC', // jade soft — section bands
        'FFF0F8F4', // jade wash — alternating body rows
        'FFB83A3A', // danger tone
        'FF9A650D', // warning tone
        'FF8A6A1F', // gold text tone
      ]) {
        expect(styles, contains(argb), reason: 'missing colour $argb');
      }

      final summary = part('xl/worksheets/sheet1.xml');
      expect(summary, contains('<mergeCell ref="A1:D1"/>'));
      expect(summary, contains('Profit &amp; loss report'));
      expect(summary, contains('REVENUE'));
      expect(summary, contains('NET PROFIT'));
      expect(summary, contains('Report contents'));
      expect(summary, contains('Revenue is POS sales only.'));

      final statement = part('xl/worksheets/sheet2.xml');
      expect(statement, contains('<mergeCell ref="A1:C1"/>'));
      expect(statement, contains('Profit &amp; loss statement'));
      expect(statement, contains('Line item'));
      expect(statement, contains('=SUM(A1)'));
      expect(statement, contains('Net profit'));
      // Percentages and money are stored as real numeric cells.
      expect(statement, contains('t="inlineStr"'));
      expect(statement, contains('<v>'));
    });
  });

  group('ReportExporter', () {
    test('slugifies titles and stamps file names', () {
      final doc = _sample();
      expect(
        ReportExporter.fileName(doc, 'xlsx'),
        'jadexpress_profit_loss_report_20261223-0905.xlsx',
      );
      expect(
        ReportExporter.fileName(doc, 'csv'),
        'jadexpress_profit_loss_report_20261223-0905.csv',
      );
      expect(
        ReportExporter.slug('  Sales & Performance!!  '),
        'sales_performance',
      );
      expect(ReportExporter.slug('---'), 'report');
    });

    test('bytesFor picks the matching format', () {
      final doc = _sample();
      final xlsx = ReportExporter.bytesFor(doc, ReportExportFormat.xlsx);
      final csv = ReportExporter.bytesFor(doc, ReportExportFormat.csv);
      expect(xlsx[0], 0x50);
      expect(xlsx[1], 0x4B);
      expect(utf8.decode(csv.sublist(3)), startsWith('Profit & loss report'));
    });

    test('summaryText carries headline figures and notes', () {
      final text = _sample().summaryText();
      expect(text, contains('JadeXpress · Profit & loss report'));
      expect(text, contains('Last 7 days · Dzorwulu Branch'));
      expect(text, contains('• Revenue: GH₵1,250.00 (POS sales)'));
      expect(text, contains('• Net profit: -GH₵45.00 (loss in the window)'));
      expect(text, contains('• Revenue is POS sales only.'));
    });
  });
}
