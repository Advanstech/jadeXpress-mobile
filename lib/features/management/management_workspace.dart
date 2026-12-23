import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/offline_banner.dart';
import '../../core/product_images.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'detail_sheets.dart';
import 'invoice_import_page.dart';
import 'product_photo_studio.dart';

typedef Json = Map<String, dynamic>;

enum ManagementSection { inventory, suppliers, staff, expenses }

extension ManagementSectionInfo on ManagementSection {
  String get title => switch (this) {
    ManagementSection.inventory => 'Inventory',
    ManagementSection.suppliers => 'Suppliers',
    ManagementSection.staff => 'Team & access',
    ManagementSection.expenses => 'Expenses',
  };
  IconData get icon => switch (this) {
    ManagementSection.inventory => Icons.inventory_2_outlined,
    ManagementSection.suppliers => Icons.local_shipping_outlined,
    ManagementSection.staff => Icons.badge_outlined,
    ManagementSection.expenses => Icons.receipt_long_outlined,
  };
}

class ManagementWorkspace extends StatelessWidget {
  const ManagementWorkspace({
    super.key,
    required this.session,
    this.initialSection = ManagementSection.inventory,
  });

  final SessionController session;
  final ManagementSection initialSection;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return DefaultTabController(
      length: ManagementSection.values.length,
      initialIndex: initialSection.index,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Management workspace'),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: colors.primary,
            indicatorColor: colors.primary,
            dividerColor: Colors.transparent,
            tabs: [
              for (final section in ManagementSection.values)
                Tab(icon: Icon(section.icon, size: 18), text: section.title),
            ],
          ),
        ),
        body: Column(
          children: [
            OfflineBanner(api: session.api),
            Expanded(
              child: TabBarView(
                children: [
                  ManagementModule(
                    session: session,
                    spec: ModuleSpec.inventory(
                      canWrite: session.staff?.canManageInventory == true,
                    ),
                  ),
                  ManagementModule(
                    session: session,
                    spec: ModuleSpec.suppliers(
                      canWrite: session.staff?.canManageSuppliers == true,
                    ),
                  ),
                  ManagementModule(session: session, spec: ModuleSpec.staff()),
                  ManagementModule(
                    session: session,
                    spec: ModuleSpec.expenses(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum FieldKind { text, money, number, email, phone, multiline, pin, url }

class FieldSpec {
  const FieldSpec(
    this.key,
    this.label, {
    this.required = true,
    this.money = false,
    this.number = false,
    this.kind,
    this.createOnly = false,
    this.hint,
    this.options,
    this.optionsEndpoint,
    this.optionValueKey = 'id',
    this.optionLabelKey = 'name',
  });

  final String key;
  final String label;
  final bool required;
  final bool money;
  final bool number;
  final FieldKind? kind;
  final bool createOnly;
  final String? hint;
  final List<SelectOption>? options;
  final String? optionsEndpoint;
  final String optionValueKey;
  final String optionLabelKey;

  FieldKind get resolvedKind {
    if (kind != null) return kind!;
    if (money) return FieldKind.money;
    if (number) return FieldKind.number;
    if (key == 'email') return FieldKind.email;
    if (key == 'phone') return FieldKind.phone;
    if (key == 'pin') return FieldKind.pin;
    if (key == 'imageUrl') return FieldKind.url;
    if (key == 'notes' || key == 'description' || key == 'address') {
      return FieldKind.multiline;
    }
    return FieldKind.text;
  }
}

class SelectOption {
  const SelectOption(this.value, this.label);
  final String value;
  final String label;
}

/// One option per label. Option endpoints can return the same category name
/// from more than one row (e.g. an org-wide default beside a branch copy, or
/// a table that was seeded twice); the first occurrence wins so a picker
/// never lists "Regulatory & Fees" five times.
List<SelectOption> dedupeOptions(List<SelectOption> options) {
  final seen = <String>{};
  return [
    for (final option in options)
      if (seen.add(option.label.trim().toLowerCase())) option,
  ];
}

class ModuleSpec {
  const ModuleSpec({
    required this.title,
    required this.singular,
    required this.endpoint,
    required this.icon,
    required this.fields,
    required this.titleOf,
    required this.subtitleOf,
    this.canDelete = true,
    this.canWrite = true,
    this.searchHint = 'Search records',
    this.supportsGallery = false,
    this.supportsInactiveFilter = false,
    this.pageSize = 200,
  });

  final String title;
  final String singular;
  final String endpoint;
  final IconData icon;
  final List<FieldSpec> fields;
  final String Function(Json) titleOf;
  final String Function(Json) subtitleOf;
  final bool canDelete;
  final bool canWrite;
  final String searchHint;
  final bool supportsGallery;

  /// Deleted records are soft-deactivated, so this module can ask the API for
  /// them back (`GET /suppliers?includeInactive=true`) and reactivate one.
  final bool supportsInactiveFilter;
  final int pageSize;

  factory ModuleSpec.inventory({bool canWrite = true}) => ModuleSpec(
    title: 'Product catalogue',
    singular: 'product',
    endpoint: 'inventory/products',
    icon: Icons.inventory_2_outlined,
    searchHint: 'Search name, SKU or brand',
    supportsGallery: true,
    canWrite: canWrite,
    pageSize: 48,
    titleOf: (row) => '${row['name'] ?? 'Unnamed product'}',
    subtitleOf: (row) =>
        '${row['sku'] ?? 'No SKU'} · ${row['manufacturer'] ?? 'JadeXpress'}\n${row['stockLevel'] ?? row['totalStock'] ?? 0} units · ${money(row['sellingPricePesewas'])}',
    fields: const [
      FieldSpec('name', 'Product name'),
      FieldSpec(
        'sku',
        'SKU',
        required: false,
        hint: 'Leave blank to auto-generate',
      ),
      FieldSpec('barcode', 'Barcode', required: false),
      FieldSpec('manufacturer', 'Brand / manufacturer', required: false),
      FieldSpec('description', 'Description', required: false),
      FieldSpec(
        'type',
        'Product type',
        options: [
          SelectOption('supplement', 'Supplement'),
          SelectOption('beauty', 'Beauty'),
          SelectOption('otc_medicine', 'OTC medicine'),
          SelectOption('rx_medicine', 'Prescription medicine'),
          SelectOption('equipment', 'Equipment'),
          SelectOption('consumable', 'Consumable'),
        ],
      ),
      FieldSpec('sellingPricePesewas', 'Selling price (GH₵)', money: true),
      FieldSpec('costPricePesewas', 'Cost price (GH₵)', money: true),
      FieldSpec(
        'imageUrl',
        'Photo URL',
        required: false,
        hint:
            'Tap the photo above to shoot or pick one, or paste '
            '/products/packshot.png / a full https URL',
      ),
      FieldSpec('reorderPoint', 'Reorder level', number: true, required: false),
      FieldSpec(
        'categoryId',
        'Category',
        required: false,
        optionsEndpoint: 'inventory/categories',
      ),
    ],
  );

  factory ModuleSpec.suppliers({bool canWrite = true}) => ModuleSpec(
    title: 'Supplier directory',
    singular: 'supplier',
    endpoint: 'suppliers',
    icon: Icons.local_shipping_outlined,
    searchHint: 'Search supplier or contact',
    canWrite: canWrite,
    supportsInactiveFilter: true,
    titleOf: (row) => '${row['name'] ?? 'Supplier'}',
    subtitleOf: (row) {
      final contact = [row['contactPerson'], row['phone']]
          .whereType<String>()
          .where((value) => value.trim().isNotEmpty)
          .join(' · ');
      final meta = [row['email'], row['city'] ?? row['country']]
          .whereType<String>()
          .where((value) => value.trim().isNotEmpty)
          .join(' · ');
      final terms = row['paymentTermsDays'];
      return '${contact.isEmpty ? 'No contact details' : contact}\n'
          '${meta.isEmpty ? 'No email on file' : meta}'
          '${terms is num ? ' · $terms day terms' : ''}'
          '${row['isActive'] == false ? ' · inactive' : ''}';
    },
    fields: const [
      FieldSpec('code', 'Supplier code'),
      FieldSpec('name', 'Supplier / company name'),
      FieldSpec('contactPerson', 'Contact person', required: false),
      FieldSpec('phone', 'Phone', required: false),
      FieldSpec('email', 'Email', required: false),
      FieldSpec('address', 'Address', required: false),
      FieldSpec('city', 'City', required: false),
      FieldSpec(
        'country',
        'Country',
        required: false,
        hint: 'Defaults to Ghana',
      ),
      FieldSpec('taxId', 'Tax / TIN', required: false),
      FieldSpec(
        'paymentTermsDays',
        'Payment terms (days)',
        number: true,
        required: false,
      ),
      FieldSpec(
        'creditLimitPesewas',
        'Credit limit (GH₵)',
        money: true,
        required: false,
      ),
      FieldSpec(
        'catalogueUrl',
        'Catalogue URL',
        kind: FieldKind.url,
        required: false,
      ),
      FieldSpec('notes', 'Notes', required: false),
    ],
  );

  factory ModuleSpec.staff() => ModuleSpec(
    title: 'Team & access',
    singular: 'staff member',
    endpoint: 'staff',
    icon: Icons.badge_outlined,
    searchHint: 'Search name or email',
    titleOf: (row) =>
        '${row['firstName'] ?? ''} ${row['lastName'] ?? ''}'.trim(),
    subtitleOf: (row) =>
        '${row['email'] ?? row['phone'] ?? ''}\n${row['role'] ?? 'staff'} · ${row['isActive'] == false ? 'deactivated' : 'active'}',
    fields: const [
      FieldSpec('firstName', 'First name'),
      FieldSpec('lastName', 'Last name'),
      FieldSpec('email', 'Email', required: false),
      FieldSpec('phone', 'Phone', required: false),
      FieldSpec(
        'role',
        'Role',
        options: [
          SelectOption('cashier', 'Cashier'),
          SelectOption('stock_officer', 'Stock officer'),
          SelectOption('pharmacist', 'Pharmacist'),
          SelectOption('supervisor', 'Supervisor'),
          SelectOption('manager', 'Manager'),
          SelectOption('owner', 'Owner'),
        ],
      ),
      FieldSpec(
        'pin',
        'Temporary PIN (4–6 digits)',
        createOnly: true,
        required: false,
        hint: 'Optional initial staff PIN',
      ),
    ],
  );

  factory ModuleSpec.expenses() => ModuleSpec(
    title: 'Operating expenses',
    singular: 'expense',
    endpoint: 'expenses',
    icon: Icons.receipt_long_outlined,
    canDelete: false,
    searchHint: 'Search description or vendor',
    titleOf: (row) => '${row['description'] ?? 'Expense'}',
    subtitleOf: (row) =>
        '${row['vendor'] ?? 'No vendor'} · ${money(row['amountPesewas'])}\n${row['approvedById'] == null ? 'Awaiting approval' : 'Approved'}',
    fields: const [
      FieldSpec('description', 'Description'),
      FieldSpec(
        'categoryId',
        'Expense category',
        optionsEndpoint: 'expenses/categories',
      ),
      FieldSpec('amountPesewas', 'Amount (GH₵)', money: true),
      FieldSpec('vendor', 'Vendor', required: false),
      FieldSpec('referenceNumber', 'Reference number', required: false),
      FieldSpec('notes', 'Notes', required: false),
    ],
  );
}

class ManagementModule extends StatefulWidget {
  const ManagementModule({
    super.key,
    required this.session,
    required this.spec,
  });

  final SessionController session;
  final ModuleSpec spec;

  @override
  State<ManagementModule> createState() => _ManagementModuleState();
}

class _ManagementModuleState extends State<ManagementModule>
    with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  List<Json> _rows = [];
  bool _loading = true;
  bool _loadingMore = false;
  int _page = 1;
  int _totalPages = 1;
  int _total = 0;
  late bool _gallery = widget.spec.supportsGallery;
  bool _includeInactive = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadMore);
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _maybeLoadMore() {
    if (_loading || _loadingMore || _page >= _totalPages) return;
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels > position.maxScrollExtent - 480) {
      _load(page: _page + 1, append: true);
    }
  }

  Future<void> _load({int page = 1, bool append = false}) async {
    setState(() {
      if (append) {
        _loadingMore = true;
      } else {
        _loading = true;
      }
      _error = null;
    });
    try {
      final result = await widget.session.api.get(
        widget.spec.endpoint,
        query: {
          'page': page,
          'limit': widget.spec.pageSize,
          if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
          if (_includeInactive) 'includeInactive': 'true',
        },
      );
      final data = result is Map ? result['data'] : result;
      final meta = result is Map ? result['meta'] : null;
      final rows = data is List ? data : <dynamic>[];
      if (!mounted) return;
      setState(() {
        final parsed = rows
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
        _rows = append ? [..._rows, ...parsed] : parsed;
        _page = meta is Map ? (meta['page'] as num?)?.toInt() ?? page : page;
        _totalPages = meta is Map
            ? (meta['totalPages'] as num?)?.toInt() ?? 1
            : 1;
        _total = meta is Map ? (meta['total'] as num?)?.toInt() ?? 0 : 0;
        _loading = false;
        _loadingMore = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        if (append) {
          // Keep the rows already loaded; tell the manager the next page failed.
          setState(() => _loadingMore = false);
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error.message)));
        } else {
          setState(() {
            _error = error.message;
            _loading = false;
            // A failed read (new search/filter offline) must not leave the
            // previous query's rows on screen under the new label.
            _rows = [];
            _total = 0;
            _page = 1;
            _totalPages = 1;
          });
        }
      }
    } catch (_) {
      if (mounted) {
        final message = 'Could not load ${widget.spec.title.toLowerCase()}.';
        if (append) {
          setState(() => _loadingMore = false);
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        } else {
          setState(() {
            _error = message;
            _loading = false;
            _rows = [];
            _total = 0;
            _page = 1;
            _totalPages = 1;
          });
        }
      }
    }
  }

  Future<void> _openEditor([Json? row]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) =>
          RecordEditor(session: widget.session, spec: widget.spec, row: row),
    );
    if (saved == true) _load();
  }

  Future<void> _openInvoiceImport() async {
    final booked = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => InvoiceImportPage(session: widget.session),
      ),
    );
    if (booked == true) _load();
  }

  Future<void> _openDetail(Json row) async {
    await openManagementDetail(
      context: context,
      session: widget.session,
      endpoint: widget.spec.endpoint,
      row: row,
      onEdit: widget.spec.canWrite ? () => _openEditor(row) : null,
      onDelete: widget.spec.canWrite && widget.spec.canDelete
          ? () => _remove(row)
          : null,
      onChanged: _load,
    );
  }

  Future<void> _openStockAdjustment(Json row) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) =>
          StockAdjustmentSheet(session: widget.session, product: row),
    );
    if (changed == true) _load();
  }

  Future<void> _remove(Json row) async {
    final isSupplier = widget.spec.endpoint == 'suppliers';
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          isSupplier
              ? 'Deactivate this supplier?'
              : 'Delete ${widget.spec.singular}?',
        ),
        content: Text(
          isSupplier
              ? '“${widget.spec.titleOf(row)}” drops out of the supplier '
                    'directory. Its products, purchase orders, invoices and '
                    'ledger history are kept, and you can reactivate it any '
                    'time from the Inactive filter.'
              : 'This will permanently remove “${widget.spec.titleOf(row)}”. This action cannot be undone.',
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
            child: Text(isSupplier ? 'Deactivate' : 'Delete'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    try {
      await widget.session.api.delete('${widget.spec.endpoint}/${row['id']}');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${widget.spec.singular} ${isSupplier ? 'deactivated' : 'deleted'}.',
          ),
        ),
      );
      _load();
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  /// `DELETE` only deactivates, so the inverse is a plain update.
  Future<void> _reactivate(Json row) async {
    try {
      await widget.session.api.put(
        '${widget.spec.endpoint}/${row['id']}',
        body: {'isActive': true},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${widget.spec.singular} reactivated.')),
      );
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
    super.build(context);
    final colors = context.jadeColors;
    final hPad = ResponsiveLayout.horizontalPadding(context);
    final canImportInvoice =
        widget.spec.endpoint == 'suppliers' &&
        widget.session.staff?.canRaisePurchaseOrders == true;
    final createButton = widget.spec.canWrite
        ? FloatingActionButton.extended(
            heroTag: 'create-${widget.spec.endpoint}',
            onPressed: () => _openEditor(),
            backgroundColor: colors.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            icon: const Icon(Icons.add_rounded),
            label: Text('New ${widget.spec.singular}'),
          )
        : null;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: canImportInvoice
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.extended(
                  heroTag: 'import-invoice',
                  onPressed: _openInvoiceImport,
                  backgroundColor: JadeTheme.gold,
                  foregroundColor: Colors.black87,
                  icon: const Icon(Icons.document_scanner_outlined),
                  label: const Text('Scan invoice'),
                ),
                if (createButton != null) ...[
                  const SizedBox(height: 12),
                  createButton,
                ],
              ],
            )
          : createButton,
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 8),
            child: JadeSearchField(
              controller: _search,
              hintText: widget.spec.searchHint,
              onSearch: (_) => _load(),
            ),
          ),
          if (!_loading &&
              (_rows.isNotEmpty || widget.spec.supportsInactiveFilter))
            Padding(
              padding: EdgeInsets.fromLTRB(hPad + 2, 2, hPad - 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _total > 0
                          ? '${_rows.length} of $_total ${widget.spec.title.toLowerCase()}'
                          : '${_rows.length} records',
                      style: TextStyle(fontSize: 13, color: colors.muted),
                    ),
                  ),
                  if (widget.spec.supportsInactiveFilter)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: const Text('Inactive'),
                        selected: _includeInactive,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (value) {
                          setState(() => _includeInactive = value);
                          _load();
                        },
                      ),
                    ),
                  if (widget.spec.supportsGallery)
                    _ViewToggle(
                      gallery: _gallery,
                      onChanged: (value) => setState(() => _gallery = value),
                    ),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: _loading
                  ? const LoadingState(label: 'Sketching the ledger…')
                  : _error != null && _rows.isEmpty
                  ? ListView(
                      padding: ResponsiveLayout.listPadding(context),
                      children: [InlineError(message: _error!, onRetry: _load)],
                    )
                  : _rows.isEmpty
                  ? ListView(
                      padding: const EdgeInsets.all(32),
                      children: [
                        const SizedBox(height: 70),
                        Icon(widget.spec.icon, size: 52, color: colors.muted),
                        const SizedBox(height: 14),
                        Text(
                          'No ${widget.spec.title.toLowerCase()} found',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Pull to refresh or create a new record.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    )
                  : _gallery
                  ? _buildGallery(colors, hPad)
                  : _buildList(colors, hPad),
            ),
          ),
        ],
      ),
    );
  }

  Widget? _actionsMenu(Json row) {
    if (!widget.spec.canWrite) return null;
    final isSupplier = widget.spec.endpoint == 'suppliers';
    final inactive = row['isActive'] == false;
    return PopupMenuButton<String>(
      onSelected: (action) {
        if (action == 'edit') _openEditor(row);
        if (action == 'adjust') _openStockAdjustment(row);
        if (action == 'delete') _remove(row);
        if (action == 'reactivate') _reactivate(row);
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'edit', child: Text('Edit details')),
        if (widget.spec.endpoint == 'inventory/products')
          const PopupMenuItem(
            value: 'adjust',
            child: Text('Adjust stock (audited)'),
          ),
        if (isSupplier && inactive)
          const PopupMenuItem(value: 'reactivate', child: Text('Reactivate')),
        if (isSupplier && !inactive)
          const PopupMenuItem(value: 'delete', child: Text('Deactivate')),
        if (widget.spec.canDelete && !isSupplier)
          const PopupMenuItem(value: 'delete', child: Text('Delete')),
      ],
    );
  }

  Widget _footer(JadeColors colors) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    if (_loadingMore) {
      return Padding(
        padding: EdgeInsets.fromLTRB(0, 22, 0, 96 + safeBottom),
        child: const Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_page >= _totalPages && _totalPages > 1) {
      return Padding(
        padding: EdgeInsets.fromLTRB(0, 22, 0, 96 + safeBottom),
        child: Text(
          'All $_total records loaded',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: colors.muted),
        ),
      );
    }
    return SizedBox(height: 96 + safeBottom);
  }

  Widget _buildList(JadeColors colors, double hPad) {
    final isInventory = widget.spec.supportsGallery;
    return ListView.separated(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 24),
      itemCount: _rows.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (index == _rows.length) return _footer(colors);
        final row = _rows[index];
        // The card *is* a Material, not a coloured Container: ListTile paints its
        // background and ink splashes on the nearest Material ancestor, so a
        // DecoratedBox in between hides every tap.
        return Material(
          color: colors.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: colors.line),
            borderRadius: BorderRadius.circular(18),
          ),
          child: ListTile(
            onTap: () => _openDetail(row),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 9,
            ),
            leading: isInventory
                ? ProductImage(
                    row: row,
                    width: 52,
                    height: 52,
                    borderRadius: 13,
                    cacheWidth: 140,
                  )
                : CircleAvatar(
                    backgroundColor: colors.primaryContainer,
                    foregroundColor: colors.primary,
                    child: Icon(widget.spec.icon, size: 20),
                  ),
            title: Text(
              widget.spec.titleOf(row),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                widget.spec.subtitleOf(row),
                style: const TextStyle(height: 1.45),
              ),
            ),
            isThreeLine: true,
            trailing: _actionsMenu(row),
          ),
        );
      },
    );
  }

  Widget _buildGallery(JadeColors colors, double hPad) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1.0)
        .clamp(1.0, 1.4);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 820
            ? 4
            : constraints.maxWidth >= 560
            ? 3
            : 2;
        return GridView.builder(
          controller: _scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 100 + safeBottom),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent: 256 * textScale,
          ),
          itemCount: _rows.length + 1,
          itemBuilder: (context, index) {
            if (index == _rows.length) {
              return const SizedBox.shrink();
            }
            final row = _rows[index];
            final stock = row['stockLevel'] ?? row['totalStock'] ?? 0;
            final lowStock =
                stock is num && stock <= (row['reorderPoint'] ?? 0);
            return Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border.all(color: colors.line),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 5,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ProductImage(row: row, cacheWidth: 480),
                        if (widget.spec.canWrite)
                          Positioned(
                            top: 4,
                            right: 4,
                            child: Container(
                              decoration: BoxDecoration(
                                color: colors.surface.withValues(alpha: 0.9),
                                shape: BoxShape.circle,
                              ),
                              child: _actionsMenu(row),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: InkWell(
                      onTap: () => _openDetail(row),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.spec.titleOf(row),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${row['sku'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.muted,
                              ),
                            ),
                            const Spacer(),
                            Row(
                              children: [
                                Expanded(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      money(row['sellingPricePesewas']),
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14,
                                        color: colors.primary,
                                        fontFeatures: JadeTheme.tabularFigures,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: lowStock
                                        ? colors.danger.withValues(alpha: 0.12)
                                        : colors.primaryContainer,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '$stock u',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: lowStock
                                          ? colors.danger
                                          : colors.primary,
                                      fontFeatures: JadeTheme.tabularFigures,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.gallery, required this.onChanged});

  final bool gallery;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    Widget option(IconData icon, bool value, String tooltip) {
      final active = gallery == value;
      return IconButton(
        tooltip: tooltip,
        onPressed: active ? null : () => onChanged(value),
        icon: Icon(icon, size: 19),
        style: IconButton.styleFrom(
          backgroundColor: active ? colors.primaryContainer : null,
          foregroundColor: active ? colors.primary : colors.muted,
          visualDensity: VisualDensity.compact,
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        option(Icons.view_agenda_outlined, false, 'Compact list'),
        const SizedBox(width: 2),
        option(Icons.grid_view_rounded, true, 'Photo gallery'),
      ],
    );
  }
}

class RecordEditor extends StatefulWidget {
  const RecordEditor({
    super.key,
    required this.session,
    required this.spec,
    this.row,
  });
  final SessionController session;
  final ModuleSpec spec;
  final Json? row;

  @override
  State<RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<RecordEditor> {
  final _form = GlobalKey<FormState>();
  final _controllers = <String, TextEditingController>{};
  final _values = <String, String>{};
  final _optionLists = <String, List<SelectOption>>{};
  bool _optionsLoading = false;
  bool _saving = false;
  String? _error;

  /// What the last studio trip proved about the photo ("background removed…"),
  /// so the manager knows the card matches the rest of the catalogue.
  String? _photoNote;

  bool get _isProduct => widget.spec.endpoint == 'inventory/products';

  /// Frame, cut out and enhance a photo, then keep it as the product's image.
  Future<void> _changePhoto() async {
    final result = await openProductPhotoStudio(
      context,
      widget.session,
      productName: _values['name']?.trim(),
    );
    if (result == null || !mounted) return;
    setState(() {
      _values['imageUrl'] = result.url;
      _controllers['imageUrl']?.value = TextEditingValue(text: result.url);
      final size = result.kb > 0 ? '${result.kb} KB · ' : '';
      _photoNote = result.isClean
          ? 'Background removed · $size$kProductPhotoSpec'
          : !result.transparent
          ? 'No plain backdrop found, so the photo was enhanced but not cut out. '
                'Shoot the product on plain paper for a transparent card.'
          : result.fragments > 1
          ? 'Cut out in ${result.fragments} pieces — the frame held more than the '
                'product. Shoot the pack alone for a clean card.'
          : 'Cut out, but the product was close to its surface in colour — a '
                'plain contrasting backdrop gives a cleaner card.';
    });
  }

  @override
  void initState() {
    super.initState();
    for (final field in widget.spec.fields) {
      final raw = widget.row?[field.key];
      final value = raw == null
          ? ''
          : field.money
          ? ((raw as num?)?.toDouble() ?? 0) / 100
          : '$raw';
      _controllers[field.key] = TextEditingController(
        text: field.options == null && field.optionsEndpoint == null
            ? '$value'
            : '',
      );
      _values[field.key] = '$value';
    }
    _loadOptions();
  }

  Future<void> _loadOptions() async {
    final fields = widget.spec.fields
        .where((field) => field.optionsEndpoint != null)
        .toList();
    if (fields.isEmpty) return;
    setState(() => _optionsLoading = true);
    for (final field in fields) {
      try {
        final raw = await widget.session.api.get(field.optionsEndpoint!);
        final rows = raw is Map ? raw['data'] : raw;
        _optionLists[field.key] = rows is List
            ? dedupeOptions(
                rows
                    .whereType<Map>()
                    .map((row) {
                      final json = Map<String, dynamic>.from(row);
                      return SelectOption(
                        '${json[field.optionValueKey] ?? ''}',
                        '${json[field.optionLabelKey] ?? 'Unnamed'}',
                      );
                    })
                    .where((option) => option.value.isNotEmpty)
                    .toList(),
              )
            : const [];
      } catch (_) {
        _optionLists[field.key] = const [];
      }
    }
    if (mounted) setState(() => _optionsLoading = false);
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final body = <String, dynamic>{};
      for (final field in widget.spec.fields) {
        if (field.createOnly && widget.row != null) continue;
        var value = _values[field.key]?.trim() ?? '';
        if (value.isEmpty) continue;
        if (field.money) value = value.replaceAll(',', '');
        body[field.key] = field.money
            ? (double.parse(value) * 100).round()
            : field.number
            ? int.parse(value)
            : value;
      }
      final id = widget.row?['id'];
      if (id == null &&
          (widget.spec.endpoint == 'staff' ||
              widget.spec.endpoint == 'expenses')) {
        body['storeId'] = widget.session.activeStoreId;
      }
      final path = id == null
          ? widget.spec.endpoint
          : '${widget.spec.endpoint}/$id';
      final kind = id == null
          ? 'New ${widget.spec.singular}'
          : 'Update ${widget.spec.singular}';
      dynamic result;
      if (id == null) {
        result = await widget.session.api.postWithDraft(
          path,
          body: body,
          kind: kind,
        );
      } else {
        result = await widget.session.api.putWithDraft(
          path,
          body: body,
          kind: kind,
        );
      }
      if (!mounted) return;
      if (result == null) {
        // Queued offline — pop with a special signal so the list knows a draft
        // was saved rather than a live record created.
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'You\'re offline — draft saved. '
              'It will be sent when you reconnect.',
            ),
          ),
        );
        Navigator.pop(context, true); // still refresh the list
      } else {
        Navigator.pop(context, true);
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Check the values and try again.';
        });
      }
    }
  }

  Widget _buildField(FieldSpec field, {required bool isLast}) {
    final options =
        field.options ?? _optionLists[field.key] ?? const <SelectOption>[];
    final hasOptions = field.options != null || field.optionsEndpoint != null;
    if (hasOptions) {
      final initial =
          options.any((option) => option.value == _values[field.key])
          ? _values[field.key]
          : null;
      return DropdownButtonFormField<String>(
        key: ValueKey('${field.key}-${options.length}-${initial ?? ''}'),
        initialValue: initial,
        decoration: InputDecoration(
          labelText: field.label,
          helperText: _optionsLoading ? 'Loading choices…' : field.hint,
        ),
        items: [
          for (final option in options)
            DropdownMenuItem(value: option.value, child: Text(option.label)),
        ],
        onChanged: _optionsLoading
            ? null
            : (value) => setState(() => _values[field.key] = value ?? ''),
        validator: (value) => field.required && (value == null || value.isEmpty)
            ? 'Required'
            : null,
      );
    }

    final kind = field.resolvedKind;
    final keyboardType = switch (kind) {
      FieldKind.money => const TextInputType.numberWithOptions(decimal: true),
      FieldKind.number || FieldKind.pin => TextInputType.number,
      FieldKind.email => TextInputType.emailAddress,
      FieldKind.phone => TextInputType.phone,
      FieldKind.url => TextInputType.url,
      FieldKind.multiline => TextInputType.multiline,
      FieldKind.text => TextInputType.text,
    };
    final formatters = switch (kind) {
      FieldKind.money => [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
      FieldKind.number ||
      FieldKind.pin => [FilteringTextInputFormatter.digitsOnly],
      _ => null,
    };

    return TextFormField(
      controller: _controllers[field.key],
      keyboardType: keyboardType,
      inputFormatters: formatters,
      autocorrect: kind != FieldKind.email && kind != FieldKind.url,
      maxLength: kind == FieldKind.pin ? 6 : null,
      maxLines: kind == FieldKind.multiline ? 3 : 1,
      textInputAction: kind == FieldKind.multiline
          ? TextInputAction.newline
          : isLast
          ? TextInputAction.done
          : TextInputAction.next,
      scrollPadding: const EdgeInsets.only(bottom: 120),
      onFieldSubmitted: (_) {
        if (isLast) {
          if (!_saving) _save();
        } else {
          FocusScope.of(context).nextFocus();
        }
      },
      onChanged: (value) => _values[field.key] = value,
      decoration: InputDecoration(
        labelText: field.label,
        hintText: field.hint,
        counterText: '',
      ),
      validator: (value) {
        final text = value?.trim() ?? '';
        if (field.required && text.isEmpty) return 'Required';
        if (text.isNotEmpty &&
            field.money &&
            double.tryParse(text.replaceAll(',', '')) == null) {
          return 'Enter a valid amount';
        }
        if (text.isNotEmpty && field.number && int.tryParse(text) == null) {
          return 'Enter a whole number';
        }
        if (kind == FieldKind.pin &&
            text.isNotEmpty &&
            !RegExp(r'^\d{4,6}$').hasMatch(text)) {
          return 'Use 4 to 6 digits';
        }
        return null;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final visibleFields = [
      for (final field in widget.spec.fields)
        if (!(field.createOnly && widget.row != null)) field,
    ];
    final maxHeight = MediaQuery.sizeOf(context).height * 0.92;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${widget.row == null ? 'New' : 'Edit'} ${widget.spec.singular}',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              widget.spec.title,
                              style: TextStyle(color: colors.muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  if (_isProduct) ...[
                    _PhotoTile(
                      imageUrl: _values['imageUrl'] ?? '',
                      note: _photoNote,
                      onTap: _saving ? null : _changePhoto,
                    ),
                    const SizedBox(height: 18),
                  ],
                  const SizedBox(height: 20),
                  if (_error != null) ...[
                    InlineError(message: _error!),
                    const SizedBox(height: 14),
                  ],
                  for (var i = 0; i < visibleFields.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _buildField(
                        visibleFields[i],
                        isLast: i == visibleFields.length - 1,
                      ),
                    ),
                  const SizedBox(height: 6),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Theme.of(context).colorScheme.onPrimary,
                            ),
                          )
                        : Text(
                            widget.row == null
                                ? 'Create record'
                                : 'Save changes',
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The product's pack shot, editable in place. Tapping opens the photo studio,
/// which frames the shot, strips the backdrop, enhances it and returns a
/// transparent card that matches the rest of the catalogue.
class _PhotoTile extends StatelessWidget {
  const _PhotoTile({required this.imageUrl, required this.note, this.onTap});

  final String imageUrl;
  final String? note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final hasPhoto = imageUrl.trim().isNotEmpty;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.line),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: colors.surfaceAlt,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: hasPhoto
                    ? ProductImage(
                        row: {'imageUrl': imageUrl},
                        width: 72,
                        height: 72,
                        fit: BoxFit.contain,
                        cacheWidth: 216,
                      )
                    : Icon(
                        Icons.add_a_photo_outlined,
                        size: 22,
                        color: colors.muted,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasPhoto ? 'Change photo' : 'Add a photo',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      note ??
                          'Shoot the product on a plain, light surface — the '
                              'backdrop is removed and it is saved as a '
                              'transparent $kProductPhotoSpec card.',
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.edit_rounded, size: 18, color: colors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class StockAdjustmentSheet extends StatefulWidget {
  const StockAdjustmentSheet({
    super.key,
    required this.session,
    required this.product,
  });

  final SessionController session;
  final Json product;

  @override
  State<StockAdjustmentSheet> createState() => _StockAdjustmentSheetState();
}

class _StockAdjustmentSheetState extends State<StockAdjustmentSheet> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _cost = TextEditingController();
  final _notes = TextEditingController();
  String _type = 'adjustment_in';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _quantity.dispose();
    _cost.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final adjustBody = <String, dynamic>{
        'productId': widget.product['id'],
        'storeId': widget.session.activeStoreId,
        'type': _type,
        'quantity': int.parse(_quantity.text),
        if (_cost.text.trim().isNotEmpty)
          'costPricePesewas': (double.parse(_cost.text) * 100).round(),
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      };
      final result = await widget.session.api.postWithDraft(
        'inventory/adjustments',
        body: adjustBody,
        kind: 'Stock adjustment — ${widget.product['name'] ?? 'product'}',
      );
      if (!mounted) return;
      if (result == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Offline — stock adjustment saved as draft.'),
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
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Audited stock adjustment',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${widget.product['name'] ?? 'Product'} · every unit writes a signed stock movement',
                    style: TextStyle(color: colors.muted),
                  ),
                  const SizedBox(height: 18),
                  if (_error != null) ...[
                    InlineError(message: _error!),
                    const SizedBox(height: 14),
                  ],
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'adjustment_in',
                        label: Text('Add units'),
                      ),
                      ButtonSegment(
                        value: 'adjustment_out',
                        label: Text('Remove units'),
                      ),
                    ],
                    selected: {_type},
                    onSelectionChanged: (value) =>
                        setState(() => _type = value.first),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _quantity,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    decoration: const InputDecoration(labelText: 'Quantity'),
                    validator: (value) {
                      final parsed = int.tryParse(value ?? '');
                      if (parsed == null || parsed < 1) {
                        return 'Enter at least 1 unit';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _cost,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.next,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                    ],
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    decoration: const InputDecoration(
                      labelText: 'Unit cost (GH₵, optional for additions)',
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isNotEmpty && double.tryParse(text) == null) {
                        return 'Enter a valid amount';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _notes,
                    maxLines: 3,
                    textInputAction: TextInputAction.done,
                    textCapitalization: TextCapitalization.sentences,
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    onFieldSubmitted: (_) => _saving ? null : _save(),
                    decoration: const InputDecoration(
                      labelText: 'Reason / notes',
                      hintText: 'Required for a useful audit trail',
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Explain why the count changed'
                        : null,
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Theme.of(context).colorScheme.onPrimary,
                            ),
                          )
                        : const Text('Write stock movement'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
