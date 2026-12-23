import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/offline_banner.dart';
import '../../core/product_images.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'purchase_order_forms.dart';
import 'purchase_order_sheet.dart';
import 'purchasing_rules.dart';
import 'sheet_kit.dart';

// DetailRow, SectionLabel, HeroStat and SheetScaffold live in sheet_kit so the
// purchasing sheets share the exact same chrome.
export 'sheet_kit.dart';

/// Opens the drill-down sheet for a management row. Every module gets a
/// detail-first experience: the row tap shows the record, and editing is an
/// action inside the sheet rather than the first thing that happens.
Future<void> openManagementDetail({
  required BuildContext context,
  required SessionController session,
  required String endpoint,
  required Json row,
  VoidCallback? onEdit,
  VoidCallback? onDelete,
  VoidCallback? onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => switch (endpoint) {
      'inventory/products' => ProductDetailSheet(
        row: row,
        session: session,
        onEdit: onEdit,
        onDelete: onDelete,
      ),
      'suppliers' => SupplierDetailSheet(
        row: row,
        session: session,
        onEdit: onEdit,
        onDelete: onDelete,
        onChanged: onChanged,
      ),
      'staff' => StaffDetailSheet(
        row: row,
        session: session,
        onEdit: onEdit,
        onDelete: onDelete,
      ),
      'expenses' => ExpenseDetailSheet(row: row, session: session),
      _ => GenericDetailSheet(row: row, session: session),
    },
  );
}

// ---------------------------------------------------------------------------
// Product detail
// ---------------------------------------------------------------------------

class ProductDetailSheet extends StatefulWidget {
  const ProductDetailSheet({
    super.key,
    required this.row,
    required this.session,
    this.onEdit,
    this.onDelete,
  });

  final Json row;
  final SessionController session;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  State<ProductDetailSheet> createState() => _ProductDetailSheetState();
}

class _ProductDetailSheetState extends State<ProductDetailSheet> {
  /// One ledger page. The API accepts up to 100; 20 keeps the first paint light
  /// while still filling a phone sheet, and "Load older movements" walks back
  /// through the rest of the product's history.
  static const _ledgerPageSize = 20;

  Json? _full;
  List<Json> _movements = const [];
  bool _ledgerLoading = true;
  bool _movementsFailed = false;
  int _ledgerPage = 0;
  int _ledgerTotal = 0;
  bool _ledgerLoadingMore = false;
  bool _ledgerLoadMoreFailed = false;

  bool get _hasMoreMovements => _movements.length < _ledgerTotal;

  @override
  void initState() {
    super.initState();
    _load();
  }

  int _movementsTotalFrom(dynamic raw, int fallback) {
    if (raw is Map) {
      final top = raw['total'];
      if (top is num) return top.toInt();
      final meta = raw['meta'];
      if (meta is Map && meta['total'] is num) {
        return (meta['total'] as num).toInt();
      }
    }
    return fallback;
  }

  Future<void> _load() async {
    final id = widget.row['id'];
    if (id == null) return;
    // `GET inventory/products/:id` is the bare catalogue row — it carries no
    // stock. Quantity on hand comes from the branch's stock_item, read live so
    // the sheet never shows a figure older than the list it was opened from.
    const failed = #failed;
    Future<dynamic> soft(String path) =>
        widget.session.api.get(path).catchError((_) => failed);
    final results = await Future.wait<dynamic>([
      soft('inventory/products/$id'),
      soft('inventory/movements/$id?page=1&limit=$_ledgerPageSize'),
      soft('inventory/stock/$id'),
    ]);
    if (!mounted) return;
    setState(() {
      final full = results[0] is Map
          ? Map<String, dynamic>.from(results[0] as Map)
          : <String, dynamic>{};
      final stock = results[2];
      if (stock is Map && stock['quantityOnHand'] is num) {
        full['stockLevel'] = stock['quantityOnHand'];
      } else if (stock == null) {
        // No stock_item row at this branch means nothing has ever been
        // received here — zero, not "unknown".
        full['stockLevel'] = 0;
      }
      if (full.isNotEmpty) _full = full;
      _movementsFailed = results[1] == failed;
      final raw = results[1];
      final rows = _movementsFailed ? const <Json>[] : rowsFrom(raw);
      _movements = rows;
      _ledgerPage = 1;
      _ledgerTotal = _movementsFailed
          ? 0
          : _movementsTotalFrom(raw, rows.length);
      _ledgerLoadingMore = false;
      _ledgerLoadMoreFailed = false;
      _ledgerLoading = false;
    });
  }

  /// Appends the next page of the ledger. Failure leaves what is already on
  /// screen untouched and offers a retry instead of collapsing the list.
  Future<void> _loadMoreMovements() async {
    if (_ledgerLoadingMore || !_hasMoreMovements) return;
    final id = widget.row['id'];
    if (id == null) return;
    setState(() {
      _ledgerLoadingMore = true;
      _ledgerLoadMoreFailed = false;
    });
    try {
      final raw = await widget.session.api.get(
        'inventory/movements/$id',
        query: {'page': _ledgerPage + 1, 'limit': _ledgerPageSize},
      );
      if (!mounted) return;
      final next = rowsFrom(raw);
      final seen = {for (final mv in _movements) '${mv['id']}'};
      final fresh = [
        for (final mv in next)
          if (!seen.contains('${mv['id']}')) mv,
      ];
      setState(() {
        _movements = [..._movements, ...fresh];
        _ledgerPage += 1;
        final total = _movementsTotalFrom(raw, _ledgerTotal + next.length);
        // An empty (or all-duplicate) page means the walk is over, even if the
        // server's total says otherwise — never leave a button that loops.
        final exhausted = next.isEmpty || fresh.isEmpty;
        _ledgerTotal = exhausted || total < _movements.length
            ? _movements.length
            : total;
        _ledgerLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _ledgerLoadingMore = false;
        _ledgerLoadMoreFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final row = {...widget.row, ...?_full};
    final stock = row['stockLevel'] ?? row['totalStock'] ?? 0;
    final reorder = row['reorderPoint'] is num ? row['reorderPoint'] as num : 0;
    final low = stock is num && stock <= reorder;
    final margin =
        row['sellingPricePesewas'] is num &&
            row['costPricePesewas'] is num &&
            (row['sellingPricePesewas'] as num) > 0
        ? (((row['sellingPricePesewas'] as num) -
                      (row['costPricePesewas'] as num)) /
                  (row['sellingPricePesewas'] as num) *
                  100)
              .toStringAsFixed(1)
        : null;

    return SheetScaffold(
      eyebrow: 'PRODUCT RECORD',
      title: '${row['name'] ?? 'Product'}',
      icon: Icons.inventory_2_outlined,
      leading: ProductImage(
        row: row,
        width: 52,
        height: 52,
        borderRadius: 14,
        cacheWidth: 160,
      ),
      children: [
        OfflineBanner(
          api: widget.session.api,
          compact: true,
          margin: const EdgeInsets.only(bottom: 10),
        ),
        if (low)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InlineWarning(
              title: stock == 0 ? 'Out of stock at this branch' : 'Low stock',
              message:
                  '$stock units on hand against a reorder floor of $reorder. '
                  'Figures are for ${widget.session.activeStoreName ?? 'the active branch'} only.',
            ),
          ),
        Row(
          children: [
            HeroStat(
              label: 'Selling price',
              value: money(row['sellingPricePesewas']),
              icon: Icons.sell_outlined,
            ),
            const SizedBox(width: 10),
            HeroStat(
              label: 'Units in stock',
              value: '$stock',
              icon: Icons.inventory_outlined,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            HeroStat(
              label: 'Cost price',
              value: money(row['costPricePesewas']),
              icon: Icons.payments_outlined,
            ),
            const SizedBox(width: 10),
            HeroStat(
              label: 'Gross margin',
              value: margin != null ? '$margin%' : '—',
              icon: Icons.percent_rounded,
            ),
          ],
        ),
        const SectionLabel('IDENTITY'),
        DetailRow(label: 'SKU', value: '${row['sku'] ?? ''}'),
        DetailRow(label: 'Barcode', value: '${row['barcode'] ?? ''}'),
        DetailRow(label: 'Brand', value: '${row['manufacturer'] ?? ''}'),
        DetailRow(
          label: 'Type',
          value: '${row['type'] ?? ''}'.replaceAll('_', ' '),
        ),
        DetailRow(label: 'Reorder level', value: '$reorder units'),
        DetailRow(label: 'Product ID', value: '${row['id'] ?? ''}'),
        if ('${row['description'] ?? ''}'.trim().isNotEmpty) ...[
          const SectionLabel('DESCRIPTION'),
          Text(
            '${row['description']}',
            style: TextStyle(color: colors.muted, height: 1.5, fontSize: 14),
          ),
        ],
        SectionLabel(
          'STOCK LEDGER',
          trailing: _ledgerLoading || _movementsFailed || _ledgerTotal == 0
              ? null
              : Text(
                  '${_movements.length} of $_ledgerTotal',
                  style: TextStyle(
                    color: colors.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    fontFeatures: JadeTheme.tabularFigures,
                  ),
                ),
        ),
        if (_ledgerLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_movementsFailed)
          const InlineWarning(
            title: 'Stock movements unavailable',
            message:
                'The ledger for this product could not be loaded right now.',
          )
        else if (_movements.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No movements recorded for this product yet.',
              style: TextStyle(color: colors.muted, fontSize: 14),
            ),
          )
        else ...[
          for (final mv in _movements) _MovementTile(mv: mv),
          if (_hasMoreMovements ||
              _ledgerLoadingMore ||
              _ledgerLoadMoreFailed) ...[
            if (_ledgerLoadMoreFailed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Older movements could not be loaded. Check your connection and try again.',
                  style: TextStyle(color: colors.danger, fontSize: 12),
                ),
              ),
            OutlinedButton.icon(
              onPressed: _ledgerLoadingMore ? null : _loadMoreMovements,
              icon: _ledgerLoadingMore
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.history_rounded, size: 18),
              label: Text(
                _ledgerLoadingMore
                    ? 'Loading older movements…'
                    : _ledgerLoadMoreFailed
                    ? 'Retry older movements'
                    : 'Load older movements',
              ),
            ),
          ] else if (_movements.length > _ledgerPageSize)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Center(
                child: Text(
                  'All ${_movements.length} movements loaded',
                  style: TextStyle(color: colors.muted, fontSize: 12),
                ),
              ),
            ),
        ],
        sheetActions(context, onEdit: widget.onEdit, onDelete: widget.onDelete),
      ],
    );
  }
}

class _MovementTile extends StatelessWidget {
  const _MovementTile({required this.mv});
  final Json mv;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final type = '${mv['type'] ?? 'movement'}'.replaceAll('_', ' ');
    final before = mv['quantityBefore'] ?? mv['quantity_before'];
    final after = mv['quantityAfter'] ?? mv['quantity_after'];
    final delta = before is num && after is num ? after - before : null;
    final positive = (delta ?? 0) >= 0;
    final actor =
        mv['performedByName'] ?? mv['performed_by_name'] ?? mv['staffName'];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            positive ? Icons.south_west_rounded : Icons.north_east_rounded,
            size: 16,
            color: positive ? colors.primary : colors.danger,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  type,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${dateTimeLabel(mv['createdAt'] ?? mv['created_at'])}'
                  '${actor != null ? ' · $actor' : ''}',
                  style: TextStyle(color: colors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          Text(
            '${positive ? '+' : ''}${delta ?? '—'}  →  ${after ?? '?'}',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: positive ? colors.primary : colors.danger,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Supplier detail
// ---------------------------------------------------------------------------

class SupplierDetailSheet extends StatefulWidget {
  const SupplierDetailSheet({
    super.key,
    required this.row,
    required this.session,
    this.onEdit,
    this.onDelete,
    this.onChanged,
  });

  final Json row;
  final SessionController session;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  /// Fired after a purchase order, receipt, payment or invoice changes here so
  /// the directory behind the sheet refetches instead of showing stale money.
  final VoidCallback? onChanged;

  @override
  State<SupplierDetailSheet> createState() => _SupplierDetailSheetState();
}

class _SupplierDetailSheetState extends State<SupplierDetailSheet> {
  late Json _row = widget.row;
  List<Json> _pos = const [];
  List<Json> _products = const [];
  List<Json> _invoices = const [];
  bool _loading = true;
  String? _error;
  bool _partialFailure = false;

  /// Server-side paging for the two lists the API paginates
  /// (`purchase-orders`, `invoices`); products come back whole and expand
  /// client-side instead.
  static const _listPageSize = 15;
  int _poPage = 1;
  int _poTotalPages = 1;
  int _poTotal = 0;
  bool _poLoadingMore = false;
  int _invPage = 1;
  int _invTotalPages = 1;
  int _invTotal = 0;
  bool _invLoadingMore = false;
  bool _productsExpanded = false;

  String get _id => '${widget.row['id']}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Each read degrades on its own: a queue this role cannot see must not
  /// blank the whole supplier record.
  Future<void> _load() async {
    Future<dynamic> safe(Future<dynamic> call) async {
      try {
        return await call;
      } catch (_) {
        return null;
      }
    }

    final results = await Future.wait<dynamic>([
      safe(widget.session.api.get('suppliers/$_id')),
      safe(
        widget.session.api.get(
          'suppliers/$_id/purchase-orders',
          query: {'page': 1, 'limit': _listPageSize},
        ),
      ),
      safe(widget.session.api.get('suppliers/$_id/products')),
      safe(
        widget.session.api.get(
          'suppliers/$_id/invoices',
          query: {'page': 1, 'limit': _listPageSize},
        ),
      ),
    ]);
    if (!mounted) return;
    setState(() {
      final detail = results[0];
      if (detail is Map) {
        _row = {...widget.row, ...Map<String, dynamic>.from(detail)};
      }
      final failures = results.where((result) => result == null).length;
      _error = failures == results.length
          ? 'Could not reach this supplier right now.'
          : null;
      _partialFailure = failures > 0 && failures < results.length;
      _pos = rowsFrom(results[1]);
      _products = rowsFrom(results[2]);
      _invoices = rowsFrom(results[3]);
      _poPage = 1;
      _poTotalPages = _meta(results[1])['totalPages'] ?? 1;
      _poTotal = _meta(results[1])['total'] ?? 0;
      _invPage = 1;
      _invTotalPages = _meta(results[3])['totalPages'] ?? 1;
      _invTotal = _meta(results[3])['total'] ?? 0;
      _productsExpanded = false;
      _loading = false;
    });
  }

  /// `paginate()` wraps rows as `{data, meta:{page,totalPages,total}}`;
  /// older/flat payloads just report a single page.
  Map<String, int> _meta(dynamic raw) {
    if (raw is Map && raw['meta'] is Map) {
      final meta = Map<String, dynamic>.from(raw['meta'] as Map);
      return {
        'totalPages': (meta['totalPages'] as num?)?.toInt() ?? 1,
        'total': (meta['total'] as num?)?.toInt() ?? 0,
      };
    }
    return const {'totalPages': 1, 'total': 0};
  }

  Future<void> _loadMorePos() async {
    if (_poLoadingMore || _poPage >= _poTotalPages) return;
    setState(() => _poLoadingMore = true);
    try {
      final raw = await widget.session.api.get(
        'suppliers/$_id/purchase-orders',
        query: {'page': _poPage + 1, 'limit': _listPageSize},
      );
      if (!mounted) return;
      setState(() {
        _pos = [..._pos, ...rowsFrom(raw)];
        _poPage += 1;
        _poTotalPages = _meta(raw)['totalPages'] ?? _poTotalPages;
        _poLoadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _poLoadingMore = false);
    }
  }

  Future<void> _loadMoreInvoices() async {
    if (_invLoadingMore || _invPage >= _invTotalPages) return;
    setState(() => _invLoadingMore = true);
    try {
      final raw = await widget.session.api.get(
        'suppliers/$_id/invoices',
        query: {'page': _invPage + 1, 'limit': _listPageSize},
      );
      if (!mounted) return;
      setState(() {
        _invoices = [..._invoices, ...rowsFrom(raw)];
        _invPage += 1;
        _invTotalPages = _meta(raw)['totalPages'] ?? _invTotalPages;
        _invLoadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _invLoadingMore = false);
    }
  }

  num get _outstanding {
    // The supplier detail carries the true all-PO balance; the loaded-page
    // fold is only a fallback for payloads without it.
    final server = pickAmount(_row, const ['outstandingPesewas']);
    if (server != null) return server;
    return _pos.fold<num>(
      0,
      (sum, po) => sum + (pickAmount(po, const ['balancePesewas']) ?? 0),
    );
  }

  bool get _canRaise => widget.session.staff?.canRaisePurchaseOrders == true;

  Future<void> _openPurchaseOrder(Json po) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => PurchaseOrderSheet(
        session: widget.session,
        purchaseOrder: po,
        supplierName: '${_row['name'] ?? 'Supplier'}',
        onChanged: () {
          widget.onChanged?.call();
          _load();
        },
      ),
    );
  }

  Future<void> _newPurchaseOrder() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => NewPurchaseOrderSheet(
        session: widget.session,
        supplierId: _id,
        supplierName: '${_row['name'] ?? 'Supplier'}',
      ),
    );
    if (saved == true) {
      widget.onChanged?.call();
      _load();
    }
  }

  Future<void> _openProduct(Json product) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ProductDetailSheet(row: product, session: widget.session),
    );
  }

  Future<void> _deleteInvoice(Json invoice) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this invoice?'),
        content: const Text(
          'The receipt is reversed out of stock, the payable leaves the ledger '
          'and any product this invoice created is removed. The API refuses if '
          'that stock has already been sold.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.jadeColors.danger,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete invoice'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    try {
      await widget.session.api.delete('suppliers/invoices/${invoice['id']}');
      if (!mounted) return;
      widget.onChanged?.call();
      _load();
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  /// `DELETE /suppliers/:id` only flips `is_active`, so reactivating is a
  /// plain update with the flag back on.
  Future<void> _reactivate() async {
    try {
      await widget.session.api.put('suppliers/$_id', body: {'isActive': true});
      if (!mounted) return;
      widget.onChanged?.call();
      _load();
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final row = _row;
    final active = row['isActive'] != false;
    final canManage = widget.session.staff?.canManageSuppliers == true;
    final canDeleteInvoice =
        widget.session.staff?.canApprovePurchaseOrders == true;
    return SheetScaffold(
      eyebrow: 'SUPPLIER RECORD',
      title: '${row['name'] ?? 'Supplier'}',
      icon: Icons.local_shipping_outlined,
      children: [
        OfflineBanner(
          api: widget.session.api,
          compact: true,
          margin: const EdgeInsets.only(bottom: 10),
        ),
        Row(
          children: [
            StatusChip(status: active ? 'active' : 'inactive'),
            if ('${row['code'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                '${row['code']}',
                style: TextStyle(
                  color: colors.muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          InlineError(message: _error!, onRetry: _load),
        ] else if (_partialFailure) ...[
          const SizedBox(height: 12),
          const InlineWarning(
            title: 'Some sections could not be loaded',
            message: 'Offline or the server did not answer — the lists below may be incomplete.',
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            HeroStat(
              label: 'Purchase orders',
              value: _loading
                  ? '…'
                  : (_poTotal > 0 ? '$_poTotal' : '${_pos.length}'),
              icon: Icons.receipt_long_outlined,
            ),
            const SizedBox(width: 10),
            HeroStat(
              label: 'Products supplied',
              value: _loading ? '…' : '${_products.length}',
              icon: Icons.inventory_2_outlined,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            HeroStat(
              label: 'Outstanding',
              value: _loading ? '…' : money(_outstanding),
              icon: Icons.account_balance_wallet_outlined,
            ),
            const SizedBox(width: 10),
            HeroStat(
              label: 'Invoices',
              value: _loading
                  ? '…'
                  : (_invTotal > 0 ? '$_invTotal' : '${_invoices.length}'),
              icon: Icons.description_outlined,
            ),
          ],
        ),
        const SectionLabel('CONTACT'),
        DetailRow(label: 'Contact', value: '${row['contactPerson'] ?? ''}'),
        DetailRow(label: 'Phone', value: '${row['phone'] ?? ''}'),
        DetailRow(label: 'Email', value: '${row['email'] ?? ''}'),
        DetailRow(label: 'Address', value: '${row['address'] ?? ''}'),
        DetailRow(label: 'City', value: '${row['city'] ?? ''}'),
        DetailRow(label: 'Country', value: '${row['country'] ?? ''}'),
        const SectionLabel('COMMERCIAL'),
        DetailRow(
          label: 'Terms',
          value: row['paymentTermsDays'] != null
              ? '${row['paymentTermsDays']} days'
              : '',
        ),
        DetailRow(
          label: 'Credit limit',
          value: money(pickAmount(row, const ['creditLimitPesewas'])),
        ),
        DetailRow(label: 'Tax ID', value: '${row['taxId'] ?? ''}'),
        DetailRow(label: 'Catalogue', value: '${row['catalogueUrl'] ?? ''}'),
        SectionLabel('PRODUCTS SUPPLIED'),
        if (_loading)
          const _SheetLoader()
        else if (_products.isEmpty)
          const EmptyHint('No products are linked to this supplier yet.')
        else ...[
          for (final product in _productsExpanded
              ? _products
              : _products.take(12))
            _SupplierProductTile(
              product: product,
              onTap: () => _openProduct(product),
            ),
          if (_products.length > 12)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _productsExpanded = !_productsExpanded),
                icon: Icon(
                  _productsExpanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 18,
                ),
                label: Text(
                  _productsExpanded
                      ? 'Show less'
                      : 'Show all ${_products.length} products',
                ),
              ),
            ),
        ],
        SectionLabel(
          'PURCHASE ORDERS',
          trailing: _canRaise
              ? TextButton.icon(
                  onPressed: _newPurchaseOrder,
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('New PO'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                )
              : null,
        ),
        if (_loading)
          const _SheetLoader()
        else if (_pos.isEmpty)
          const EmptyHint('No purchase orders with this supplier yet.')
        else ...[
          for (final po in _pos)
            _SupplierPoTile(po: po, onTap: () => _openPurchaseOrder(po)),
          if (_poPage < _poTotalPages)
            _ListLoadMore(
              loading: _poLoadingMore,
              label: 'Show older purchase orders',
              onPressed: _loadMorePos,
            ),
        ],
        SectionLabel('INVOICES'),
        if (_loading)
          const _SheetLoader()
        else if (_invoices.isEmpty)
          const EmptyHint('No supplier invoices recorded yet.')
        else ...[
          for (final invoice in _invoices)
            _SupplierInvoiceTile(
              invoice: invoice,
              onDelete:
                  canDeleteInvoice &&
                      ((invoice['paidAmountPesewas'] as num?) ?? 0) <= 0
                  ? () => _deleteInvoice(invoice)
                  : null,
            ),
          if (_invPage < _invTotalPages)
            _ListLoadMore(
              loading: _invLoadingMore,
              label: 'Show older invoices',
              onPressed: _loadMoreInvoices,
            ),
        ],
        if ('${row['notes'] ?? ''}'.trim().isNotEmpty) ...[
          const SectionLabel('NOTES'),
          Text(
            '${row['notes']}',
            style: TextStyle(color: colors.muted, height: 1.5, fontSize: 14),
          ),
        ],
        sheetActions(
          context,
          onEdit: widget.onEdit,
          onDelete: active ? widget.onDelete : null,
          deleteLabel: 'Deactivate',
        ),
        if (!active && canManage)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: FilledButton.tonalIcon(
              onPressed: _reactivate,
              icon: const Icon(Icons.restore_rounded, size: 18),
              label: const Text('Reactivate supplier'),
            ),
          ),
      ],
    );
  }
}

/// Shared spinner for a section that is still fetching.
class _SheetLoader extends StatelessWidget {
  const _SheetLoader();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 18),
      child: Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

/// Compact "load the next page" row used under paged lists inside detail
/// sheets (supplier purchase orders, invoices, …).
class _ListLoadMore extends StatelessWidget {
  const _ListLoadMore({
    required this.loading,
    required this.label,
    required this.onPressed,
  });

  final bool loading;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Center(
        child: TextButton.icon(
          onPressed: loading ? null : onPressed,
          icon: loading
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.expand_more_rounded, size: 18),
          label: Text(loading ? 'Loading…' : label),
        ),
      ),
    );
  }
}

/// A product this supplier actually supplied — taps through to the product
/// record, which carries its own ledger and pricing.
class _SupplierProductTile extends StatelessWidget {
  const _SupplierProductTile({required this.product, this.onTap});

  final Json product;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final name = pickString(product, const ['name']) ?? 'Product';
    final sku = pickString(product, const ['sku']) ?? 'No SKU';
    final category = pickString(product, const ['category']);
    final stock = product['quantity'] ?? product['stockLevel'] ?? 0;
    final reorder = product['reorderPoint'];
    final low = stock is num && reorder is num && stock <= reorder;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: colors.surfaceAlt,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            ProductImage(
              row: product,
              width: 42,
              height: 42,
              borderRadius: 12,
              cacheWidth: 120,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$sku · $stock in stock'
                    '${category != null ? ' · $category' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: low ? colors.danger : colors.muted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              money(pickAmount(product, const ['sellingPricePesewas'])),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: colors.primaryStrong,
                fontFeatures: JadeTheme.tabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One purchase order in the supplier record. Tapping opens the full order
/// with its own approve/receive/pay verbs.
class _SupplierPoTile extends StatelessWidget {
  const _SupplierPoTile({required this.po, this.onTap});

  final Json po;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final status = PurchaseOrderRules.status(pickString(po, const ['status']));
    final total = pickAmount(po, const [
      'totalPesewas',
      'subtotalPesewas',
      'totalAmountPesewas',
    ]);
    final balance = pickAmount(po, const ['balancePesewas']) ?? 0;
    final id = '${po['id'] ?? ''}';
    final label =
        pickString(po, const ['poNumber']) ??
        'PO ${id.split('-').first.toUpperCase()}';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: colors.surfaceAlt,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${dayLabel(po['orderDate'] ?? po['createdAt'])} · $status',
                    style: TextStyle(color: colors.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  money(total),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: colors.primaryStrong,
                    fontFeatures: JadeTheme.tabularFigures,
                  ),
                ),
                if (balance > 0)
                  Text(
                    '${money(balance)} due',
                    style: TextStyle(
                      color: colors.danger,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: colors.muted),
          ],
        ),
      ),
    );
  }
}

/// One supplier invoice. Deleting it reverses the receipt, so the menu item is
/// only offered while nothing has been paid against it.
class _SupplierInvoiceTile extends StatelessWidget {
  const _SupplierInvoiceTile({required this.invoice, this.onDelete});

  final Json invoice;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final number =
        pickString(invoice, const ['invoiceNumber']) ?? 'Supplier invoice';
    final total = pickAmount(invoice, const [
      'totalAmountPesewas',
      'totalPesewas',
    ]);
    final paid = pickAmount(invoice, const ['paidAmountPesewas']) ?? 0;
    final balance =
        pickAmount(invoice, const ['balancePesewas']) ?? (total ?? 0) - paid;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.fromLTRB(14, 11, onDelete == null ? 14 : 4, 11),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  number,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${dayLabel(invoice['issuedDate'] ?? invoice['invoiceDate'] ?? invoice['createdAt'])}'
                  ' · ${balance > 0 ? '${money(balance)} due' : 'paid'}',
                  style: TextStyle(
                    color: balance > 0 ? colors.muted : colors.primary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            money(total),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14,
              color: colors.primaryStrong,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
          if (onDelete != null)
            PopupMenuButton<String>(
              tooltip: 'Invoice actions',
              icon: Icon(Icons.more_vert, size: 18, color: colors.muted),
              onSelected: (_) => onDelete!(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    'Delete invoice',
                    style: TextStyle(color: colors.danger),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Staff detail
// ---------------------------------------------------------------------------

class StaffDetailSheet extends StatefulWidget {
  const StaffDetailSheet({
    super.key,
    required this.row,
    required this.session,
    this.onEdit,
    this.onDelete,
  });

  final Json row;
  final SessionController session;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  State<StaffDetailSheet> createState() => _StaffDetailSheetState();
}

class _StaffDetailSheetState extends State<StaffDetailSheet> {
  static const _pageSize = 20;

  final List<Json> _activities = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _activityError;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({required bool reset}) async {
    final id = widget.row['id'];
    if (id == null) return;
    if (reset) {
      setState(() {
        _loading = true;
        _activityError = null;
      });
    } else {
      setState(() {
        _loadingMore = true;
        _activityError = null;
      });
    }
    final offset = reset ? 0 : _activities.length;
    try {
      final raw = await widget.session.api.get(
        'staff/$id/activities',
        query: {'limit': _pageSize, 'offset': offset},
      );
      if (!mounted) return;
      final page = rowsFrom(raw);
      setState(() {
        if (reset) {
          _activities
            ..clear()
            ..addAll(page);
        } else {
          _activities.addAll(page);
        }
        // A full page means there may be more behind it; a short page is the
        // end of the staff member's history.
        _hasMore = page.length >= _pageSize;
        _loading = false;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _activityError = e.message;
          _loading = false;
          _loadingMore = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _activityError = 'Could not load recent activity right now.';
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final row = widget.row;
    final name = '${row['firstName'] ?? ''} ${row['lastName'] ?? ''}'.trim();
    final active = row['isActive'] != false;
    return SheetScaffold(
      eyebrow: 'TEAM MEMBER',
      title: name.isEmpty ? 'Staff member' : name,
      icon: Icons.badge_outlined,
      leading: InitialsAvatar(
        firstName: row['firstName']?.toString(),
        lastName: row['lastName']?.toString(),
        radius: 26,
      ),
      children: [
        OfflineBanner(
          api: widget.session.api,
          compact: true,
          margin: const EdgeInsets.only(bottom: 10),
        ),
        Row(
          children: [
            StatusChip(status: active ? 'active' : 'inactive'),
            const SizedBox(width: 8),
            RoleBadge(
              roleLabel: '${row['role'] ?? 'staff'}'.replaceAll('_', ' '),
              roleLevel: _roleLevelOf('${row['role'] ?? 'staff'}'),
            ),
          ],
        ),
        const SectionLabel('IDENTITY'),
        DetailRow(label: 'Email', value: '${row['email'] ?? ''}'),
        DetailRow(label: 'Phone', value: '${row['phone'] ?? ''}'),
        DetailRow(label: 'Role', value: '${row['role'] ?? ''}'),
        DetailRow(
          label: 'PIN sign-in',
          value: row['pinLength'] != null
              ? '${row['pinLength']} digits set'
              : 'Not set',
        ),
        const SectionLabel('RECENT ACTIVITY'),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_activityError != null && _activities.isEmpty)
          InlineWarning(
            title: 'Recent activity unavailable',
            message: _activityError!,
          )
        else if (_activities.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No recorded activity for this team member yet.',
              style: TextStyle(color: colors.muted, fontSize: 14),
            ),
          )
        else ...[
          for (final act in _activities) _ActivityTile(act: act),
          if (_hasMore || _loadingMore || _activityError != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _ActivityLoadMore(
                loading: _loadingMore,
                error: _activityError,
                hasMore: _hasMore,
                onRetry: () => _load(reset: false),
              ),
            ),
        ],
        sheetActions(context, onEdit: widget.onEdit, onDelete: widget.onDelete),
      ],
    );
  }
}

/// One line of "what actually happened" pulled from the audit payload —
/// the API stores `oldData`/`newData` JSON per event, so a sale shows its
/// total and receipt, a stock edit its quantity, a login its device context.
String activitySummary(Json act) {
  final action = '${act['action'] ?? act['type'] ?? ''}';
  final entity = '${act['entityType'] ?? ''}';
  final data = act['newData'] is Map
      ? Map<String, dynamic>.from(act['newData'] as Map)
      : act['new_data'] is Map
      ? Map<String, dynamic>.from(act['new_data'] as Map)
      : const <String, dynamic>{};

  if (action == 'clock_in' || action == 'CLOCK_IN') {
    final float = _pesewas(data['openingFloatPesewas'] ?? data['openingFloat']);
    return float.isEmpty ? 'Started a shift' : 'Clocked in — float $float';
  }
  if (action == 'clock_out' || action == 'CLOCK_OUT') {
    return 'Clocked out';
  }

  final facts = <String>[];

  // Money first — the figure a manager actually looks for.
  for (final key in const [
    'totalPesewas',
    'amountPesewas',
    'totalAmountPesewas',
    'unitPricePesewas',
    'lineTotalPesewas',
    'costPesewas',
  ]) {
    final v = _pesewas(data[key]);
    if (v.isNotEmpty) {
      facts.add(v);
      break;
    }
  }

  // Human-readable identifiers.
  for (final key in const [
    'receiptNumber',
    'invoiceNumber',
    'reference',
    'reason',
  ]) {
    final v = '${data[key] ?? ''}'.trim();
    if (v.isNotEmpty) {
      facts.add(v);
      break;
    }
  }

  // Names and counts.
  final name =
      '${data['name'] ?? data['productName'] ?? data['firstName'] ?? ''}'
          .trim();
  if (name.isNotEmpty && facts.isEmpty) facts.add(name);
  final qty = data['quantity'] ?? data['quantityOnHand'];
  if (qty is num && facts.length < 2) facts.add('${qty.toInt()} units');

  if (facts.isEmpty) {
    // Fall back to entity context so the row still says something real.
    if (entity.isNotEmpty) return '${entity.replaceAll('_', ' ')} event';
    return '';
  }
  return facts.join(' · ');
}

String _pesewas(dynamic v) {
  if (v is num) {
    final cedis = v / 100;
    final whole = cedis.truncate();
    final cents = ((cedis - whole) * 100).round();
    return cents == 0
        ? 'GH₵${whole.toStringAsFixed(0)}'
        : 'GH₵${whole.toStringAsFixed(0)}.${cents.toString().padLeft(2, '0')}';
  }
  final s = '$v'.trim();
  return s.isEmpty ? '' : s;
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({required this.act});
  final Json act;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final action = '${act['action'] ?? act['type'] ?? 'activity'}'
        .replaceAll('_', ' ')
        .toLowerCase();
    final entityType = '${act['entityType'] ?? act['entity_type'] ?? ''}';
    final summary = activitySummary(act);
    final isAlert =
        action.contains('void') ||
        action.contains('reject') ||
        action.contains('delete');
    final accent = isAlert ? colors.danger : colors.primary;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      action,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    if (summary.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.muted,
                          fontSize: 12.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                dateTimeLabel(act['createdAt'] ?? act['created_at']),
                style: TextStyle(
                  color: colors.muted,
                  fontSize: 11.5,
                  fontFeatures: JadeTheme.tabularFigures,
                ),
              ),
            ],
          ),
          if (entityType.isNotEmpty) ...[
            const SizedBox(height: 7),
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  entityType.replaceAll('_', ' '),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Load more" affordance under the activity list — also doubles as the
/// retry row when a later page fails, so one failed fetch never hides the
/// events already on screen.
class _ActivityLoadMore extends StatelessWidget {
  const _ActivityLoadMore({
    required this.loading,
    required this.error,
    required this.hasMore,
    required this.onRetry,
  });

  final bool loading;
  final String? error;
  final bool hasMore;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (error != null && !hasMore) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: InlineWarning(title: 'Could not load more', message: error!),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Center(
        child: TextButton.icon(
          onPressed: loading ? null : onRetry,
          icon: loading
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.expand_more_rounded, size: 18),
          label: Text(
            loading ? 'Loading…' : (error != null ? 'Retry' : 'Load older activity'),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Expense detail (row payload is already complete — render richly)
// ---------------------------------------------------------------------------

/// Who logged an expense. The API names the recorder three ways on one row —
/// the flattened `staffName` and `loggedBy.name`, and the embedded `recordedBy`
/// brief (id, name, role, avatar only). `createdByName`, which this sheet used
/// to read, was never in any response, so the line sat blank on every record.
String expenseRecorderName(Json row) {
  final flat = '${row['staffName'] ?? ''}'.trim();
  if (flat.isNotEmpty) return flat;
  final logged = row['loggedBy'];
  if (logged is Map) {
    final name = '${logged['name'] ?? ''}'.trim();
    if (name.isNotEmpty) return name;
  }
  final recorder = row['recordedBy'];
  if (recorder is Map) {
    return '${recorder['firstName'] ?? ''} ${recorder['lastName'] ?? ''}'
        .trim();
  }
  return '';
}

class ExpenseDetailSheet extends StatelessWidget {
  const ExpenseDetailSheet({
    super.key,
    required this.row,
    required this.session,
  });

  final Json row;
  final SessionController session;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final approved = row['approvedById'] != null;
    return SheetScaffold(
      eyebrow: 'EXPENSE RECORD',
      title: '${row['description'] ?? 'Expense'}',
      icon: Icons.receipt_long_outlined,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: colors.surfaceAlt,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'AMOUNT',
                style: TextStyle(
                  color: colors.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                money(row['amountPesewas']),
                style: TextStyle(
                  color: colors.primaryStrong,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.7,
                  fontFeatures: JadeTheme.tabularFigures,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: StatusChip(status: approved ? 'approved' : 'pending approval'),
        ),
        const SectionLabel('DETAILS'),
        DetailRow(label: 'Vendor', value: '${row['vendor'] ?? ''}'),
        DetailRow(label: 'Reference', value: '${row['referenceNumber'] ?? ''}'),
        DetailRow(
          label: 'Date',
          value: dateTimeLabel(row['createdAt'] ?? row['incurredAt']),
        ),
        DetailRow(label: 'Recorded by', value: expenseRecorderName(row)),
        if ('${row['notes'] ?? ''}'.trim().isNotEmpty) ...[
          const SectionLabel('NOTES'),
          Text(
            '${row['notes']}',
            style: TextStyle(color: colors.muted, height: 1.5, fontSize: 14),
          ),
        ],
        if (!approved)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: InlineError(
              message: 'Awaiting approval — it appears in the approvals queue until a manager signs off.',
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Generic fallback — renders every scalar field of the row
// ---------------------------------------------------------------------------

class GenericDetailSheet extends StatelessWidget {
  const GenericDetailSheet({
    super.key,
    required this.row,
    required this.session,
  });

  final Json row;
  final SessionController session;

  @override
  Widget build(BuildContext context) {
    final entries = row.entries
        .where((e) => e.value is! Map && e.value is! List && e.value != null)
        .toList();
    return SheetScaffold(
      eyebrow: 'RECORD DETAILS',
      title: '${row['name'] ?? row['description'] ?? row['id'] ?? 'Record'}',
      icon: Icons.article_outlined,
      children: [
        for (final e in entries) DetailRow(label: e.key, value: '${e.value}'),
      ],
    );
  }
}

int _roleLevelOf(String role) => switch (role) {
  'owner' || 'root' || 'super_admin' => 5,
  'manager' => 4,
  'supervisor' => 3,
  'pharmacist' || 'stock_officer' => 2,
  _ => 1,
};
