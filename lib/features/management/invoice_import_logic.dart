import 'dart:math' as math;

import 'sheet_kit.dart' show Json;

/// One line read off a supplier invoice, editable before it is committed.
class InvoiceLine {
  InvoiceLine({
    required this.description,
    required this.quantity,
    required this.unitCostPesewas,
    required this.sellingPricePesewas,
    this.batchNumber = '',
    this.productId,
    this.productName,
    this.confidence = MatchConfidence.none,
  });

  String description;
  int quantity;
  int unitCostPesewas;
  int sellingPricePesewas;
  String batchNumber;

  /// Catalogue product this line will stock. Null = create a new product.
  String? productId;
  String? productName;
  MatchConfidence confidence;

  /// Set once a product was created for this line, so a retry after a later
  /// failure reuses it instead of creating a duplicate.
  bool createdForInvoice = false;

  bool get isNew => productId == null;
  int get lineTotalPesewas => quantity * unitCostPesewas;
}

enum MatchConfidence { none, low, high }

class ExtractedInvoice {
  const ExtractedInvoice({
    required this.vendor,
    required this.invoiceNumber,
    required this.date,
    required this.totalPesewas,
    required this.lines,
  });

  final String vendor;
  final String invoiceNumber;
  final DateTime? date;
  final int totalPesewas;
  final List<InvoiceLine> lines;
}

/// Pure rules behind the invoice import — no network, no widgets — mirrored
/// from the web POS invoice wizard so both clients book an invoice the same
/// way.
class InvoiceImportLogic {
  const InvoiceImportLogic._();

  /// Default markup for a product the invoice introduces (web uses 40%).
  static const defaultMarkupPercent = 40;

  /// `POST /ai/ocr` answers `{ extractedData: {...} }`; older deployments
  /// returned the object bare. Money is integer pesewas throughout.
  static ExtractedInvoice? parseOcr(dynamic raw) {
    Json? data;
    if (raw is Map) {
      final nested = raw['extractedData'] ?? raw['data'];
      data = Map<String, dynamic>.from(nested is Map ? nested : raw);
      if (data['extractedData'] is Map) {
        data = Map<String, dynamic>.from(data['extractedData'] as Map);
      }
    }
    if (data == null) return null;
    final items = data['lineItems'];
    final vendor = '${data['vendor'] ?? ''}'.trim();
    if ((items is! List || items.isEmpty) && vendor.isEmpty) return null;

    final lines = <InvoiceLine>[];
    for (final item in items is List ? items : const []) {
      if (item is! Map) continue;
      final description = titleCase('${item['description'] ?? ''}'.trim());
      if (description.isEmpty) continue;
      final qty = math.max(1, _int(item['quantity']));
      var unit = _int(item['unitCost']);
      final total = _int(item['total']);
      // Some invoices only print line totals.
      if (unit == 0 && total > 0) unit = (total / qty).round();
      final batch = '${item['batchNo'] ?? item['sku'] ?? ''}'.trim();
      lines.add(
        InvoiceLine(
          description: description,
          quantity: qty,
          unitCostPesewas: unit,
          sellingPricePesewas: markup(unit),
          batchNumber: batch == '—' ? '' : batch,
        ),
      );
    }
    return ExtractedInvoice(
      vendor: titleCase(vendor),
      invoiceNumber: '${data['invoiceNumber'] ?? ''}'.trim(),
      date: DateTime.tryParse('${data['date'] ?? ''}'),
      totalPesewas: _int(data['total']),
      lines: lines,
    );
  }

  static int markup(int costPesewas, [int percent = defaultMarkupPercent]) =>
      (costPesewas * (100 + percent) / 100).round();

  static int _int(dynamic v) {
    if (v is num) return v.round();
    return num.tryParse('$v'.replaceAll(',', ''))?.round() ?? 0;
  }

  static String normalize(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');

  static String compact(String s) => normalize(s).replaceAll(' ', '');

  static String titleCase(String s) => s
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map(
        (w) =>
            w.length <= 3 && w == w.toUpperCase() && w.contains(RegExp('[A-Z]'))
            ? w // keep acronyms like "GRA", "CO"
            : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}',
      )
      .join(' ');

  /// Same rule as the web wizard: exact, containment either way, or more than
  /// half the words shared.
  static Json? matchSupplier(String vendor, List<Json> suppliers) {
    final v = normalize(vendor);
    if (v.isEmpty) return null;
    Json? best;
    var bestScore = 0.0;
    for (final s in suppliers) {
      final name = normalize('${s['name'] ?? ''}');
      if (name.isEmpty) continue;
      double score;
      if (name == v) {
        score = 1;
      } else if (name.contains(v) || v.contains(name)) {
        score = 0.8;
      } else {
        final a = v.split(' ').toSet();
        final b = name.split(' ').toSet();
        score = a.intersection(b).length / a.union(b).length;
      }
      if (score > bestScore) {
        bestScore = score;
        best = s;
      }
    }
    return bestScore > 0.5 ? best : null;
  }

  /// Local fallback when the AI matcher is unavailable, ported from the web
  /// `findLocalMatch`: every word of the invoice line must appear in the
  /// product name, otherwise the score is capped below the threshold.
  static Json? matchProduct(String description, List<Json> catalogue) {
    final term = normalize(description);
    final termC = compact(description);
    final words = term.split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return null;
    Json? best;
    var bestScore = 0;
    for (final p in catalogue) {
      final name = normalize('${p['name'] ?? ''}');
      final nameC = compact('${p['name'] ?? ''}');
      final skuC = compact('${p['sku'] ?? ''}');
      var score = 0;
      if (name == term || nameC == termC) score += 120;
      if (name.startsWith(term) || nameC.startsWith(termC)) score += 60;
      if (name.contains(term) || nameC.contains(termC)) score += 40;
      final covered = words
          .where((w) => name.contains(w) || nameC.contains(w))
          .length;
      score += covered * 10;
      // Every word present, in any order, is strong evidence once there are
      // at least two words ("Olay Collagen Lotion"); one generic word is not.
      if (covered == words.length && words.length >= 2) score += 25;
      if (covered < words.length) score = math.min(score, 30);
      // An exact SKU is decisive whatever the name says.
      if (skuC.isNotEmpty && skuC == termC) score = math.max(score, 200);
      if (score > bestScore) {
        bestScore = score;
        best = p;
      }
    }
    return bestScore >= 50 ? best : null;
  }

  /// `NAME8CH-xxxx-yyyy-i` — unique enough across a burst of creates, and
  /// still readable on a shelf label.
  static String newSku(String description, int index, {math.Random? random}) {
    final base = description
        .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
        .toUpperCase();
    final head = base.isEmpty
        ? 'ITEM'
        : base.substring(0, math.min(8, base.length));
    final r = random ?? math.Random.secure();
    String chunk() => List.generate(
      4,
      (_) => '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'[r.nextInt(36)],
    ).join();
    return '$head-${chunk()}-${chunk()}-$index';
  }

  static String supplierCode() =>
      'SUP-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';
}
