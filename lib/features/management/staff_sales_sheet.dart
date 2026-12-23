import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../sales/sales_page.dart';
import 'sheet_kit.dart';

/// One staff member's receipt history — opened from the "Sales" figure on
/// the staff detail sheet so an owner can audit exactly who served what.
/// Pages through `GET /sales?cashierId=…`; the API pins non-supervisors to
/// their own rows, so this is only ever reached by roles allowed to filter.
class StaffSalesSheet extends StatefulWidget {
  const StaffSalesSheet({
    super.key,
    required this.session,
    required this.staffId,
    required this.staffName,
  });

  final SessionController session;
  final String staffId;
  final String staffName;

  @override
  State<StaffSalesSheet> createState() => _StaffSalesSheetState();
}

class _StaffSalesSheetState extends State<StaffSalesSheet> {
  static const _pageSize = 20;

  final List<Json> _sales = [];
  int _page = 1;
  int _totalPages = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Map<String, dynamic> _query(int page) => {
    'page': page,
    'limit': _pageSize,
    'cashierId': widget.staffId,
  };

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

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      setState(() {
        _loadingMore = true;
        _error = null;
      });
    }
    final target = reset ? 1 : _page + 1;
    try {
      final raw = await widget.session.api.get(
        'sales',
        query: _query(target),
      );
      if (!mounted) return;
      setState(() {
        final page = rowsFrom(raw);
        if (reset) {
          _sales
            ..clear()
            ..addAll(page);
        } else {
          _sales.addAll(page);
        }
        _page = target;
        final meta = _meta(raw);
        _totalPages = meta['totalPages'] ?? _totalPages;
        _total = meta['total'] ?? _total;
        _loading = false;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
          _loadingMore = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not load this member\'s sales right now.';
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  String _itemSummary(Json sale) {
    final items = sale['items'] is List ? sale['items'] as List : const [];
    final names = <String>[];
    for (final item in items) {
      if (item is! Map) continue;
      final qty = (item['quantity'] as num?)?.toInt() ?? 0;
      final name = '${item['productNameSnapshot'] ?? ''}'.trim();
      if (name.isNotEmpty) names.add(qty > 1 ? '$name ×$qty' : name);
    }
    if (names.length <= 2) return names.join(', ');
    return '${names.take(2).join(', ')} +${names.length - 2} more';
  }

  Future<void> _openReceipt(Json sale) {
    return openSaleDetailSheet(
      context,
      widget.session,
      Map<String, dynamic>.from(sale),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final hasMore = _page < _totalPages;
    return SheetScaffold(
      eyebrow: 'SALES HISTORY',
      title: widget.staffName.isEmpty ? 'Team member' : widget.staffName,
      icon: Icons.receipt_long_outlined,
      children: [
        Text(
          _loading
              ? 'Loading receipts…'
              : '$_total receipt${_total == 1 ? '' : 's'} served by this member',
          style: TextStyle(color: colors.muted, fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 8),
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
        else if (_error != null && _sales.isEmpty)
          InlineWarning(title: 'Sales unavailable', message: _error!)
        else if (_sales.isEmpty)
          const EmptyHint('No receipts recorded for this member yet.')
        else ...[
          for (final sale in _sales) _StaffSaleTile(sale: sale, onTap: () => _openReceipt(sale), itemSummary: _itemSummary(sale)),
          if (hasMore || _loadingMore || _error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Center(
                child: TextButton.icon(
                  onPressed: _loadingMore ? null : () => _load(reset: false),
                  icon: _loadingMore
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.expand_more_rounded, size: 18),
                  label: Text(
                    _loadingMore
                        ? 'Loading…'
                        : (_error != null ? 'Retry' : 'Show older receipts'),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _StaffSaleTile extends StatelessWidget {
  const _StaffSaleTile({
    required this.sale,
    required this.onTap,
    required this.itemSummary,
  });

  final Json sale;
  final VoidCallback onTap;
  final String itemSummary;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final total = pickAmount(sale, const ['totalPesewas']);
    final tender = '${sale['tenderType'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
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
                            '${sale['receiptNumber'] ?? '—'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            dateTimeLabel(sale['createdAt']),
                            style: TextStyle(color: colors.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      money(total),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: colors.primaryStrong,
                        fontFeatures: JadeTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    StatusChip(status: '${sale['status'] ?? ''}', compact: true),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        [
                          if (itemSummary.isNotEmpty) itemSummary,
                          if (tender.isNotEmpty) tender.replaceAll('_', ' '),
                        ].join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.muted, fontSize: 12),
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 17, color: colors.muted),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
