import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/money_text.dart';
import '../../core/offline_banner.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'purchase_order_forms.dart';
import 'purchasing_rules.dart';
import 'sheet_kit.dart';

/// The full purchase-order drill-down: lines, money, and every verb the API
/// allows for the signed-in role — approve, reject, receive goods, record a
/// payment, or delete the invoice that created it.
///
/// Every action hits the same endpoint the web admin uses, so approvals from
/// the phone write the identical audit and ledger rows.
class PurchaseOrderSheet extends StatefulWidget {
  const PurchaseOrderSheet({
    super.key,
    required this.session,
    required this.purchaseOrder,
    this.supplierName,
    this.onChanged,
  });

  final SessionController session;

  /// A row from any PO list — only `id` is required, everything else is
  /// refreshed from `GET /suppliers/purchase-orders/:id`.
  final Json purchaseOrder;
  final String? supplierName;
  final VoidCallback? onChanged;

  @override
  State<PurchaseOrderSheet> createState() => _PurchaseOrderSheetState();
}

class _PurchaseOrderSheetState extends State<PurchaseOrderSheet> {
  late Json _po = widget.purchaseOrder;
  List<Json> _items = const [];
  Json? _invoice;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  String get _id => '${widget.purchaseOrder['id']}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final storeId = pickString(_po, const ['storeId']);
    try {
      final detail = await widget.session.api.get(
        'suppliers/purchase-orders/$_id',
        query: {'storeId': ?storeId},
      );
      Json? invoice;
      final supplierId = pickString(_po, const ['supplierId']);
      if (supplierId != null) {
        final raw = await widget.session.api.get(
          'suppliers/$supplierId/invoices',
          query: {'page': 1, 'limit': 50},
        );
        for (final row in rowsFrom(raw)) {
          if ('${row['purchaseOrderId']}' == _id) {
            invoice = row;
            break;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        if (detail is Map) _po = {..._po, ...Map<String, dynamic>.from(detail)};
        _items = rowsFrom(detail is Map ? detail['items'] : null);
        _invoice = invoice;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
  }

  void _changed(String message) {
    widget.onChanged?.call();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    _load();
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      setState(() => _busy = false);
      _changed(success);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    }
  }

  Future<void> _approve() async {
    final note = await _askNote(
      title: 'Approve this purchase order?',
      action: 'Approve',
      hint: 'Optional note for the audit trail',
      required: false,
    );
    if (note == null) return;
    await _run(
      () => widget.session.api.put(
        'suppliers/purchase-orders/$_id/approve',
        body: {if (note.isNotEmpty) 'notes': note},
      ),
      'Purchase order approved — stock and the payable were posted.',
    );
  }

  Future<void> _reject() async {
    final reason = await _askNote(
      title: 'Reject this purchase order?',
      action: 'Reject',
      hint: 'Why is this being rejected?',
      required: true,
    );
    if (reason == null || reason.isEmpty) return;
    await _run(
      () => widget.session.api.put(
        'suppliers/purchase-orders/$_id/reject',
        body: {'notes': reason},
      ),
      'Purchase order rejected — any un-sold receipt was reversed.',
    );
  }

  Future<void> _receive() async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ReceiveGoodsSheet(
        session: widget.session,
        purchaseOrderId: _id,
        items: _items,
      ),
    );
    if (changed == true) {
      _changed('Goods received — the stock ledger was updated.');
    }
  }

  Future<void> _pay() async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) =>
          RecordPaymentSheet(session: widget.session, purchaseOrder: _po),
    );
    if (changed == true) {
      _changed('Payment recorded and posted to the ledger.');
    }
  }

  Future<void> _deleteInvoice() async {
    final invoice = _invoice;
    if (invoice == null) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this invoice?'),
        content: const Text(
          'The invoice and its purchase order are removed, the receipt is '
          'reversed out of stock and the payable disappears from the ledger.\n\n'
          'The API refuses if any of that stock has already been sold.',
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
    if (approved != true) return;
    await _run(
      () => widget.session.api.delete('suppliers/invoices/${invoice['id']}'),
      'Invoice deleted — stock reversed and the payable removed.',
    );
  }

  Future<String?> _askNote({
    required String title,
    required String action,
    required String hint,
    required bool required,
  }) async {
    final controller = TextEditingController();
    String? validation;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          // Keeps the note field reachable on short screens and with the
          // keyboard open on landscape phones.
          scrollable: true,
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: hint,
                  errorText: validation,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final text = controller.text.trim();
                if (required && text.isEmpty) {
                  setDialogState(() => validation = 'A reason is required');
                  return;
                }
                Navigator.pop(context, text);
              },
              child: Text(action),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final staff = widget.session.staff;
    final status = pickString(_po, const ['status']);
    final paid = pickAmount(_po, const ['paidAmountPesewas']) ?? 0;
    final balance = pickAmount(_po, const ['balancePesewas']) ?? 0;
    final total = pickAmount(_po, const ['totalPesewas', 'subtotalPesewas']);
    final remaining = PurchaseOrderRules.totalRemaining(_items);

    final showApprove = PurchaseOrderRules.canApprove(
      staff: staff,
      status: status,
    );
    final showReject = PurchaseOrderRules.canReject(
      staff: staff,
      status: status,
      paidPesewas: paid,
    );
    final showReceive =
        !_loading &&
        PurchaseOrderRules.canReceive(
          staff: staff,
          status: status,
          remainingUnits: remaining,
        );
    final showPay = PurchaseOrderRules.canPay(
      staff: staff,
      status: status,
      balancePesewas: balance,
    );
    final invoice = _invoice;
    final showDeleteInvoice =
        invoice != null &&
        PurchaseOrderRules.canDeleteInvoice(
          staff: staff,
          paidPesewas: (invoice['paidAmountPesewas'] as num?)?.toInt() ?? 0,
        );

    return SheetScaffold(
      eyebrow: 'PURCHASE ORDER',
      title: pickString(_po, const ['poNumber']) ?? 'Purchase order',
      icon: Icons.receipt_long_outlined,
      trailing: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: StatusChip(status: status),
      ),
      children: [
        OfflineBanner(
          api: widget.session.api,
          compact: true,
          margin: const EdgeInsets.only(bottom: 10),
        ),
        if (_error != null) ...[
          InlineError(message: _error!, onRetry: _load),
          const SizedBox(height: 14),
        ],
        Row(
          children: [
            HeroStat(
              label: 'Total',
              value: money(total),
              icon: Icons.summarize_outlined,
            ),
            const SizedBox(width: 10),
            HeroStat(
              label: 'Balance',
              value: money(balance),
              icon: Icons.account_balance_wallet_outlined,
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
        SectionLabel('ORDER'),
        DetailRow(
          label: 'Supplier',
          value:
              widget.supplierName ??
              pickString(_po, const ['supplierName']) ??
              '—',
        ),
        DetailRow(
          label: 'Branch',
          value: pickString(_po, const ['storeName', 'storeCode']) ?? '—',
        ),
        DetailRow(label: 'Status', value: PurchaseOrderRules.status(status)),
        DetailRow(
          label: 'Payment',
          value: PurchaseOrderRules.paymentStatus(
            pickString(_po, const ['paymentStatus']),
          ),
        ),
        DetailRow(
          label: 'Ordered',
          value: dateTimeLabel(_po['orderDate'] ?? _po['createdAt']),
        ),
        DetailRow(
          label: 'Expected',
          value: _po['expectedDeliveryDate'] == null
              ? '—'
              : dayLabel(_po['expectedDeliveryDate']),
        ),
        if (_po['deliveredAt'] != null)
          DetailRow(
            label: 'Delivered',
            value: dateTimeLabel(_po['deliveredAt']),
          ),
        DetailRow(
          label: 'Approved by',
          value: pickString(_po, const ['approverName']) ?? '—',
        ),
        if (invoice != null)
          DetailRow(
            label: 'Invoice',
            value:
                '${invoice['invoiceNumber'] ?? ''}'
                '${invoice['paidAmountPesewas'] != null && (invoice['paidAmountPesewas'] as num) > 0 ? ' · part paid' : ''}',
          ),
        SectionLabel('LINE ITEMS'),
        if (_items.isEmpty && !_loading)
          const EmptyHint('No line items on this purchase order.')
        else
          for (final item in _items) _itemRow(item, colors),
        SectionLabel('PAYMENT'),
        DetailRow(label: 'Total', value: money(total)),
        DetailRow(label: 'Paid', value: money(paid)),
        DetailRow(label: 'Balance', value: money(balance)),
        if (!_loading && PurchaseOrderRules.isFullyReceived(_items))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'All quantities received.',
              style: TextStyle(color: colors.muted, fontSize: 13),
            ),
          ),
        if (showApprove || showReject) ...[
          const SizedBox(height: 18),
          Row(
            children: [
              if (showApprove)
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _approve,
                    icon: const Icon(Icons.verified_outlined, size: 18),
                    label: const Text('Approve'),
                  ),
                ),
              if (showApprove && showReject) const SizedBox(width: 10),
              if (showReject)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _reject,
                    icon: Icon(
                      Icons.cancel_outlined,
                      size: 18,
                      color: colors.danger,
                    ),
                    label: Text(
                      'Reject',
                      style: TextStyle(color: colors.danger),
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (showReceive) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _receive,
            icon: const Icon(Icons.inventory_2_outlined, size: 18),
            label: Text('Receive goods — $remaining outstanding'),
          ),
        ],
        if (showPay) ...[
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: _busy ? null : _pay,
            icon: const Icon(Icons.payments_outlined, size: 18),
            label: const Text('Record payment'),
          ),
        ],
        if (showDeleteInvoice) ...[
          const SizedBox(height: 14),
          TextButton.icon(
            onPressed: _busy ? null : _deleteInvoice,
            icon: Icon(Icons.delete_outline, size: 18, color: colors.danger),
            label: Text(
              'Delete invoice & reverse receipt',
              style: TextStyle(color: colors.danger),
            ),
          ),
        ],
        if (!_loading &&
            !showApprove &&
            !showReject &&
            !showReceive &&
            !showPay &&
            !showDeleteInvoice)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              'No actions available for your role on this order.',
              style: TextStyle(color: colors.muted, fontSize: 13),
            ),
          ),
      ],
    );
  }

  Widget _itemRow(Json item, JadeColors colors) {
    final ordered = (item['quantityOrdered'] as num?)?.toInt() ?? 0;
    final received = (item['quantityReceived'] as num?)?.toInt() ?? 0;
    final lineTotal = pickAmount(item, const ['totalCostPesewas']);
    return Container(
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
                  '${item['name'] ?? 'Product'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${item['sku'] ?? 'No SKU'} · $received of $ordered received'
                  ' · ${money(item['unitCostPesewas'])} each',
                  style: TextStyle(color: colors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          MoneyText(
            lineTotal,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14,
              color: colors.primaryStrong,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}
