import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/product_images.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'purchasing_rules.dart';
import 'sheet_kit.dart';

/// Adds stock against a PO. Mirrors `POST /suppliers/purchase-orders/receive`:
/// one entry per line item, batches and the stock ledger are written by the
/// API inside a single transaction.
class ReceiveGoodsSheet extends StatefulWidget {
  const ReceiveGoodsSheet({
    super.key,
    required this.session,
    required this.purchaseOrderId,
    required this.items,
  });

  final SessionController session;
  final String purchaseOrderId;
  final List<Json> items;

  @override
  State<ReceiveGoodsSheet> createState() => _ReceiveGoodsSheetState();
}

class _ReceiveGoodsSheetState extends State<ReceiveGoodsSheet> {
  final _quantities = <String, TextEditingController>{};
  final _batches = <String, TextEditingController>{};
  final _expiry = <String, DateTime>{};
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final item in widget.items) {
      final id = '${item['id']}';
      final remaining = PurchaseOrderRules.remaining(item);
      _quantities[id] = TextEditingController(text: '$remaining');
      _batches[id] = TextEditingController(
        text: '${item['batchNumber'] ?? ''}',
      );
    }
  }

  @override
  void dispose() {
    for (final controller in [..._quantities.values, ..._batches.values]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final lines = <Map<String, dynamic>>[];
    for (final item in widget.items) {
      final id = '${item['id']}';
      final qty = int.tryParse(_quantities[id]?.text.trim() ?? '') ?? 0;
      if (qty <= 0) continue;
      final remaining = PurchaseOrderRules.remaining(item);
      if (qty > remaining) {
        setState(() => _error = 'You cannot receive more than is outstanding.');
        return;
      }
      lines.add({
        'purchaseItemId': id,
        'quantityReceived': qty,
        if ((_batches[id]?.text.trim() ?? '').isNotEmpty)
          'batchNumber': _batches[id]!.text.trim(),
        if (_expiry[id] != null)
          'expiryDate': PurchaseOrderRules.isoDate(_expiry[id]!),
      });
    }
    if (lines.isEmpty) {
      setState(() => _error = 'Enter at least one quantity to receive.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.session.api.post(
        'suppliers/purchase-orders/receive',
        body: {'purchaseOrderId': widget.purchaseOrderId, 'items': lines},
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.message;
        });
      }
    }
  }

  Future<void> _pickExpiry(String id) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiry[id] ?? now.add(const Duration(days: 365)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365 * 10)),
      helpText: 'Expiry date',
    );
    if (picked != null) setState(() => _expiry[id] = picked);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return SheetScaffold(
      eyebrow: 'GOODS RECEIVED',
      title: 'Receive against this PO',
      icon: Icons.local_shipping_outlined,
      maxHeightFactor: 0.92,
      children: [
        if (_error != null) ...[
          InlineError(message: _error!),
          const SizedBox(height: 14),
        ],
        Text(
          'Received quantities feed the stock ledger and FIFO batches. '
          'Leave a line at 0 if it did not arrive.',
          style: TextStyle(color: colors.muted, fontSize: 13, height: 1.45),
        ),
        const SizedBox(height: 14),
        for (final item in widget.items) _line(item, colors),
        const SizedBox(height: 6),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Receive goods'),
        ),
      ],
    );
  }

  Widget _line(Json item, JadeColors colors) {
    final id = '${item['id']}';
    final remaining = PurchaseOrderRules.remaining(item);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${item['name'] ?? 'Product'}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          Text(
            '${item['sku'] ?? 'No SKU'} · $remaining of '
            '${item['quantityOrdered'] ?? 0} outstanding',
            style: TextStyle(color: colors.muted, fontSize: 12),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _quantities[id],
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Quantity',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _batches[id],
                  decoration: const InputDecoration(
                    labelText: 'Batch (optional)',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _pickExpiry(id),
            icon: const Icon(Icons.event_outlined, size: 17),
            label: Text(
              _expiry[id] == null
                  ? 'Add expiry date (optional)'
                  : 'Expires ${dayLabel(_expiry[id]!.toIso8601String())}',
            ),
          ),
        ],
      ),
    );
  }
}

/// Records a payment against a PO. Mirrors `POST /purchase-orders/:id/pay`,
/// which also mirrors it onto the supplier invoice and the ledger.
class RecordPaymentSheet extends StatefulWidget {
  const RecordPaymentSheet({
    super.key,
    required this.session,
    required this.purchaseOrder,
  });

  final SessionController session;
  final Json purchaseOrder;

  @override
  State<RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends State<RecordPaymentSheet> {
  late final TextEditingController _amount;
  final _reference = TextEditingController();
  final _notes = TextEditingController();
  String _method = 'bank';
  bool _saving = false;
  String? _error;

  int get _balance =>
      (widget.purchaseOrder['balancePesewas'] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(text: (_balance / 100).toStringAsFixed(2));
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pesewas = PurchaseOrderRules.parsePesewas(_amount.text);
    if (pesewas == null || pesewas <= 0) {
      setState(() => _error = 'Enter the amount paid.');
      return;
    }
    if (pesewas > _balance) {
      setState(() => _error = 'A payment cannot exceed the balance.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.session.api.post(
        'suppliers/purchase-orders/${widget.purchaseOrder['id']}/pay',
        body: {
          'amountPesewas': pesewas,
          'paymentMethod': _method,
          if (_reference.text.trim().isNotEmpty)
            'reference': _reference.text.trim(),
          if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return SheetScaffold(
      eyebrow: 'SUPPLIER PAYMENT',
      title: 'Record a payment',
      icon: Icons.payments_outlined,
      maxHeightFactor: 0.92,
      children: [
        if (_error != null) ...[
          InlineError(message: _error!),
          const SizedBox(height: 14),
        ],
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.surfaceAlt,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'OUTSTANDING BALANCE',
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      money(_balance),
                      style: TextStyle(
                        color: colors.primaryStrong,
                        fontSize: 21.5,
                        fontWeight: FontWeight.w800,
                        fontFeatures: JadeTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: TextButton(
                  onPressed: () =>
                      _amount.text = (_balance / 100).toStringAsFixed(2),
                  child: const Text('Full'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Amount (GH₵)',
            prefixIcon: Icon(Icons.payments_outlined),
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _method,
          decoration: const InputDecoration(labelText: 'Method'),
          items: const [
            DropdownMenuItem(value: 'bank', child: Text('Bank transfer')),
            DropdownMenuItem(value: 'cash', child: Text('Cash')),
            DropdownMenuItem(value: 'momo', child: Text('Mobile money')),
            DropdownMenuItem(value: 'cheque', child: Text('Cheque')),
          ],
          onChanged: (value) => setState(() => _method = value ?? 'bank'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _reference,
          decoration: const InputDecoration(
            labelText: 'Reference (optional)',
            hintText: 'Bank slip or MoMo transaction id',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Notes (optional)'),
        ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Record payment'),
        ),
      ],
    );
  }
}

class _LineDraft {
  _LineDraft({
    required this.productId,
    required this.name,
    required this.sku,
    required this.quantity,
    required this.unitCost,
    required this.stock,
  });

  final String productId;
  final String name;
  final String sku;
  final int stock;
  final TextEditingController quantity;
  final TextEditingController unitCost;

  int get qty => int.tryParse(quantity.text.trim()) ?? 0;
  int get costPesewas => PurchaseOrderRules.parsePesewas(unitCost.text) ?? 0;
  int get lineTotal => qty * costPesewas;

  void dispose() {
    quantity.dispose();
    unitCost.dispose();
  }
}

/// Builds a purchase order from the phone: pick products from the catalogue,
/// set quantity and unit cost, optionally attach the supplier invoice number.
/// Mirrors `POST /suppliers/purchase-orders` (manager, owner, stock officer).
class NewPurchaseOrderSheet extends StatefulWidget {
  const NewPurchaseOrderSheet({
    super.key,
    required this.session,
    required this.supplierId,
    required this.supplierName,
  });

  final SessionController session;
  final String supplierId;
  final String supplierName;

  @override
  State<NewPurchaseOrderSheet> createState() => _NewPurchaseOrderSheetState();
}

class _NewPurchaseOrderSheetState extends State<NewPurchaseOrderSheet> {
  final _lines = <_LineDraft>[];
  final _invoiceNumber = TextEditingController();
  final _notes = TextEditingController();
  DateTime? _expectedDelivery;
  DateTime? _invoiceDate;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final line in _lines) {
      line.dispose();
    }
    _invoiceNumber.dispose();
    _notes.dispose();
    super.dispose();
  }

  int get _totalPesewas => _lines.fold(0, (sum, line) => sum + line.lineTotal);

  Future<void> _addProduct() async {
    final product = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ProductPickerSheet(
        session: widget.session,
        supplierId: widget.supplierId,
      ),
    );
    if (product == null || !mounted) return;
    final id = '${product['id']}';
    if (_lines.any((line) => line.productId == id)) return;
    final line = _LineDraft(
      productId: id,
      name: '${product['name'] ?? 'Product'}',
      sku: '${product['sku'] ?? ''}',
      stock:
          ((product['stockLevel'] ?? product['totalStock']) as num?)?.toInt() ??
          0,
      quantity: TextEditingController(text: '1'),
      unitCost: TextEditingController(
        text: (((product['costPricePesewas'] as num?) ?? 0) / 100)
            .toStringAsFixed(2),
      ),
    );
    line.quantity.addListener(_recalculate);
    line.unitCost.addListener(_recalculate);
    setState(() => _lines.add(line));
  }

  void _recalculate() => setState(() {});

  void _remove(_LineDraft line) {
    setState(() => _lines.remove(line));
    line.dispose();
  }

  Future<void> _pickDate({required bool delivery}) async {
    final now = DateTime.now();
    final current = delivery ? _expectedDelivery : _invoiceDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(now.year - 2),
      lastDate: now.add(const Duration(days: 365 * 3)),
      helpText: delivery ? 'Expected delivery' : 'Invoice date',
    );
    if (picked == null) return;
    setState(() {
      if (delivery) {
        _expectedDelivery = picked;
      } else {
        _invoiceDate = picked;
      }
    });
  }

  Future<void> _submit() async {
    final storeId =
        widget.session.activeStoreId ?? widget.session.staff?.storeId ?? '';
    if (storeId.isEmpty) {
      setState(
        () => _error = 'No active branch — switch branch and try again.',
      );
      return;
    }
    final valid = _lines.where((line) => line.qty > 0).toList();
    if (valid.isEmpty) {
      setState(() => _error = 'Add at least one product with a quantity.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final invoiceNumber = _invoiceNumber.text.trim();
    if (invoiceNumber.isNotEmpty) {
      // `GET /suppliers/invoices/check` is the friendly pass; the POST itself
      // still refuses a duplicate inside its transaction.
      try {
        final check = await widget.session.api.get(
          'suppliers/invoices/check',
          query: {
            'invoiceNumber': invoiceNumber,
            'supplierId': widget.supplierId,
          },
        );
        if (check is Map && check['exists'] == true) {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _error =
                'Invoice $invoiceNumber is already recorded for this supplier.';
          });
          return;
        }
      } catch (_) {
        // Offline or forbidden — let the POST give the authoritative answer.
      }
    }
    try {
      final poBody = <String, dynamic>{
        'supplierId': widget.supplierId,
        'storeId': storeId,
        'items': [
          for (final line in valid)
            {
              'productId': line.productId,
              'quantityOrdered': line.qty,
              'unitCostPesewas': line.costPesewas,
            },
        ],
        if (_expectedDelivery != null)
          'expectedDeliveryDate': PurchaseOrderRules.isoDate(
            _expectedDelivery!,
          ),
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        if (_invoiceNumber.text.trim().isNotEmpty) ...{
          'invoiceNumber': _invoiceNumber.text.trim(),
          if (_invoiceDate != null)
            'invoiceDate': PurchaseOrderRules.isoDate(_invoiceDate!),
        },
      };
      final result = await widget.session.api.postWithDraft(
        'suppliers/purchase-orders',
        body: poBody,
        kind: 'New purchase order (${widget.supplierName})',
      );
      if (!mounted) return;
      if (result == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'You\'re offline — PO saved as draft and will be sent on reconnect.',
            ),
          ),
        );
      }
      Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return SheetScaffold(
      eyebrow: 'NEW PURCHASE ORDER',
      title: widget.supplierName,
      icon: Icons.post_add_outlined,
      maxHeightFactor: 0.94,
      children: [
        if (_error != null) ...[
          InlineError(message: _error!),
          const SizedBox(height: 14),
        ],
        SectionLabel('LINE ITEMS'),
        if (_lines.isEmpty)
          EmptyHint('No products yet — add what this supplier is bringing.'),
        for (final line in _lines)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            decoration: BoxDecoration(
              color: colors.surfaceAlt,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            line.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${line.sku.isEmpty ? 'No SKU' : line.sku} · '
                            '${line.stock} in stock',
                            style: TextStyle(color: colors.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove line',
                      onPressed: () => _remove(line),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: colors.muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: line.quantity,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Quantity',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: line.unitCost,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Unit cost (GH₵)',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  line.lineTotal > 0 ? money(line.lineTotal) : '—',
                  style: TextStyle(
                    color: colors.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    fontFeatures: JadeTheme.tabularFigures,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          onPressed: _addProduct,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add product'),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: Text(
            'Total ${money(_totalPesewas)}',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: colors.primaryStrong,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
        ),
        SectionLabel('DELIVERY & INVOICE'),
        OutlinedButton.icon(
          onPressed: () => _pickDate(delivery: true),
          icon: const Icon(Icons.local_shipping_outlined, size: 18),
          label: Text(
            _expectedDelivery == null
                ? 'Expected delivery (optional)'
                : 'Expected ${dayLabel(_expectedDelivery!.toIso8601String())}',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _invoiceNumber,
          decoration: const InputDecoration(
            labelText: 'Supplier invoice number (optional)',
            helperText: 'Records the invoice and its payable in one step',
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _pickDate(delivery: false),
          icon: const Icon(Icons.receipt_long_outlined, size: 18),
          label: Text(
            _invoiceDate == null
                ? 'Invoice date (optional)'
                : 'Invoiced ${dayLabel(_invoiceDate!.toIso8601String())}',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Notes (optional)'),
        ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Create purchase order'),
        ),
      ],
    );
  }
}

/// Searchable product catalogue, used when a PO is built on the phone. When
/// the supplier is known the picker opens on the products that supplier has
/// actually delivered before, so a repeat order is two taps.
class ProductPickerSheet extends StatefulWidget {
  const ProductPickerSheet({super.key, required this.session, this.supplierId});

  final SessionController session;
  final String? supplierId;

  @override
  State<ProductPickerSheet> createState() => _ProductPickerSheetState();
}

class _ProductPickerSheetState extends State<ProductPickerSheet> {
  final _search = TextEditingController();
  List<Json> _catalogue = const [];
  List<Json> _supplierRows = const [];
  bool _supplierLoaded = false;
  bool _supplierOnly = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.session.api.get(
        'inventory/products',
        query: {
          'limit': 25,
          if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
        },
      );
      if (!mounted) return;
      setState(() {
        _catalogue = rowsFrom(raw);
        _loading = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    }
    // `GET /suppliers/:id/products` is the only way to know what this supplier
    // actually brought — it unions PO lines with their stock batches.
    final supplierId = widget.supplierId;
    if (supplierId == null || _supplierLoaded) return;
    try {
      final owned = await widget.session.api.get(
        'suppliers/$supplierId/products',
      );
      if (!mounted) return;
      setState(() {
        _supplierRows = rowsFrom(owned);
        _supplierLoaded = true;
        _supplierOnly = _supplierRows.isNotEmpty;
      });
    } catch (_) {
      // The catalogue still works; the supplier filter just stays hidden.
    }
  }

  List<Json> get _visible {
    if (!_supplierOnly) return _catalogue;
    final needle = _search.text.trim().toLowerCase();
    if (needle.isEmpty) return _supplierRows;
    return _supplierRows.where((row) {
      final haystack = [
        row['name'],
        row['sku'],
        row['manufacturer'],
      ].whereType<String>().join(' ').toLowerCase();
      return haystack.contains(needle);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final size = MediaQuery.sizeOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final available = math.max(0.0, size.height - keyboard);
    // With the keyboard up every pixel above it counts, so use the whole space
    // that is left instead of a fixed 86% slice; otherwise keep the 86% cap.
    final height = keyboard > 0 ? available : available * 0.86;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: SizedBox(
          height: height,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 10, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Add a product',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
                child: JadeSearchField(
                  controller: _search,
                  hintText: 'Search name, SKU or brand',
                  onChanged: (_) => setState(() {}),
                  onSearch: (_) => _load(),
                ),
              ),
              if (widget.supplierId != null && _supplierLoaded)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilterChip(
                      label: Text('This supplier (${_supplierRows.length})'),
                      selected: _supplierOnly,
                      visualDensity: VisualDensity.compact,
                      onSelected: _supplierRows.isEmpty
                          ? null
                          : (value) => setState(() => _supplierOnly = value),
                    ),
                  ),
                ),
              Expanded(
                child: _loading
                    ? const LoadingState(label: 'Loading suppliers…')
                    : _error != null
                    ? ListView(
                        padding: const EdgeInsets.all(22),
                        children: [
                          InlineError(message: _error!, onRetry: _load),
                        ],
                      )
                    : Builder(
                        builder: (context) {
                          final rows = _visible;
                          return ListView.separated(
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
                            itemCount: rows.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final row = rows[index];
                              final stock =
                                  ((row['stockLevel'] ?? row['totalStock'])
                                          as num?)
                                      ?.toInt() ??
                                  0;
                              return Material(
                                color: colors.surface,
                                clipBehavior: Clip.antiAlias,
                                shape: RoundedRectangleBorder(
                                  side: BorderSide(color: colors.line),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: ListTile(
                                  onTap: () => Navigator.pop(context, row),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  leading: ProductImage(
                                    row: row,
                                    width: 44,
                                    height: 44,
                                    borderRadius: 12,
                                    cacheWidth: 120,
                                  ),
                                  title: Text(
                                    '${row['name'] ?? 'Product'}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${row['sku'] ?? 'No SKU'} · $stock in stock · '
                                    'cost ${money(row['costPricePesewas'])}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
