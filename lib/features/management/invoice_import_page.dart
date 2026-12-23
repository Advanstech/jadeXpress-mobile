import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'invoice_import_logic.dart';
import 'purchase_order_forms.dart' show ProductPickerSheet;
import 'purchasing_rules.dart';
import 'sheet_kit.dart';

/// Photograph a supplier invoice and book it in one pass — the phone twin of
/// the web POS "Import Invoice" wizard:
///
///   photo → `POST /ai/ocr` → match supplier + products (`POST /ai/match-
///   products`, local fallback) → review → create missing supplier/products →
///   `POST /uploads/image` → `POST /suppliers/purchase-orders` →
///   `POST /suppliers/purchase-orders/receive`.
///
/// Every step is idempotent on retry: a supplier or product created before a
/// later failure is remembered on the draft and reused, never duplicated.
class InvoiceImportPage extends StatefulWidget {
  const InvoiceImportPage({super.key, required this.session, this.picker});

  final SessionController session;

  /// Test seam.
  final ImagePicker? picker;

  @override
  State<InvoiceImportPage> createState() => _InvoiceImportPageState();
}

enum _Stage { pick, reading, review, saving, done }

class _InvoiceImportPageState extends State<InvoiceImportPage> {
  late final ImagePicker _picker = widget.picker ?? ImagePicker();
  _Stage _stage = _Stage.pick;
  String _progress = '';
  String? _error;

  Uint8List? _image;
  String? _dataUrl;

  List<Json> _suppliers = const [];
  List<Json> _catalogue = const [];
  Json? _supplier;
  final _vendor = TextEditingController();
  final _invoiceNumber = TextEditingController();
  DateTime? _invoiceDate;
  int _printedTotal = 0;
  List<InvoiceLine> _lines = [];

  String? _poNumber;
  String? _receiveWarning;

  SessionController get _session => widget.session;
  ApiClient get _api => _session.api;

  @override
  void dispose() {
    _vendor.dispose();
    _invoiceNumber.dispose();
    super.dispose();
  }

  int get _linesTotal => _lines.fold(0, (s, l) => s + l.lineTotalPesewas);

  // ── Step 1: capture ─────────────────────────────────────────────────────

  Future<void> _capture(ImageSource source) async {
    setState(() => _error = null);
    XFile? file;
    try {
      // 2000px / q75 keeps a dense A4 invoice legible for the OCR model while
      // staying far under the API's 12 MB body limit.
      file = await _picker.pickImage(
        source: source,
        maxWidth: 2000,
        maxHeight: 2000,
        imageQuality: 75,
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e.code.contains('denied')
            ? 'JadeXpress needs camera / photo access. Enable it in Settings.'
            : 'Could not open the ${source == ImageSource.camera ? 'camera' : 'photo library'}.',
      );
      return;
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = source == ImageSource.camera
            ? 'Could not open the camera on this device. Try uploading from the phone instead.'
            : 'Could not open the photo library. Try taking a picture instead.',
      );
      return;
    }
    if (file == null || !mounted) return;
    try {
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final mime = file.name.toLowerCase().endsWith('.png')
          ? 'image/png'
          : 'image/jpeg';
      setState(() {
        _image = bytes;
        _dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () =>
            _error = 'Could not read that photo. Try another one or retake it.',
      );
      return;
    }
    await _read();
  }

  // ── Step 2: read + match ────────────────────────────────────────────────

  Future<void> _read() async {
    setState(() {
      _stage = _Stage.reading;
      _progress = 'Reading the invoice…';
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        _api.post('ai/ocr', body: {'base64Image': _dataUrl}),
        _api
            .get('suppliers', query: {'limit': 200, 'includeInactive': 'true'})
            .catchError((_) => null),
        _loadCatalogue().catchError((_) => const <Json>[]),
      ]);
      final invoice = InvoiceImportLogic.parseOcr(results[0]);
      if (invoice == null || invoice.lines.isEmpty) {
        throw ApiException(
          'No invoice lines could be read from this photo. Try again in good '
          'light, flat and in focus, with the whole invoice in frame.',
        );
      }
      _suppliers = rowsFrom(results[1]);
      _catalogue = results[2] as List<Json>;
      if (!mounted) return;
      setState(() => _progress = 'Matching products to your catalogue…');
      await _match(invoice.lines);
      if (!mounted) return;
      setState(() {
        _supplier = InvoiceImportLogic.matchSupplier(
          invoice.vendor,
          _suppliers,
        );
        _vendor.text = _supplier?['name']?.toString() ?? invoice.vendor;
        _invoiceNumber.text = invoice.invoiceNumber;
        _invoiceDate = invoice.date;
        _printedTotal = invoice.totalPesewas;
        _lines = invoice.lines;
        _stage = _Stage.review;
      });
      HapticFeedback.mediumImpact();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _stage = _Stage.pick;
          _error = e.message;
        });
      }
    }
  }

  Future<List<Json>> _loadCatalogue() async {
    Future<dynamic> page(int n) =>
        _api.get('inventory/products', query: {'page': n, 'limit': 200});
    final first = await page(1);
    final rows = [...rowsFrom(first)];
    final meta = first is Map ? first['meta'] : null;
    final pages = meta is Map ? (meta['totalPages'] as num?)?.toInt() ?? 1 : 1;
    if (pages > 1) {
      final rest = await Future.wait([
        for (var n = 2; n <= pages && n <= 10; n++) page(n),
      ]);
      for (final r in rest) {
        rows.addAll(rowsFrom(r));
      }
    }
    return rows;
  }

  Future<void> _match(List<InvoiceLine> lines) async {
    final byId = {for (final p in _catalogue) '${p['id']}': p};
    Map<String, (String, String)> ai = const {};
    if (_catalogue.isNotEmpty) {
      try {
        final res = await _api.post(
          'ai/match-products',
          body: {
            'extractedItems': [for (final l in lines) l.description],
            'catalog': [
              for (final p in _catalogue)
                {'id': p['id'], 'name': '${p['name'] ?? ''}', 'sku': p['sku']},
            ],
          },
        );
        final matches = res is Map ? res['matches'] : null;
        ai = {
          for (final m in matches is List ? matches : const [])
            if (m is Map && m['matchedProductId'] != null)
              '${m['extractedName']}': (
                '${m['matchedProductId']}',
                '${m['confidence'] ?? 'low'}',
              ),
        };
      } on ApiException {
        // AI unavailable — the local matcher below still runs.
      }
    }
    for (final line in lines) {
      final hit = ai[line.description];
      var product = hit == null ? null : byId[hit.$1];
      var confidence = hit?.$2 == 'high'
          ? MatchConfidence.high
          : MatchConfidence.low;
      product ??= InvoiceImportLogic.matchProduct(line.description, _catalogue);
      if (product == null) continue;
      if (hit == null) confidence = MatchConfidence.low;
      _link(line, product, confidence);
    }
  }

  void _link(InvoiceLine line, Json product, MatchConfidence confidence) {
    line
      ..productId = '${product['id']}'
      ..productName = '${product['name'] ?? ''}'
      ..confidence = confidence;
    // Keep the shelf price the shop already charges; the invoice only tells
    // us the new cost. (The web wizard re-marks-up every matched product.)
    final shelf = (product['sellingPricePesewas'] as num?)?.toInt() ?? 0;
    if (shelf > 0) line.sellingPricePesewas = shelf;
  }

  // ── Step 3: review edits ────────────────────────────────────────────────

  Future<void> _editLine(InvoiceLine line) async {
    final result = await showModalBottomSheet<_LineEdit>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _LineEditorSheet(session: _session, line: line),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (result.remove) {
        _lines.remove(line);
        return;
      }
      line
        ..description = result.description
        ..quantity = result.quantity
        ..unitCostPesewas = result.unitCost
        ..sellingPricePesewas = result.selling
        ..batchNumber = result.batch;
      if (result.product != null) {
        _link(line, result.product!, MatchConfidence.high);
        line.sellingPricePesewas = result.selling;
      } else if (result.forceNew) {
        line
          ..productId = null
          ..productName = null
          ..confidence = MatchConfidence.none;
      }
    });
  }

  Future<void> _pickSupplier() async {
    final picked = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SupplierPicker(suppliers: _suppliers),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _supplier = picked.isEmpty ? null : picked;
      if (_supplier != null) _vendor.text = '${_supplier!['name']}';
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _invoiceDate ?? now,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      helpText: 'Invoice date',
    );
    if (picked != null) setState(() => _invoiceDate = picked);
  }

  // ── Step 4: commit ──────────────────────────────────────────────────────

  Future<void> _commit() async {
    final staff = _session.staff;
    final storeId = _session.activeStoreId ?? staff?.storeId ?? '';
    final invoiceNumber = _invoiceNumber.text.trim();
    String? problem;
    if (storeId.isEmpty) problem = 'No active branch — switch branch first.';
    if (_lines.isEmpty) problem = 'Add at least one line.';
    if (_lines.any((l) => l.quantity < 1)) {
      problem = 'Every line needs a quantity of at least 1.';
    }
    if (_supplier == null && _vendor.text.trim().isEmpty) {
      problem = 'Name the supplier.';
    }
    if (_supplier == null && staff?.canManageSuppliers != true) {
      problem =
          'Only a manager can add a new supplier. Pick an existing one, or '
          'ask a manager to add “${_vendor.text.trim()}” first.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    setState(() {
      _stage = _Stage.saving;
      _error = null;
    });
    void step(String text) {
      if (mounted) setState(() => _progress = text);
    }

    try {
      // 1. Supplier.
      if (_supplier == null) {
        step('Adding the supplier…');
        final created = await _api.post(
          'suppliers',
          body: {
            'name': InvoiceImportLogic.titleCase(_vendor.text.trim()),
            'code': InvoiceImportLogic.supplierCode(),
            'paymentTermsDays': 30,
          },
        );
        if (created is! Map || created['id'] == null) {
          throw ApiException('The supplier could not be created.');
        }
        _supplier = Map<String, dynamic>.from(created);
        _suppliers = [..._suppliers, _supplier!];
      }
      final supplierId = '${_supplier!['id']}';

      // 2. Duplicate invoice guard (the POST re-checks in its transaction).
      if (invoiceNumber.isNotEmpty) {
        step('Checking for a duplicate invoice…');
        final check = await _api
            .get(
              'suppliers/invoices/check',
              query: {'invoiceNumber': invoiceNumber, 'supplierId': supplierId},
            )
            .catchError((_) => null);
        if (check is Map && check['exists'] == true) {
          throw ApiException(
            'Invoice $invoiceNumber is already recorded for '
            '${_supplier!['name']}. Duplicate invoices are not allowed.',
          );
        }
      }

      // 3. Products: create the new ones, re-price matched ones only where
      //    the reviewer changed something.
      final byId = {for (final p in _catalogue) '${p['id']}': p};
      for (var i = 0; i < _lines.length; i++) {
        final line = _lines[i];
        step('Preparing products (${i + 1}/${_lines.length})…');
        if (line.isNew) {
          final created = await _api.post(
            'inventory/products',
            body: {
              'name': InvoiceImportLogic.titleCase(line.description),
              'sku': InvoiceImportLogic.newSku(line.description, i),
              'unit': 'piece',
              'packSize': 1,
              'costPricePesewas': line.unitCostPesewas,
              'sellingPricePesewas': line.sellingPricePesewas,
              'primarySupplierId': supplierId,
            },
          );
          if (created is! Map || created['id'] == null) {
            throw ApiException('Could not create “${line.description}”.');
          }
          line
            ..productId = '${created['id']}'
            ..productName = '${created['name'] ?? line.description}'
            ..createdForInvoice = true;
          _catalogue = [..._catalogue, Map<String, dynamic>.from(created)];
        } else if (!line.createdForInvoice) {
          final current = byId[line.productId];
          final sell = (current?['sellingPricePesewas'] as num?)?.toInt();
          final cost = (current?['costPricePesewas'] as num?)?.toInt();
          if (sell != line.sellingPricePesewas ||
              cost != line.unitCostPesewas) {
            await _api
                .put(
                  'inventory/products/${line.productId}',
                  body: {
                    'sellingPricePesewas': line.sellingPricePesewas,
                    'costPricePesewas': line.unitCostPesewas,
                  },
                )
                .catchError((_) => null);
          }
        }
      }

      // 4. Keep the photo with the invoice (best effort).
      String? imageUrl;
      if (_dataUrl != null) {
        step('Attaching the invoice photo…');
        try {
          final up = await _api.post(
            'uploads/image',
            body: {'base64Image': _dataUrl, 'folder': 'supplier-invoices'},
          );
          final url = up is Map ? '${up['url'] ?? ''}' : '';
          if (url.startsWith('http')) imageUrl = url;
        } on ApiException {
          // The invoice still books without its picture.
        }
      }

      // 5. Purchase order + invoice + payable.
      step('Recording the invoice…');
      final po = await _api.post(
        'suppliers/purchase-orders',
        body: {
          'supplierId': supplierId,
          'storeId': storeId,
          'ocrExtracted': true,
          if (invoiceNumber.isNotEmpty) 'invoiceNumber': invoiceNumber,
          if (_invoiceDate != null)
            'invoiceDate': PurchaseOrderRules.isoDate(_invoiceDate!),
          'invoiceTotalGhs':
              (_printedTotal > 0 ? _printedTotal : _linesTotal) / 100,
          'invoiceImageUrl': ?imageUrl,
          'items': [
            for (final line in _lines)
              {
                'productId': line.productId,
                'quantityOrdered': line.quantity,
                'unitCostPesewas': line.unitCostPesewas,
                if (line.batchNumber.isNotEmpty)
                  'batchNumber': line.batchNumber,
                'isNew': line.createdForInvoice,
              },
          ],
        },
      );
      final poMap = po is Map ? Map<String, dynamic>.from(po) : const {};
      _poNumber = '${poMap['poNumber'] ?? 'Purchase order'}';

      // 6. Receive the goods so stock lands now. The invoice is already
      //    saved; a failure here must not look like "not saved".
      final items = jsonList(poMap['items']);
      if (items.isNotEmpty) {
        step('Receiving stock…');
        try {
          await _api.post(
            'suppliers/purchase-orders/receive',
            body: {
              'purchaseOrderId': poMap['id'],
              'items': [
                for (final it in items)
                  {
                    'purchaseItemId': it['id'],
                    'quantityReceived': it['quantityOrdered'],
                    if ('${it['batchNumber'] ?? ''}'.isNotEmpty)
                      'batchNumber': it['batchNumber'],
                  },
              ],
            },
          );
        } on ApiException catch (e) {
          _receiveWarning =
              'Saved as $_poNumber, but receiving the stock failed '
              '(${e.message}). Receive it from the supplier’s purchase orders.';
        }
      }
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      setState(() => _stage = _Stage.done);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _stage = _Stage.review;
          _error = e.message;
        });
      }
    }
  }

  // ── UI ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _stage != _Stage.saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Import invoice'),
          leading: _stage == _Stage.saving ? const SizedBox.shrink() : null,
        ),
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          child: KeyedSubtree(
            key: ValueKey(_stage),
            child: switch (_stage) {
              _Stage.pick => _buildPick(context),
              _Stage.reading || _Stage.saving => _buildBusy(context),
              _Stage.review => _buildReview(context),
              _Stage.done => _buildDone(context),
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPick(BuildContext context) {
    final colors = context.jadeColors;
    return ListView(
      padding: ResponsiveLayout.listPadding(context),
      children: [
        const PageIntro(
          eyebrow: 'SUPPLIER INVOICE',
          title: 'Snap it, check it, stock it.',
          subtitle:
              'The invoice is read for you — supplier, lines, costs — then you '
              'confirm before anything is booked.',
        ),
        const SizedBox(height: 20),
        if (_error != null) ...[
          InlineError(message: _error!, title: 'That didn’t work'),
          const SizedBox(height: 16),
        ],
        _BigChoice(
          icon: Icons.photo_camera_outlined,
          title: 'Take a photo',
          subtitle: 'Lay the invoice flat in good light',
          onTap: () => _capture(ImageSource.camera),
        ),
        const SizedBox(height: 12),
        _BigChoice(
          icon: Icons.photo_library_outlined,
          title: 'Choose from photos',
          subtitle: 'A picture or screenshot you already have',
          onTap: () => _capture(ImageSource.gallery),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Icon(Icons.verified_user_outlined, size: 18, color: colors.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Nothing is saved until you press “Record invoice”.',
                style: TextStyle(color: colors.muted, fontSize: 13),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBusy(BuildContext context) {
    final colors = context.jadeColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_image != null)
              _ScanningImage(bytes: _image!, scanning: _stage == _Stage.reading)
            else
              const JadeIconBox(Icons.receipt_long_outlined, size: 72),
            const SizedBox(height: 26),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: Text(
                _progress,
                key: ValueKey(_progress),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: 160,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  color: colors.primary,
                ),
              ),
            ),
            if (_stage == _Stage.saving) ...[
              const SizedBox(height: 14),
              Text(
                'Keep the app open until this finishes.',
                style: TextStyle(color: colors.muted, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildReview(BuildContext context) {
    final colors = context.jadeColors;
    final newCount = _lines.where((l) => l.isNew).length;
    final mismatch =
        _printedTotal > 0 && (_printedTotal - _linesTotal).abs() > 100;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: ResponsiveLayout.listPadding(context),
            children: [
              if (_error != null) ...[
                InlineError(message: _error!, title: 'Not recorded yet'),
                const SizedBox(height: 14),
              ],
              Row(
                children: [
                  if (_image != null)
                    GestureDetector(
                      onTap: () => _showImage(context),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.memory(
                          _image!,
                          width: 64,
                          height: 84,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Check what was read',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_lines.length} lines · '
                          '${_lines.length - newCount} matched · $newCount new',
                          style: TextStyle(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SectionLabel('SUPPLIER'),
              Card(
                child: ListTile(
                  onTap: _pickSupplier,
                  leading: JadeIconBox(
                    _supplier == null
                        ? Icons.add_business_outlined
                        : Icons.local_shipping_outlined,
                    size: 40,
                    color: _supplier == null ? colors.warning : colors.primary,
                  ),
                  title: Text(
                    _supplier == null
                        ? (_vendor.text.isEmpty
                              ? 'Choose a supplier'
                              : _vendor.text)
                        : '${_supplier!['name']}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    _supplier == null
                        ? 'New supplier — will be added'
                        : 'Matched to your directory',
                  ),
                  trailing: const Text('Change'),
                ),
              ),
              if (_supplier == null) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _vendor,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'New supplier name',
                  ),
                ),
              ],
              const SectionLabel('INVOICE'),
              TextField(
                controller: _invoiceNumber,
                decoration: const InputDecoration(
                  labelText: 'Invoice number',
                  helperText:
                      'Used to block the same invoice being booked twice',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(
                  _invoiceDate == null
                      ? 'Set invoice date'
                      : 'Dated ${dayLabel(_invoiceDate!.toIso8601String())}',
                ),
              ),
              SectionLabel(
                'LINES',
                trailing: TextButton.icon(
                  onPressed: () async {
                    final line = InvoiceLine(
                      description: '',
                      quantity: 1,
                      unitCostPesewas: 0,
                      sellingPricePesewas: 0,
                    );
                    setState(() => _lines.add(line));
                    await _editLine(line);
                    if (mounted && line.description.isEmpty) {
                      setState(() => _lines.remove(line));
                    }
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add line'),
                ),
              ),
              for (final line in _lines)
                _LineCard(line: line, onTap: () => _editLine(line)),
              const SizedBox(height: 8),
              if (mismatch)
                InlineWarning(
                  title: 'Totals don’t agree',
                  message:
                      'The invoice prints ${money(_printedTotal)} but the lines '
                      'add up to ${money(_linesTotal)}. Check quantities and '
                      'unit costs (discounts and tax can explain a gap).',
                ),
              const SizedBox(height: 90),
            ],
          ),
        ),
        _CommitBar(
          total: _linesTotal,
          enabled: _lines.isNotEmpty,
          onCommit: _commit,
        ),
      ],
    );
  }

  Widget _buildDone(BuildContext context) {
    final colors = context.jadeColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.6, end: 1),
              duration: const Duration(milliseconds: 480),
              curve: Curves.elasticOut,
              builder: (context, s, child) =>
                  Transform.scale(scale: s, child: child),
              child: Icon(
                _receiveWarning == null
                    ? Icons.check_circle_rounded
                    : Icons.error_outline_rounded,
                size: 84,
                color: _receiveWarning == null
                    ? colors.primary
                    : colors.warning,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              _receiveWarning == null
                  ? 'Invoice booked & stock received'
                  : 'Invoice booked',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              '$_poNumber · ${_supplier?['name'] ?? ''} · ${money(_linesTotal)}',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.muted),
            ),
            if (_receiveWarning != null) ...[
              const SizedBox(height: 16),
              InlineWarning(
                title: 'Stock not received',
                message: _receiveWarning!,
              ),
            ],
            const SizedBox(height: 26),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  void _showImage(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: InteractiveViewer(
          maxScale: 5,
          child: Image.memory(_image!, fit: BoxFit.contain),
        ),
      ),
    );
  }
}

class _BigChoice extends StatelessWidget {
  const _BigChoice({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              JadeIconBox(icon, size: 52),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(color: context.jadeColors.muted),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

/// The invoice photo with a sweeping scan line while the OCR runs.
class _ScanningImage extends StatefulWidget {
  const _ScanningImage({required this.bytes, required this.scanning});

  final Uint8List bytes;
  final bool scanning;

  @override
  State<_ScanningImage> createState() => _ScanningImageState();
}

class _ScanningImageState extends State<_ScanningImage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.scanning && !MediaQuery.of(context).disableAnimations) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const w = 170.0;
    const h = 220.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        width: w,
        height: h,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(widget.bytes, fit: BoxFit.cover),
            if (widget.scanning)
              AnimatedBuilder(
                animation: _c,
                builder: (context, _) => Positioned(
                  left: 0,
                  right: 0,
                  top: h * Curves.easeInOut.transform(_c.value) - 20,
                  height: 40,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          JadeTheme.gold.withValues(alpha: 0),
                          JadeTheme.gold.withValues(alpha: 0.55),
                          JadeTheme.gold.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LineCard extends StatelessWidget {
  const _LineCard({required this.line, required this.onTap});

  final InvoiceLine line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final (label, color) = line.isNew
        ? ('New product', colors.warning)
        : line.confidence == MatchConfidence.high
        ? ('Matched', colors.primary)
        : ('Likely match — check', colors.warning);
    final margin = line.sellingPricePesewas > 0
        ? (line.sellingPricePesewas - line.unitCostPesewas) /
              line.sellingPricePesewas *
              100
        : null;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      line.description.isEmpty
                          ? 'Untitled line'
                          : line.description,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    money(line.lineTotalPesewas),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontFeatures: JadeTheme.tabularFigures,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '${line.quantity} × ${money(line.unitCostPesewas)}',
                    style: TextStyle(color: colors.muted, fontSize: 13),
                  ),
                  Text(
                    'sells ${money(line.sellingPricePesewas)}'
                    '${margin == null ? '' : ' · ${margin.toStringAsFixed(0)}% margin'}',
                    style: TextStyle(
                      color: margin != null && margin < 0
                          ? colors.danger
                          : colors.muted,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              if (!line.isNew && line.productName != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(Icons.link_rounded, size: 15, color: colors.muted),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        line.productName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.muted, fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CommitBar extends StatelessWidget {
  const _CommitBar({
    required this.total,
    required this.enabled,
    required this.onCommit,
  });

  final int total;
  final bool enabled;
  final VoidCallback onCommit;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Invoice total',
                      style: TextStyle(color: colors.muted, fontSize: 12),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        money(total),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: colors.primaryStrong,
                          fontFeatures: JadeTheme.tabularFigures,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                // The theme's full-width minimum cannot live inside a Row.
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                onPressed: enabled ? onCommit : null,
                icon: const Icon(Icons.inventory_rounded, size: 18),
                label: const Text('Record invoice'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LineEdit {
  const _LineEdit({
    required this.description,
    required this.quantity,
    required this.unitCost,
    required this.selling,
    required this.batch,
    this.product,
    this.forceNew = false,
  }) : remove = false;

  const _LineEdit.remove()
    : description = '',
      quantity = 0,
      unitCost = 0,
      selling = 0,
      batch = '',
      product = null,
      forceNew = false,
      remove = true;

  final String description;
  final int quantity;
  final int unitCost;
  final int selling;
  final String batch;
  final Json? product;
  final bool forceNew;
  final bool remove;
}

class _LineEditorSheet extends StatefulWidget {
  const _LineEditorSheet({required this.session, required this.line});

  final SessionController session;
  final InvoiceLine line;

  @override
  State<_LineEditorSheet> createState() => _LineEditorSheetState();
}

class _LineEditorSheetState extends State<_LineEditorSheet> {
  late final _description = TextEditingController(
    text: widget.line.description,
  );
  late final _qty = TextEditingController(text: '${widget.line.quantity}');
  late final _cost = TextEditingController(
    text: (widget.line.unitCostPesewas / 100).toStringAsFixed(2),
  );
  late final _sell = TextEditingController(
    text: (widget.line.sellingPricePesewas / 100).toStringAsFixed(2),
  );
  late final _batch = TextEditingController(text: widget.line.batchNumber);
  Json? _product;
  bool _forceNew = false;

  @override
  void dispose() {
    for (final c in [_description, _qty, _cost, _sell, _batch]) {
      c.dispose();
    }
    super.dispose();
  }

  int _pesewas(TextEditingController c) =>
      ((double.tryParse(c.text.trim().replaceAll(',', '')) ?? 0) * 100).round();

  Future<void> _link() async {
    final product = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ProductPickerSheet(session: widget.session),
    );
    if (product == null || !mounted) return;
    setState(() {
      _product = product;
      _forceNew = false;
      final shelf = (product['sellingPricePesewas'] as num?)?.toInt() ?? 0;
      if (shelf > 0) _sell.text = (shelf / 100).toStringAsFixed(2);
    });
  }

  void _save() {
    Navigator.pop(
      context,
      _LineEdit(
        description: _description.text.trim(),
        quantity: int.tryParse(_qty.text.trim()) ?? 0,
        unitCost: _pesewas(_cost),
        selling: _pesewas(_sell),
        batch: _batch.text.trim(),
        product: _product,
        forceNew: _forceNew,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final linkedName = _forceNew
        ? null
        : (_product?['name']?.toString() ?? widget.line.productName);
    return SheetScaffold(
      eyebrow: 'INVOICE LINE',
      title: widget.line.description.isEmpty
          ? 'New line'
          : widget.line.description,
      icon: Icons.edit_note_rounded,
      maxHeightFactor: 0.92,
      children: [
        TextField(
          controller: _description,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Description'),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _qty,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Quantity'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _cost,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Unit cost',
                  prefixText: 'GH₵ ',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _sell,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Selling price',
                  prefixText: 'GH₵ ',
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _batch,
                decoration: const InputDecoration(
                  labelText: 'Batch (optional)',
                ),
              ),
            ),
          ],
        ),
        const SectionLabel('CATALOGUE PRODUCT'),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.surfaceAlt,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(
                linkedName == null
                    ? Icons.fiber_new_outlined
                    : Icons.link_rounded,
                color: linkedName == null ? colors.warning : colors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  linkedName ?? 'A new product will be created',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _link,
                child: Text(linkedName == null ? 'Link existing' : 'Change'),
              ),
            ),
            if (linkedName != null) ...[
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() {
                    _forceNew = true;
                    _product = null;
                  }),
                  child: const Text('Make new'),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 18),
        FilledButton(onPressed: _save, child: const Text('Save line')),
        const SizedBox(height: 6),
        TextButton.icon(
          onPressed: () => Navigator.pop(context, const _LineEdit.remove()),
          icon: Icon(Icons.delete_outline, color: colors.danger, size: 18),
          label: Text('Remove line', style: TextStyle(color: colors.danger)),
        ),
      ],
    );
  }
}

class _SupplierPicker extends StatefulWidget {
  const _SupplierPicker({required this.suppliers});

  final List<Json> suppliers;

  @override
  State<_SupplierPicker> createState() => _SupplierPickerState();
}

class _SupplierPickerState extends State<_SupplierPicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = InvoiceImportLogic.normalize(_search.text);
    final rows = [
      for (final s in widget.suppliers)
        if (q.isEmpty ||
            InvoiceImportLogic.normalize('${s['name'] ?? ''}').contains(q))
          s,
    ];
    return SheetScaffold(
      eyebrow: 'SUPPLIER',
      title: 'Who sent this invoice?',
      icon: Icons.local_shipping_outlined,
      children: [
        JadeSearchField(
          controller: _search,
          hintText: 'Search suppliers',
          onChanged: (_) => setState(() {}),
          onSearch: (_) {},
        ),
        const SizedBox(height: 8),
        ListTile(
          leading: const Icon(Icons.add_business_outlined),
          title: const Text('A new supplier'),
          subtitle: const Text('Use the name read from the invoice'),
          onTap: () => Navigator.pop(context, <String, dynamic>{}),
        ),
        const Divider(),
        for (final s in rows.take(60))
          ListTile(
            title: Text('${s['name'] ?? ''}'),
            subtitle: s['isActive'] == false ? const Text('Inactive') : null,
            onTap: () => Navigator.pop(context, s),
          ),
        if (rows.isEmpty) const EmptyHint('No supplier matches that search.'),
      ],
    );
  }
}
