import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Visual roles a cell can play inside a JadeXpress workbook. Each role maps
/// to a font, fill and border in the generated `styles.xml`, so every exported
/// report looks like the same branded document in Excel, Sheets or WPS.
enum XlsxVisual {
  title,
  subtitle,
  meta,
  section,
  header,
  body,
  bodyAlt,
  total,
  kpiLabel,
  kpiValue,
  kpiCaption,
  footer,
}

/// How a numeric cell is formatted. [text] cells are written as inline
/// strings and never coerced by the spreadsheet app.
enum XlsxKind { text, money, integer, decimal, percent }

/// Semantic colouring for values: profit green, loss red, warnings amber.
enum XlsxTone { neutral, positive, warning, danger, gold }

class XlsxCell {
  XlsxCell.text(
    String this.text, {
    this.visual = XlsxVisual.body,
    this.tone = XlsxTone.neutral,
    this.wrap = false,
  }) : value = null,
       kind = XlsxKind.text;

  /// [value] is in the display unit of [kind]: cedis for [XlsxKind.money],
  /// a 0..1 fraction for [XlsxKind.percent].
  XlsxCell.number(
    num this.value, {
    this.kind = XlsxKind.decimal,
    this.visual = XlsxVisual.body,
    this.tone = XlsxTone.neutral,
  }) : text = null,
       wrap = false;

  XlsxCell.blank({this.visual = XlsxVisual.body})
    : text = null,
      value = null,
      kind = XlsxKind.text,
      tone = XlsxTone.neutral,
      wrap = false;

  final String? text;
  final num? value;
  final XlsxKind kind;
  final XlsxVisual visual;
  final XlsxTone tone;
  final bool wrap;
}

class XlsxRow {
  const XlsxRow(this.cells, {this.height});

  final List<XlsxCell?> cells;

  /// Row height in points. Left null, the writer picks a height from the
  /// tallest visual role in the row.
  final double? height;
}

/// A horizontal merge on a zero-based row, inclusive of both columns.
class XlsxMerge {
  const XlsxMerge(this.row, this.fromColumn, this.toColumn);

  final int row;
  final int fromColumn;
  final int toColumn;
}

class XlsxSheet {
  const XlsxSheet({
    required this.name,
    required this.rows,
    this.columnWidths = const [],
    this.merges = const [],
    this.freezeRows = 0,
  });

  final String name;
  final List<XlsxRow> rows;
  final List<double> columnWidths;
  final List<XlsxMerge> merges;

  /// Number of leading rows pinned when the sheet opens. The header row of a
  /// report table should be the last frozen row.
  final int freezeRows;
}

class XlsxWorkbook {
  const XlsxWorkbook({
    required this.sheets,
    this.title,
    this.creator = 'JadeXpress',
    this.created,
  });

  final List<XlsxSheet> sheets;
  final String? title;
  final String creator;
  final DateTime? created;
}

/// Dependency-light writer for real `.xlsx` workbooks (OOXML spreadsheets).
///
/// Emits the minimum package Excel, Google Sheets, Numbers, LibreOffice and
/// WPS all open without repair prompts: content types, relationships,
/// workbook, styles and one worksheet per sheet. All strings are inline (no
/// shared-string table) and numbers carry real numeric values with custom
/// currency/integer/percent formats, so spreadsheets stay sortable and
/// summable instead of receiving pre-formatted text.
class XlsxWriter {
  Uint8List build(XlsxWorkbook workbook) => _WorkbookBuilder(workbook).build();
}

class _FontSpec {
  const _FontSpec({
    required this.size,
    required this.bold,
    required this.italic,
    required this.color,
  });

  final double size;
  final bool bold;
  final bool italic;
  final String color;

  String get key => '$size|$bold|$italic|$color';

  String get xml {
    final sizeLabel = size == size.roundToDouble()
        ? size.round().toString()
        : size.toString();
    return '<font>${bold ? '<b/>' : ''}${italic ? '<i/>' : ''}'
        '<sz val="$sizeLabel"/><color rgb="$color"/>'
        '<name val="Calibri"/><family val="2"/></font>';
  }
}

class _XfSpec {
  const _XfSpec({
    required this.fontId,
    required this.fillId,
    required this.borderId,
    required this.numFmtId,
    required this.horizontal,
    required this.wrap,
  });

  final int fontId;
  final int fillId;
  final int borderId;
  final int numFmtId;
  final String horizontal;
  final bool wrap;

  String get key => '$fontId|$fillId|$borderId|$numFmtId|$horizontal|$wrap';

  String get xml =>
      '<xf numFmtId="$numFmtId" fontId="$fontId" fillId="$fillId" '
      'borderId="$borderId" xfId="0"'
      '${numFmtId != 0 ? ' applyNumberFormat="1"' : ''}'
      ' applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">'
      '<alignment horizontal="$horizontal" vertical="center"'
      '${wrap ? ' wrapText="1"' : ''}/></xf>';
}

class _WorkbookBuilder {
  _WorkbookBuilder(this.workbook);

  final XlsxWorkbook workbook;

  static const _jadeDeep = 'FF084C3A';
  static const _jade = 'FF0E6B4F';
  static const _jadeWash = 'FFF0F8F4';
  static const _jadeSoft = 'FFE3F3EC';
  static const _goldSoft = 'FFF4E9CE';
  static const _goldLine = 'FFE3C884';
  static const _charcoal = 'FF1C1F1D';
  static const _muted = 'FF69736D';
  static const _gridLine = 'FFDDE5DF';
  static const _danger = 'FFB83A3A';
  static const _warning = 'FF9A650D';
  static const _goldText = 'FF8A6A1F';
  static const _white = 'FFFFFFFF';

  final List<_FontSpec> _fonts = [];
  final Map<String, int> _fontIndex = {};

  final List<String?> _fills = [null, null];
  final Map<String, int> _fillIndex = {};

  final List<String> _borders = [];
  final Map<String, int> _borderIndex = {};

  final List<_XfSpec> _xfs = [];
  final Map<String, int> _xfIndex = {};

  int _font(_FontSpec spec) {
    final existing = _fontIndex[spec.key];
    if (existing != null) return existing;
    final id = _fonts.length;
    _fonts.add(spec);
    _fontIndex[spec.key] = id;
    return id;
  }

  int _fill(String? argb) {
    if (argb == null) return 0;
    final existing = _fillIndex[argb];
    if (existing != null) return existing;
    final id = _fills.length;
    _fills.add(argb);
    _fillIndex[argb] = id;
    return id;
  }

  int _border(String xml) {
    final existing = _borderIndex[xml];
    if (existing != null) return existing;
    final id = _borders.length;
    _borders.add(xml);
    _borderIndex[xml] = id;
    return id;
  }

  void _seedBaseStyles() {
    // Index 0 of each table is the default referenced by the Normal cell
    // style, so it must exist even if no cell uses it directly.
    _font(
      const _FontSpec(size: 10, bold: false, italic: false, color: _charcoal),
    );
    _border('<border><left/><right/><top/><bottom/><diagonal/></border>');
  }

  String _toneColor(XlsxTone tone) => switch (tone) {
    XlsxTone.neutral => _charcoal,
    XlsxTone.positive => _jade,
    XlsxTone.warning => _warning,
    XlsxTone.danger => _danger,
    XlsxTone.gold => _goldText,
  };

  _FontSpec _fontFor(XlsxVisual visual, XlsxTone tone) {
    final toneColor = _toneColor(tone);
    return switch (visual) {
      XlsxVisual.title => const _FontSpec(
        size: 16,
        bold: true,
        italic: false,
        color: _white,
      ),
      XlsxVisual.subtitle => const _FontSpec(
        size: 11,
        bold: true,
        italic: false,
        color: _goldSoft,
      ),
      XlsxVisual.meta => const _FontSpec(
        size: 10,
        bold: false,
        italic: false,
        color: _muted,
      ),
      XlsxVisual.section => const _FontSpec(
        size: 11,
        bold: true,
        italic: false,
        color: _jadeDeep,
      ),
      XlsxVisual.header => const _FontSpec(
        size: 10,
        bold: true,
        italic: false,
        color: _white,
      ),
      XlsxVisual.body || XlsxVisual.bodyAlt => _FontSpec(
        size: 10,
        bold: tone != XlsxTone.neutral,
        italic: false,
        color: tone == XlsxTone.neutral ? _charcoal : toneColor,
      ),
      XlsxVisual.total => _FontSpec(
        size: 10,
        bold: true,
        italic: false,
        color: tone == XlsxTone.neutral ? _jadeDeep : toneColor,
      ),
      XlsxVisual.kpiLabel => _FontSpec(
        size: 9,
        bold: true,
        italic: false,
        color: tone == XlsxTone.neutral ? _jade : toneColor,
      ),
      XlsxVisual.kpiValue => _FontSpec(
        size: 16,
        bold: true,
        italic: false,
        color: tone == XlsxTone.neutral ? _jadeDeep : toneColor,
      ),
      XlsxVisual.kpiCaption => const _FontSpec(
        size: 9,
        bold: false,
        italic: false,
        color: _muted,
      ),
      XlsxVisual.footer => const _FontSpec(
        size: 9,
        bold: false,
        italic: true,
        color: _muted,
      ),
    };
  }

  String? _fillFor(XlsxVisual visual) => switch (visual) {
    XlsxVisual.title || XlsxVisual.subtitle => _jadeDeep,
    XlsxVisual.section => _jadeSoft,
    XlsxVisual.header => _jade,
    XlsxVisual.bodyAlt => _jadeWash,
    XlsxVisual.total => _goldSoft,
    XlsxVisual.kpiLabel ||
    XlsxVisual.kpiValue ||
    XlsxVisual.kpiCaption => _jadeWash,
    _ => null,
  };

  String _borderFor(XlsxVisual visual) {
    const thin = 'style="thin"';
    String side(String name, String color, [String style = thin]) =>
        '<$name $style><color rgb="$color"/></$name>';
    switch (visual) {
      case XlsxVisual.header:
        return '<border>${side('left', _jadeDeep)}${side('right', _jadeDeep)}'
            '${side('top', _jadeDeep)}${side('bottom', _jadeDeep)}'
            '<diagonal/></border>';
      case XlsxVisual.body:
      case XlsxVisual.bodyAlt:
        return '<border>${side('left', _gridLine)}${side('right', _gridLine)}'
            '${side('top', _gridLine)}${side('bottom', _gridLine)}'
            '<diagonal/></border>';
      case XlsxVisual.total:
        return '<border>${side('left', _goldLine)}${side('right', _goldLine)}'
            '${side('top', _jade, 'style="medium"')}'
            '${side('bottom', _jade, 'style="medium"')}'
            '<diagonal/></border>';
      case XlsxVisual.kpiLabel:
      case XlsxVisual.kpiValue:
      case XlsxVisual.kpiCaption:
        return '<border>${side('left', _gridLine)}${side('right', _gridLine)}'
            '${side('top', _gridLine)}${side('bottom', _gridLine)}'
            '<diagonal/></border>';
      default:
        return '<border><left/><right/><top/><bottom/><diagonal/></border>';
    }
  }

  int _numFmtId(XlsxKind kind) => switch (kind) {
    XlsxKind.text => 0,
    XlsxKind.money => 164,
    XlsxKind.integer => 165,
    XlsxKind.decimal => 166,
    XlsxKind.percent => 167,
  };

  String _horizontal(XlsxCell cell) {
    if (cell.kind != XlsxKind.text && cell.value != null) return 'right';
    return switch (cell.visual) {
      XlsxVisual.header => 'center',
      _ => 'left',
    };
  }

  bool _wrap(XlsxCell cell) =>
      cell.wrap ||
      cell.visual == XlsxVisual.header ||
      cell.visual == XlsxVisual.kpiLabel ||
      cell.visual == XlsxVisual.kpiCaption;

  int _styleFor(XlsxCell cell) {
    final spec = _XfSpec(
      fontId: _font(_fontFor(cell.visual, cell.tone)),
      fillId: _fill(_fillFor(cell.visual)),
      borderId: _border(_borderFor(cell.visual)),
      numFmtId: _numFmtId(cell.kind),
      horizontal: _horizontal(cell),
      wrap: _wrap(cell),
    );
    final existing = _xfIndex[spec.key];
    if (existing != null) return existing;
    final id = _xfs.length;
    _xfs.add(spec);
    _xfIndex[spec.key] = id;
    return id;
  }

  double _defaultHeight(XlsxVisual visual) => switch (visual) {
    XlsxVisual.title => 32,
    XlsxVisual.subtitle => 20,
    XlsxVisual.meta => 17,
    XlsxVisual.section => 26,
    XlsxVisual.header => 31,
    XlsxVisual.kpiLabel => 19,
    XlsxVisual.kpiValue => 32,
    XlsxVisual.kpiCaption => 16,
    XlsxVisual.total => 24,
    XlsxVisual.footer => 18,
    XlsxVisual.body || XlsxVisual.bodyAlt => 18,
  };

  Uint8List build() {
    _seedBaseStyles();

    final sheets = workbook.sheets.isEmpty
        ? const [
            XlsxSheet(name: 'Report', rows: [XlsxRow([])], columnWidths: [20]),
          ]
        : workbook.sheets;

    final usedNames = <String>{};
    final sheetXml = <String>[];
    final sheetNames = <String>[];
    for (final sheet in sheets) {
      final name = _safeSheetName(sheet.name, usedNames);
      sheetNames.add(name);
      sheetXml.add(_worksheetXml(sheet, name));
    }

    final styles = _stylesXml();
    final archive = Archive();

    void addText(String name, String contents) {
      final bytes = utf8.encode(contents);
      archive.addFile(ArchiveFile.bytes(name, bytes));
    }

    addText('[Content_Types].xml', _contentTypesXml(sheets.length));
    addText('_rels/.rels', _rootRelsXml());
    addText('docProps/core.xml', _coreXml());
    addText('docProps/app.xml', _appXml());
    addText('xl/workbook.xml', _workbookXml(sheetNames));
    addText('xl/_rels/workbook.xml.rels', _workbookRelsXml(sheets.length));
    addText('xl/styles.xml', styles);
    for (var i = 0; i < sheetXml.length; i++) {
      addText('xl/worksheets/sheet${i + 1}.xml', sheetXml[i]);
    }

    return ZipEncoder().encodeBytes(archive);
  }

  // ── Worksheet ──────────────────────────────────────────────────────────────

  String _worksheetXml(XlsxSheet sheet, String _) {
    final originalRows = sheet.rows;
    final grid = [
      for (final row in originalRows) List<XlsxCell?>.from(row.cells),
    ];

    // Paint merged ranges: every covered cell carries a blank with the anchor's
    // visual so fills and borders span the whole band, and only the anchor
    // holds a value.
    final validMerges = <XlsxMerge>[];
    for (final merge in sheet.merges) {
      if (merge.row < 0 || merge.row >= grid.length) continue;
      if (merge.fromColumn < 0 || merge.toColumn <= merge.fromColumn) continue;
      final row = grid[merge.row];
      while (row.length <= merge.toColumn) {
        row.add(null);
      }
      final anchor = row[merge.fromColumn] ?? XlsxCell.blank();
      row[merge.fromColumn] = anchor;
      for (var c = merge.fromColumn + 1; c <= merge.toColumn; c++) {
        final visual = row[c]?.visual ?? anchor.visual;
        row[c] = XlsxCell.blank(visual: visual);
      }
      validMerges.add(merge);
    }

    var columnCount = math.max(1, sheet.columnWidths.length);
    for (final row in grid) {
      columnCount = math.max(columnCount, row.length);
    }
    for (final merge in validMerges) {
      columnCount = math.max(columnCount, merge.toColumn + 1);
    }
    final rowCount = grid.length;

    final buffer = StringBuffer();
    buffer
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<worksheet xmlns="http://schemas.openxmlformats.org/'
        'spreadsheetml/2006/main">',
      )
      ..write(
        '<dimension ref="A1:${_columnLetter(columnCount - 1)}'
        '${math.max(rowCount, 1)}"/>',
      );

    // Views — freeze the header rows when asked.
    buffer.write('<sheetViews><sheetView workbookViewId="0">');
    final freeze = sheet.freezeRows;
    if (freeze > 0 && freeze < rowCount) {
      final topLeft = 'A${freeze + 1}';
      buffer.write(
        '<pane ySplit="$freeze" topLeftCell="$topLeft" '
        'activePane="bottomLeft" state="frozen"/>'
        '<selection pane="bottomLeft" activeCell="$topLeft" '
        'sqref="$topLeft"/>',
      );
    }
    buffer.write('</sheetView></sheetViews>');
    buffer.write('<sheetFormatPr defaultRowHeight="18"/>');

    // Column widths.
    final widths = <double>[];
    for (var i = 0; i < columnCount; i++) {
      final raw = i < sheet.columnWidths.length ? sheet.columnWidths[i] : 18.0;
      widths.add(raw.clamp(8.0, 60.0).toDouble());
    }
    buffer.write('<cols>');
    for (var i = 0; i < columnCount; i++) {
      buffer.write(
        '<col min="${i + 1}" max="${i + 1}" width="${widths[i]}" '
        'customWidth="1"/>',
      );
    }
    buffer.write('</cols>');

    // Rows and cells.
    buffer.write('<sheetData>');
    for (var r = 0; r < grid.length; r++) {
      final cells = grid[r];
      final explicitHeight = originalRows[r].height;
      double height = 0;
      for (var c = 0; c < cells.length; c++) {
        final cell = cells[c];
        if (cell == null) continue;
        height = math.max(height, _defaultHeight(cell.visual));
        final content = cell.text;
        if (cell.wrap &&
            cell.kind == XlsxKind.text &&
            content != null &&
            content.isNotEmpty) {
          final width = c < widths.length ? widths[c] : 18.0;
          final charsPerLine = math.max(6.0, width - 1.5);
          var lines = 0;
          for (final part in content.split('\n')) {
            lines += math.max(1, (part.length / charsPerLine).ceil());
          }
          height = math.max(height, lines.clamp(1, 10) * 13.5 + 5);
        }
      }
      if (height == 0) height = 18;
      final rowHeight = explicitHeight ?? height;
      final heightLabel = rowHeight == rowHeight.roundToDouble()
          ? rowHeight.round().toString()
          : rowHeight.toString();
      buffer.write('<row r="${r + 1}" ht="$heightLabel" customHeight="1">');
      for (var c = 0; c < cells.length; c++) {
        final cell = cells[c];
        if (cell == null) continue;
        final ref = '${_columnLetter(c)}${r + 1}';
        final style = _styleFor(cell);
        if (cell.kind == XlsxKind.text) {
          final text = _truncate(cell.text ?? '');
          if (text.isEmpty) {
            buffer.write('<c r="$ref" s="$style"/>');
          } else {
            buffer.write(
              '<c r="$ref" s="$style" t="inlineStr"><is><t '
              'xml:space="preserve">${_xmlEscape(text)}</t></is></c>',
            );
          }
        } else if (cell.value == null) {
          buffer.write('<c r="$ref" s="$style"/>');
        } else {
          buffer.write('<c r="$ref" s="$style"><v>${_numberXml(cell)}</v></c>');
        }
      }
      buffer.write('</row>');
    }
    buffer.write('</sheetData>');

    if (validMerges.isNotEmpty) {
      buffer.write('<mergeCells count="${validMerges.length}">');
      for (final merge in validMerges) {
        final start = '${_columnLetter(merge.fromColumn)}${merge.row + 1}';
        final end = '${_columnLetter(merge.toColumn)}${merge.row + 1}';
        buffer.write('<mergeCell ref="$start:$end"/>');
      }
      buffer.write('</mergeCells>');
    }

    buffer.write(
      '<pageMargins left="0.5" right="0.5" top="0.6" bottom="0.6" '
      'header="0.3" footer="0.3"/>',
    );
    buffer.write('</worksheet>');
    return buffer.toString();
  }

  // ── Package parts ──────────────────────────────────────────────────────────

  String _contentTypesXml(int sheetCount) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<Types xmlns="http://schemas.openxmlformats.org/'
        'package/2006/content-types">',
      )
      ..write(
        '<Default Extension="rels" ContentType="application/'
        'vnd.openxmlformats-package.relationships+xml"/>',
      )
      ..write('<Default Extension="xml" ContentType="application/xml"/>')
      ..write(
        '<Override PartName="/xl/workbook.xml" ContentType="application/'
        'vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>',
      )
      ..write(
        '<Override PartName="/xl/styles.xml" ContentType="application/'
        'vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>',
      );
    for (var i = 1; i <= sheetCount; i++) {
      buffer.write(
        '<Override PartName="/xl/worksheets/sheet$i.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.'
        'spreadsheetml.worksheet+xml"/>',
      );
    }
    buffer
      ..write(
        '<Override PartName="/docProps/core.xml" ContentType="application/'
        'vnd.openxmlformats-package.core-properties+xml"/>',
      )
      ..write(
        '<Override PartName="/docProps/app.xml" ContentType="application/'
        'vnd.openxmlformats-officedocument.extended-properties+xml"/>',
      )
      ..write('</Types>');
    return buffer.toString();
  }

  String _rootRelsXml() =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/'
      'package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/'
      'officeDocument/2006/relationships/officeDocument" '
      'Target="xl/workbook.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/'
      'package/2006/relationships/metadata/core-properties" '
      'Target="docProps/core.xml"/>'
      '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/'
      'officeDocument/2006/relationships/extended-properties" '
      'Target="docProps/app.xml"/>'
      '</Relationships>';

  String _workbookXml(List<String> names) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<workbook xmlns="http://schemas.openxmlformats.org/'
        'spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/'
        '2006/relationships">',
      )
      ..write(
        '<bookViews><workbookView xWindow="0" yWindow="0" '
        'windowWidth="24000" windowHeight="14000"/></bookViews><sheets>',
      );
    for (var i = 0; i < names.length; i++) {
      buffer.write(
        '<sheet name="${_xmlEscape(names[i])}" sheetId="${i + 1}" '
        'r:id="rId${i + 1}"/>',
      );
    }
    buffer.write('</sheets><calcPr calcId="191029"/></workbook>');
    return buffer.toString();
  }

  String _workbookRelsXml(int sheetCount) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<Relationships xmlns="http://schemas.openxmlformats.org/'
        'package/2006/relationships">',
      );
    for (var i = 1; i <= sheetCount; i++) {
      buffer.write(
        '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/'
        'officeDocument/2006/relationships/worksheet" '
        'Target="worksheets/sheet$i.xml"/>',
      );
    }
    buffer
      ..write(
        '<Relationship Id="rId${sheetCount + 1}" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/'
        'relationships/styles" Target="styles.xml"/>',
      )
      ..write('</Relationships>');
    return buffer.toString();
  }

  String _coreXml() {
    final stamp = (workbook.created ?? DateTime.now()).toUtc();
    final iso = '${stamp.toIso8601String().split('.').first}Z';
    final title = _xmlEscape(workbook.title ?? 'JadeXpress report');
    final creator = _xmlEscape(workbook.creator);
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/'
        'package/2006/metadata/core-properties" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:dcterms="http://purl.org/dc/terms/" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
        '<dc:title>$title</dc:title>'
        '<dc:creator>$creator</dc:creator>'
        '<cp:lastModifiedBy>$creator</cp:lastModifiedBy>'
        '<dcterms:created xsi:type="dcterms:W3CDTF">$iso</dcterms:created>'
        '<dcterms:modified xsi:type="dcterms:W3CDTF">$iso</dcterms:modified>'
        '</cp:coreProperties>';
  }

  String _appXml() =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Properties xmlns="http://schemas.openxmlformats.org/'
      'officeDocument/2006/extended-properties" '
      'xmlns:vt="http://schemas.openxmlformats.org/officeDocument/'
      '2006/docPropsVTypes">'
      '<Application>JadeXpress</Application></Properties>';

  String _stylesXml() {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<styleSheet xmlns="http://schemas.openxmlformats.org/'
        'spreadsheetml/2006/main">',
      )
      ..write(
        '<numFmts count="4">'
        '<numFmt numFmtId="164" formatCode="&quot;GH₵&quot;#,##0.00;'
        '[Red]-&quot;GH₵&quot;#,##0.00"/>'
        '<numFmt numFmtId="165" formatCode="#,##0"/>'
        '<numFmt numFmtId="166" formatCode="#,##0.00"/>'
        '<numFmt numFmtId="167" formatCode="0.0%"/>'
        '</numFmts>',
      )
      ..write('<fonts count="${_fonts.length}">');
    for (final font in _fonts) {
      buffer.write(font.xml);
    }
    buffer.write('</fonts>');

    buffer.write('<fills count="${_fills.length}">');
    buffer
      ..write('<fill><patternFill patternType="none"/></fill>')
      ..write('<fill><patternFill patternType="gray125"/></fill>');
    for (var i = 2; i < _fills.length; i++) {
      final argb = _fills[i];
      buffer.write(
        '<fill><patternFill patternType="solid"><fgColor rgb="$argb"/>'
        '<bgColor indexed="64"/></patternFill></fill>',
      );
    }
    buffer.write('</fills>');

    buffer.write('<borders count="${_borders.length}">');
    for (final border in _borders) {
      buffer.write(border);
    }
    buffer.write('</borders>');
    buffer
      ..write(
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" '
        'borderId="0"/></cellStyleXfs>',
      )
      ..write('<cellXfs count="${_xfs.length}">');
    for (final xf in _xfs) {
      buffer.write(xf.xml);
    }
    buffer
      ..write('</cellXfs>')
      ..write(
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" '
        'builtinId="0"/></cellStyles>',
      )
      ..write('<dxfs count="0"/>')
      ..write('</styleSheet>');
    return buffer.toString();
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  String _numberXml(XlsxCell cell) {
    final value = cell.value!;
    return switch (cell.kind) {
      XlsxKind.integer => '${value.round()}',
      XlsxKind.money => value.toDouble().toStringAsFixed(2),
      XlsxKind.decimal => value.toDouble().toStringAsFixed(2),
      XlsxKind.percent => value.toDouble().toStringAsFixed(4),
      XlsxKind.text => value.toString(),
    };
  }

  static String _columnLetter(int index) {
    var n = index + 1;
    final buffer = StringBuffer();
    while (n > 0) {
      final rem = (n - 1) % 26;
      buffer.write(String.fromCharCode(65 + rem));
      n = (n - 1) ~/ 26;
    }
    return buffer.toString().split('').reversed.join();
  }

  static String _safeSheetName(String raw, Set<String> used) {
    var name = raw
        .replaceAll(RegExp(r'[\\/?*\[\]:]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (name.isEmpty) name = 'Sheet';
    if (name.startsWith("'")) name = name.substring(1);
    if (name.endsWith("'") && name.isNotEmpty) {
      name = name.substring(0, name.length - 1);
    }
    if (name.toLowerCase() == 'history') name = 'History report';
    if (name.length > 31) name = name.substring(0, 31).trim();
    if (name.isEmpty) name = 'Sheet';

    var candidate = name;
    var suffix = 2;
    while (used.contains(candidate.toLowerCase())) {
      final tail = ' $suffix';
      final room = 31 - tail.length;
      final base = name.length > room ? name.substring(0, room) : name;
      candidate = '$base$tail';
      suffix++;
    }
    used.add(candidate.toLowerCase());
    return candidate;
  }

  static String _truncate(String value) =>
      value.length <= 32767 ? value : value.substring(0, 32767);

  static String _xmlEscape(String value) => value
      .replaceAll(RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F]'), '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}
