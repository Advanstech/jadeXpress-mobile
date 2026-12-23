import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import 'xlsx_writer.dart';

/// The kind of value a [ReportCell] holds. Money values are always integer
/// pesewas, exactly like the API; the serializers convert to cedis.
enum ReportCellKind { text, money, integer, decimal, percent }

/// Semantic colouring shared by the on-screen preview and the Excel workbook.
enum ReportTone { neutral, positive, warning, danger, gold }

class ReportCell {
  const ReportCell.text(this.text, {this.tone = ReportTone.neutral})
    : kind = ReportCellKind.text,
      value = null;

  /// [value] in pesewas.
  const ReportCell.money(num this.value, {this.tone = ReportTone.neutral})
    : kind = ReportCellKind.money,
      text = null;

  const ReportCell.integer(num this.value, {this.tone = ReportTone.neutral})
    : kind = ReportCellKind.integer,
      text = null;

  const ReportCell.decimal(num this.value, {this.tone = ReportTone.neutral})
    : kind = ReportCellKind.decimal,
      text = null;

  /// [value] is a 0..1 fraction, rendered as a percentage.
  const ReportCell.percent(num this.value, {this.tone = ReportTone.neutral})
    : kind = ReportCellKind.percent,
      text = null;

  ReportCell.date(dynamic iso, {this.tone = ReportTone.neutral})
    : kind = ReportCellKind.text,
      value = null,
      text = dayLabel(iso);

  const ReportCell.blank()
    : kind = ReportCellKind.text,
      text = '',
      value = null,
      tone = ReportTone.neutral;

  final ReportCellKind kind;
  final String? text;
  final num? value;
  final ReportTone tone;

  /// Human-readable value for lists, summaries and on-screen previews.
  String get display {
    switch (kind) {
      case ReportCellKind.text:
        return text ?? '';
      case ReportCellKind.money:
        return money(value);
      case ReportCellKind.integer:
        return '${value?.round() ?? 0}';
      case ReportCellKind.decimal:
        return (value ?? 0).toDouble().toStringAsFixed(2);
      case ReportCellKind.percent:
        return '${((value ?? 0) * 100).toStringAsFixed(1)}%';
    }
  }

  /// Plain numeric form used in CSV cells: no currency symbol so spreadsheets
  /// can still sum the column. Percentages stay readable as `60.0%`.
  String get csvValue {
    switch (kind) {
      case ReportCellKind.text:
        return _guardFormula(text ?? '');
      case ReportCellKind.money:
        return ((value ?? 0) / 100).toDouble().toStringAsFixed(2);
      case ReportCellKind.integer:
        return '${value?.round() ?? 0}';
      case ReportCellKind.decimal:
        return (value ?? 0).toDouble().toStringAsFixed(2);
      case ReportCellKind.percent:
        return '${((value ?? 0) * 100).toStringAsFixed(1)}%';
    }
  }

  XlsxCell toXlsx({required XlsxVisual visual, bool wrap = false}) {
    final xlsxTone = switch (tone) {
      ReportTone.neutral => XlsxTone.neutral,
      ReportTone.positive => XlsxTone.positive,
      ReportTone.warning => XlsxTone.warning,
      ReportTone.danger => XlsxTone.danger,
      ReportTone.gold => XlsxTone.gold,
    };
    return switch (kind) {
      ReportCellKind.text => XlsxCell.text(
        text ?? '',
        visual: visual,
        tone: xlsxTone,
        wrap: wrap,
      ),
      ReportCellKind.money => XlsxCell.number(
        (value ?? 0) / 100,
        kind: XlsxKind.money,
        visual: visual,
        tone: xlsxTone,
      ),
      ReportCellKind.integer => XlsxCell.number(
        (value ?? 0).round(),
        kind: XlsxKind.integer,
        visual: visual,
        tone: xlsxTone,
      ),
      ReportCellKind.decimal => XlsxCell.number(
        value ?? 0,
        kind: XlsxKind.decimal,
        visual: visual,
        tone: xlsxTone,
      ),
      ReportCellKind.percent => XlsxCell.number(
        value ?? 0,
        kind: XlsxKind.percent,
        visual: visual,
        tone: xlsxTone,
      ),
    };
  }
}

class ReportKpi {
  const ReportKpi({required this.label, required this.cell, this.caption});

  final String label;
  final ReportCell cell;
  final String? caption;
}

class ReportTable {
  const ReportTable({
    required this.title,
    this.description,
    required this.headers,
    required this.rows,
    this.totals,
  });

  final String title;
  final String? description;
  final List<String> headers;
  final List<List<ReportCell>> rows;

  /// Optional totals row, aligned with [headers].
  final List<ReportCell>? totals;
}

/// One exportable report: headline figures, one or more tables and reading
/// notes. It knows how to serialize itself to a branded `.xlsx` workbook, a
/// spreadsheet-safe CSV and a short shareable summary.
class ReportDocument {
  const ReportDocument({
    required this.title,
    this.subtitle,
    required this.periodLabel,
    required this.scopeLabel,
    required this.generatedAt,
    this.kpis = const [],
    this.tables = const [],
    this.notes = const [],
  });

  final String title;
  final String? subtitle;
  final String periodLabel;
  final String scopeLabel;
  final DateTime generatedAt;
  final List<ReportKpi> kpis;
  final List<ReportTable> tables;
  final List<String> notes;

  String get generatedLabel => dateTimeLabel(generatedAt.toIso8601String());

  // ── CSV ────────────────────────────────────────────────────────────────────

  String toCsv() {
    final lines = <List<String>>[];

    void addRow(List<String> row) => lines.add(row);

    addRow([title]);
    if (subtitle != null && subtitle!.trim().isNotEmpty) {
      addRow([subtitle!]);
    }
    addRow(['Period', periodLabel]);
    addRow(['Scope', scopeLabel]);
    addRow(['Generated', generatedLabel]);
    addRow(['Currency', 'Ghana Cedi (GH₵)']);

    if (kpis.isNotEmpty) {
      addRow(const []);
      addRow(['KEY FIGURES']);
      addRow(['Metric', 'Value', 'Note']);
      for (final kpi in kpis) {
        addRow([kpi.label, kpi.cell.csvValue, kpi.caption ?? '']);
      }
    }

    for (final table in tables) {
      addRow(const []);
      addRow([table.title]);
      if (table.description != null && table.description!.trim().isNotEmpty) {
        addRow([table.description!]);
      }
      addRow(table.headers.map(_guardFormula).toList());
      for (final row in table.rows) {
        addRow([
          for (var i = 0; i < table.headers.length; i++)
            i < row.length ? row[i].csvValue : '',
        ]);
      }
      if (table.totals != null) {
        addRow([
          for (var i = 0; i < table.headers.length; i++)
            i < table.totals!.length ? table.totals![i].csvValue : '',
        ]);
      }
    }

    if (notes.isNotEmpty) {
      addRow(const []);
      addRow(['NOTES']);
      for (final note in notes) {
        addRow([note]);
      }
    }
    addRow(const []);
    addRow(['Generated by JadeXpress · $generatedLabel']);

    final buffer = StringBuffer();
    for (final row in lines) {
      buffer
        ..write(row.map(_csvField).join(','))
        ..write('\r\n');
    }
    // UTF-8 BOM so Excel opens Ghana cedi symbols and accented names cleanly.
    return '\uFEFF$buffer';
  }

  /// CSV bytes ready to hand to the share sheet.
  Uint8List toCsvBytes() => Uint8List.fromList(utf8.encode(toCsv()));

  // ── XLSX ───────────────────────────────────────────────────────────────────

  Uint8List toXlsx() {
    final sheets = <XlsxSheet>[
      _summarySheet(),
      for (final table in tables) _tableSheet(table),
    ];
    return XlsxWriter().build(
      XlsxWorkbook(sheets: sheets, title: title, created: generatedAt),
    );
  }

  XlsxSheet _summarySheet() {
    final rows = <XlsxRow>[];
    final merges = <XlsxMerge>[];
    const summaryCols = 4;

    void addBand(String text, XlsxVisual visual, {double? height}) {
      final rowIndex = rows.length;
      rows.add(
        XlsxRow([
          XlsxCell.text(text, visual: visual),
          null,
          null,
          null,
        ], height: height),
      );
      merges.add(XlsxMerge(rowIndex, 0, summaryCols - 1));
    }

    addBand(title, XlsxVisual.title);
    addBand(
      subtitle?.trim().isNotEmpty == true
          ? subtitle!
          : 'JadeXpress business report',
      XlsxVisual.subtitle,
    );
    addBand(
      'Period: $periodLabel  ·  Scope: $scopeLabel  ·  '
      'Generated: $generatedLabel',
      XlsxVisual.meta,
    );
    rows.add(const XlsxRow([], height: 8));

    // KPI strips: four cards per strip, each a label / value / caption stack.
    for (var start = 0; start < kpis.length; start += summaryCols) {
      final chunk = kpis.sublist(
        start,
        start + summaryCols > kpis.length ? kpis.length : start + summaryCols,
      );
      final labels = <XlsxCell>[];
      final values = <XlsxCell>[];
      final captions = <XlsxCell>[];
      for (var i = 0; i < summaryCols; i++) {
        if (i < chunk.length) {
          final kpi = chunk[i];
          labels.add(
            XlsxCell.text(kpi.label.toUpperCase(), visual: XlsxVisual.kpiLabel),
          );
          values.add(kpi.cell.toXlsx(visual: XlsxVisual.kpiValue));
          captions.add(
            XlsxCell.text(kpi.caption ?? '', visual: XlsxVisual.kpiCaption),
          );
        } else {
          labels.add(XlsxCell.blank(visual: XlsxVisual.kpiLabel));
          values.add(XlsxCell.blank(visual: XlsxVisual.kpiValue));
          captions.add(XlsxCell.blank(visual: XlsxVisual.kpiCaption));
        }
      }
      rows
        ..add(XlsxRow(labels))
        ..add(XlsxRow(values))
        ..add(XlsxRow(captions))
        ..add(const XlsxRow([], height: 8));
    }

    if (tables.isNotEmpty) {
      addBand('Report contents', XlsxVisual.section);
      rows.add(
        XlsxRow([
          XlsxCell.text('#', visual: XlsxVisual.header),
          XlsxCell.text('Sheet', visual: XlsxVisual.header),
          XlsxCell.text('Rows', visual: XlsxVisual.header),
          XlsxCell.text('What it covers', visual: XlsxVisual.header),
        ]),
      );
      for (var i = 0; i < tables.length; i++) {
        final table = tables[i];
        final visual = i.isEven ? XlsxVisual.body : XlsxVisual.bodyAlt;
        rows.add(
          XlsxRow([
            XlsxCell.number(i + 1, kind: XlsxKind.integer, visual: visual),
            XlsxCell.text(table.title, visual: visual, wrap: true),
            XlsxCell.number(
              table.rows.length,
              kind: XlsxKind.integer,
              visual: visual,
            ),
            XlsxCell.text(
              table.description ?? 'Detailed figures',
              visual: visual,
              wrap: true,
            ),
          ]),
        );
      }
    }

    if (notes.isNotEmpty) {
      rows.add(const XlsxRow([], height: 8));
      addBand('Notes & definitions', XlsxVisual.section);
      for (final note in notes) {
        addBand(note, XlsxVisual.body);
      }
    }

    rows.add(const XlsxRow([], height: 8));
    addBand(
      'JadeXpress · $title · $periodLabel · Generated $generatedLabel',
      XlsxVisual.footer,
    );

    return XlsxSheet(
      name: 'Summary',
      rows: rows,
      columnWidths: const [28, 24, 24, 38],
      merges: merges,
    );
  }

  XlsxSheet _tableSheet(ReportTable table) {
    final rows = <XlsxRow>[];
    final merges = <XlsxMerge>[];
    final columnCount = table.headers.length;

    void addBand(XlsxCell cell, {double? height}) {
      final rowIndex = rows.length;
      rows.add(
        XlsxRow([
          cell,
          for (var i = 1; i < columnCount; i++) null,
        ], height: height),
      );
      merges.add(XlsxMerge(rowIndex, 0, columnCount - 1));
    }

    addBand(XlsxCell.text(table.title, visual: XlsxVisual.title));
    addBand(
      XlsxCell.text(
        '$periodLabel  ·  $scopeLabel  ·  Generated $generatedLabel',
        visual: XlsxVisual.subtitle,
      ),
    );
    if (table.description != null && table.description!.trim().isNotEmpty) {
      addBand(
        XlsxCell.text(table.description!, visual: XlsxVisual.meta, wrap: true),
      );
    }

    final headerRowIndex = rows.length;
    rows.add(
      XlsxRow([
        for (final header in table.headers)
          XlsxCell.text(header, visual: XlsxVisual.header),
      ]),
    );

    for (var r = 0; r < table.rows.length; r++) {
      final row = table.rows[r];
      final visual = r.isEven ? XlsxVisual.body : XlsxVisual.bodyAlt;
      rows.add(
        XlsxRow([
          for (var c = 0; c < columnCount; c++)
            c < row.length
                ? row[c].toXlsx(
                    visual: visual,
                    wrap: row[c].kind == ReportCellKind.text,
                  )
                : XlsxCell.blank(visual: visual),
        ]),
      );
    }

    if (table.totals != null) {
      rows.add(
        XlsxRow([
          for (var c = 0; c < columnCount; c++)
            c < table.totals!.length
                ? table.totals![c].toXlsx(
                    visual: XlsxVisual.total,
                    wrap: table.totals![c].kind == ReportCellKind.text,
                  )
                : XlsxCell.blank(visual: XlsxVisual.total),
        ]),
      );
    }

    rows.add(const XlsxRow([], height: 8));
    addBand(
      XlsxCell.text(
        'JadeXpress · $title · $periodLabel',
        visual: XlsxVisual.footer,
      ),
    );

    return XlsxSheet(
      name: table.title,
      rows: rows,
      columnWidths: _columnWidths(table),
      merges: merges,
      freezeRows: table.rows.length > 12 ? headerRowIndex + 1 : 0,
    );
  }

  List<double> _columnWidths(ReportTable table) {
    final widths = <double>[
      for (final header in table.headers) _textWidth(header) + 2.5,
    ];
    for (final row in [
      ...table.rows,
      if (table.totals != null) table.totals!,
    ]) {
      for (var i = 0; i < table.headers.length && i < row.length; i++) {
        widths[i] = widths[i] > _cellWidth(row[i]) + 1.5
            ? widths[i]
            : _cellWidth(row[i]) + 1.5;
      }
    }
    return [for (final width in widths) width.clamp(11.0, 46.0).toDouble()];
  }

  static double _cellWidth(ReportCell cell) => switch (cell.kind) {
    ReportCellKind.text => _textWidth(cell.text ?? ''),
    ReportCellKind.money => _textWidth(money(cell.value)),
    ReportCellKind.integer => '${cell.value?.round() ?? 0}'.length.toDouble(),
    ReportCellKind.decimal =>
      (cell.value ?? 0).toDouble().toStringAsFixed(2).length.toDouble(),
    ReportCellKind.percent =>
      '${((cell.value ?? 0) * 100).toStringAsFixed(1)}%'.length.toDouble(),
  };

  static double _textWidth(String text) {
    var widest = 0;
    for (final line in text.split('\n')) {
      if (line.length > widest) widest = line.length;
    }
    return widest.toDouble();
  }

  // ── Share text ─────────────────────────────────────────────────────────────

  String summaryText() {
    final buffer = StringBuffer()
      ..writeln('JadeXpress · $title')
      ..writeln('$periodLabel · $scopeLabel')
      ..writeln('Generated $generatedLabel');
    if (kpis.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('KEY FIGURES');
      for (final kpi in kpis) {
        final caption = kpi.caption == null || kpi.caption!.trim().isEmpty
            ? ''
            : ' (${kpi.caption})';
        buffer.writeln('• ${kpi.label}: ${kpi.cell.display}$caption');
      }
    }
    if (tables.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('INCLUDED');
      for (final table in tables) {
        buffer.writeln('• ${table.title} — ${table.rows.length} rows');
      }
    }
    if (notes.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('NOTES');
      for (final note in notes) {
        buffer.writeln('• $note');
      }
    }
    return buffer.toString().trimRight();
  }
}

enum ReportExportFormat {
  xlsx(
    label: 'Excel workbook',
    detail: 'Colour-coded .xlsx with KPI cards, tables and totals',
    extension: 'xlsx',
    mimeType:
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  ),
  csv(
    label: 'CSV file',
    detail: 'Plain comma-separated values for any spreadsheet',
    extension: 'csv',
    mimeType: 'text/csv',
  );

  const ReportExportFormat({
    required this.label,
    required this.detail,
    required this.extension,
    required this.mimeType,
  });

  final String label;
  final String detail;
  final String extension;
  final String mimeType;
}

/// Names, serializes and hands report files to the OS share sheet.
class ReportExporter {
  static String slug(String value) {
    final cleaned = value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return cleaned.isEmpty ? 'report' : cleaned;
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String fileName(ReportDocument doc, String extension) {
    final at = doc.generatedAt;
    final stamp =
        '${at.year}${_two(at.month)}${_two(at.day)}-'
        '${_two(at.hour)}${_two(at.minute)}';
    return 'jadexpress_${slug(doc.title)}_$stamp.$extension';
  }

  static Uint8List bytesFor(ReportDocument doc, ReportExportFormat format) =>
      format == ReportExportFormat.xlsx ? doc.toXlsx() : doc.toCsvBytes();

  /// Opens the native share sheet with the chosen file attached.
  ///
  /// [origin] anchors the popover on iPad/Mac; pass the global rect of the
  /// tapped button. Never throws for a dismissed sheet — only a platform
  /// failure propagates so the caller can show an error.
  static Future<ShareResult> share(
    ReportDocument doc, {
    required ReportExportFormat format,
    Rect? origin,
    String? text,
  }) async {
    final bytes = bytesFor(doc, format);
    final name = fileName(doc, format.extension);
    final file = XFile.fromData(bytes, mimeType: format.mimeType, name: name);
    return SharePlus.instance.share(
      ShareParams(
        files: [file],
        fileNameOverrides: [name],
        title: '${doc.title} — ${doc.periodLabel}',
        subject: '${doc.title} — ${doc.periodLabel} (${doc.scopeLabel})',
        text: text,
        sharePositionOrigin: origin,
      ),
    );
  }

  static Future<void> copySummary(ReportDocument doc) =>
      Clipboard.setData(ClipboardData(text: doc.summaryText()));
}

String _csvField(String raw) {
  final value = raw.replaceAll('\r\n', ' ').replaceAll('\n', ' ');
  final needsQuotes =
      value.contains(',') ||
      value.contains('"') ||
      value.contains('\r') ||
      value.contains('\n');
  final escaped = value.replaceAll('"', '""');
  return needsQuotes ? '"$escaped"' : escaped;
}

/// Stops a free-text cell from being evaluated as a spreadsheet formula when
/// the CSV is opened in Excel or Sheets.
String _guardFormula(String value) {
  final trimmed = value.trimLeft();
  if (trimmed.isEmpty) return value;
  final first = trimmed[0];
  if (first == '=' ||
      first == '+' ||
      first == '-' ||
      first == '@' ||
      first == '\t') {
    return "'$value";
  }
  return value;
}
