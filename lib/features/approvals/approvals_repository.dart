import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/session.dart';

/// Managerial work that waits for a decision. Each kind maps to the API module
/// that owns it — the mobile app is a thin, auditable front-end over the same
/// endpoints the web admin uses, so the two can never drift.
enum ApprovalKind {
  eod,
  refund,
  expense,
  purchaseOrder,
  authorization,
  transfer,
}

extension ApprovalKindX on ApprovalKind {
  String get label => switch (this) {
    ApprovalKind.eod => 'End of day',
    ApprovalKind.refund => 'Refund',
    ApprovalKind.expense => 'Expense',
    ApprovalKind.purchaseOrder => 'Purchase order',
    ApprovalKind.authorization => 'Payment request',
    ApprovalKind.transfer => 'Stock transfer',
  };

  IconData get icon => switch (this) {
    ApprovalKind.eod => Icons.point_of_sale_outlined,
    ApprovalKind.refund => Icons.assignment_return_outlined,
    ApprovalKind.expense => Icons.receipt_long_outlined,
    ApprovalKind.purchaseOrder => Icons.inventory_2_outlined,
    ApprovalKind.authorization => Icons.payments_outlined,
    ApprovalKind.transfer => Icons.swap_horiz_outlined,
  };

  /// Expenses are sign-off only — the API has no reject route for them.
  bool get canReject => this != ApprovalKind.expense;

  /// Mirror of the API's `@Roles` guard: expenses need manager level, the rest
  /// clear at supervisor level (root/super_admin bypass everything).
  bool canBeApprovedBy(StaffMember staff) =>
      staff.roleLevel >= (this == ApprovalKind.expense ? 4 : 3);
}

/// A staff member named on an approval record — the submitter, whoever closed
/// the day, or the manager who signed it off.
class StaffRef {
  const StaffRef({required this.firstName, required this.lastName, this.role});

  final String firstName;
  final String lastName;
  final String? role;

  static StaffRef? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final first = '${raw['firstName'] ?? ''}'.trim();
    final last = '${raw['lastName'] ?? ''}'.trim();
    if (first.isEmpty && last.isEmpty) return null;
    return StaffRef(
      firstName: first,
      lastName: last,
      role: raw['role'] is String ? raw['role'] as String : null,
    );
  }

  factory StaffRef.fromStaff(StaffMember staff) => StaffRef(
    firstName: staff.firstName,
    lastName: staff.lastName,
    role: staff.role,
  );

  String get fullName {
    final name = '$firstName $lastName'.trim();
    return name.isEmpty ? 'Unknown staff' : name;
  }

  String get roleLabel => (role ?? '').replaceAll('_', ' ');
}

/// The reconciliation detail behind a store-level EOD record. The API already
/// sends all of these fields on `GET /eod`; the approvals queue used to throw
/// them away and show only the total.
class EodDetail {
  const EodDetail({
    this.businessDate,
    this.autoClosed = false,
    this.systemTotal,
    this.cashTotal,
    this.momoTotal,
    this.cardTotal,
    this.saleCount,
    this.refundTotal,
    this.expenseTotal,
    this.openingFloat,
    this.physicalCashCount,
    this.momoConfirmed,
    this.terminalConfirmed,
    this.terminalVariance,
    this.terminalReportRef,
    this.cashVariance,
    this.momoVariance,
    this.varianceNotes,
    this.closedAt,
    this.approvedAt,
    this.rejectedAt,
    this.initiatedBy,
    this.closedBy,
    this.approvedBy,
    this.rejectedBy,
    this.rejectionReason,
  });

  final String? businessDate;

  /// True when the day was auto-closed by the 11:59pm sweep rather than
  /// counted and closed by a person.
  final bool autoClosed;

  final num? systemTotal;
  final num? cashTotal;
  final num? momoTotal;
  final num? cardTotal;
  final num? saleCount;
  final num? refundTotal;
  final num? expenseTotal;
  final num? openingFloat;
  final num? physicalCashCount;
  final num? momoConfirmed;
  final num? terminalConfirmed;
  final num? terminalVariance;
  final String? terminalReportRef;
  final num? cashVariance;
  final num? momoVariance;
  final String? varianceNotes;
  final String? closedAt;
  final String? approvedAt;
  final String? rejectedAt;
  final StaffRef? initiatedBy;
  final StaffRef? closedBy;
  final StaffRef? approvedBy;
  final StaffRef? rejectedBy;
  final String? rejectionReason;

  /// The API stores `cashVariance = physicalCashCount - expectedCash`, so the
  /// expected drawer cash is recoverable exactly from the stored count and
  /// variance — including the opening float, cash refunds and expenses.
  num? get expectedCash => physicalCashCount != null && cashVariance != null
      ? physicalCashCount! - cashVariance!
      : null;

  /// `momoVariance = momoConfirmed - expectedMomo`.
  num? get expectedMomo => momoConfirmed != null && momoVariance != null
      ? momoConfirmed! - momoVariance!
      : null;

  bool get hasVariance {
    int? rounded(num? value) => value?.round();
    return (rounded(cashVariance) ?? 0) != 0 ||
        (rounded(momoVariance) ?? 0) != 0 ||
        (rounded(terminalVariance) ?? 0) != 0;
  }

  EodDetail copyWith({
    StaffRef? approvedBy,
    String? approvedAt,
    StaffRef? rejectedBy,
    String? rejectedAt,
    String? rejectionReason,
  }) => EodDetail(
    businessDate: businessDate,
    autoClosed: autoClosed,
    systemTotal: systemTotal,
    cashTotal: cashTotal,
    momoTotal: momoTotal,
    cardTotal: cardTotal,
    saleCount: saleCount,
    refundTotal: refundTotal,
    expenseTotal: expenseTotal,
    openingFloat: openingFloat,
    physicalCashCount: physicalCashCount,
    momoConfirmed: momoConfirmed,
    terminalConfirmed: terminalConfirmed,
    terminalVariance: terminalVariance,
    terminalReportRef: terminalReportRef,
    cashVariance: cashVariance,
    momoVariance: momoVariance,
    varianceNotes: varianceNotes,
    closedAt: closedAt,
    approvedAt: approvedAt ?? this.approvedAt,
    rejectedAt: rejectedAt ?? this.rejectedAt,
    initiatedBy: initiatedBy,
    closedBy: closedBy,
    approvedBy: approvedBy ?? this.approvedBy,
    rejectedBy: rejectedBy ?? this.rejectedBy,
    rejectionReason: rejectionReason ?? this.rejectionReason,
  );

  /// Fills gaps in a decision response with what the queue already knew.
  /// `POST /eod/:id/approve` echoes the record columns and the approver, but
  /// not the `initiatedBy`/`closedBy` relations the list carried.
  EodDetail mergedWith(EodDetail previous) => EodDetail(
    businessDate: businessDate ?? previous.businessDate,
    autoClosed: autoClosed || previous.autoClosed,
    systemTotal: systemTotal ?? previous.systemTotal,
    cashTotal: cashTotal ?? previous.cashTotal,
    momoTotal: momoTotal ?? previous.momoTotal,
    cardTotal: cardTotal ?? previous.cardTotal,
    saleCount: saleCount ?? previous.saleCount,
    refundTotal: refundTotal ?? previous.refundTotal,
    expenseTotal: expenseTotal ?? previous.expenseTotal,
    openingFloat: openingFloat ?? previous.openingFloat,
    physicalCashCount: physicalCashCount ?? previous.physicalCashCount,
    momoConfirmed: momoConfirmed ?? previous.momoConfirmed,
    terminalConfirmed: terminalConfirmed ?? previous.terminalConfirmed,
    terminalVariance: terminalVariance ?? previous.terminalVariance,
    terminalReportRef: terminalReportRef ?? previous.terminalReportRef,
    cashVariance: cashVariance ?? previous.cashVariance,
    momoVariance: momoVariance ?? previous.momoVariance,
    varianceNotes: varianceNotes ?? previous.varianceNotes,
    closedAt: closedAt ?? previous.closedAt,
    approvedAt: approvedAt ?? previous.approvedAt,
    rejectedAt: rejectedAt ?? previous.rejectedAt,
    initiatedBy: initiatedBy ?? previous.initiatedBy,
    closedBy: closedBy ?? previous.closedBy,
    approvedBy: approvedBy ?? previous.approvedBy,
    rejectedBy: rejectedBy ?? previous.rejectedBy,
    rejectionReason: rejectionReason ?? previous.rejectionReason,
  );
}

/// One staff member's shift for a business date, shown inside the store EOD
/// approval so the approver can see who counted what before signing off.
class StaffShift {
  const StaffShift({
    required this.id,
    this.staff,
    this.status,
    this.systemTotal,
    this.saleCount,
    this.cashTotal,
    this.physicalCashCount,
    this.cashVariance,
    this.momoConfirmed,
    this.momoVariance,
    this.varianceNotes,
    this.autoClosed = false,
    this.openedAt,
    this.closedAt,
    this.approvedBy,
    this.approvedAt,
  });

  final String id;
  final StaffRef? staff;
  final String? status;
  final num? systemTotal;
  final num? saleCount;
  final num? cashTotal;
  final num? physicalCashCount;
  final num? cashVariance;
  final num? momoConfirmed;
  final num? momoVariance;
  final String? varianceNotes;
  final bool autoClosed;
  final String? openedAt;
  final String? closedAt;
  final StaffRef? approvedBy;
  final String? approvedAt;
}

class ApprovalItem {
  ApprovalItem({
    required this.kind,
    required this.id,
    required this.title,
    required this.subtitle,
    this.amountPesewas,
    this.status,
    this.createdAt,
    this.eod,
  });

  final ApprovalKind kind;
  final String id;
  final String title;
  final String subtitle;
  final num? amountPesewas;
  final String? status;
  final String? createdAt;

  /// Set for [ApprovalKind.eod] rows — the breakdown behind the amount.
  final EodDetail? eod;

  ApprovalItem copyWith({String? status, String? subtitle, EodDetail? eod}) =>
      ApprovalItem(
        kind: kind,
        id: id,
        title: title,
        subtitle: subtitle ?? this.subtitle,
        amountPesewas: amountPesewas,
        status: status ?? this.status,
        createdAt: createdAt,
        eod: eod ?? this.eod,
      );
}

/// Result of reading every approval queue. [incomplete] is true when at least
/// one queue could not be reached (offline, timeout, server fault) — the
/// remaining items are still real, but an empty list is *not* a confirmed
/// all-clear and callers must say so instead of celebrating.
class ApprovalsResult {
  const ApprovalsResult({
    required this.items,
    this.incomplete = false,
    this.hasMore = false,
  });

  final List<ApprovalItem> items;
  final bool incomplete;

  /// True while at least one queue still has older pages on the server that
  /// [ApprovalsFeed.loadMore] can fetch.
  final bool hasMore;
}

class ApprovalsRepository {
  ApprovalsRepository(this._api);

  final ApiClient _api;

  /// Pull the first page of every approval queue in parallel. A queue the
  /// signed-in role cannot read (403/404) must not hide the others, so it
  /// degrades to an empty list; a network or server failure marks the whole
  /// result incomplete instead.
  Future<ApprovalsResult> loadPendingResult() => createFeed().loadFirst();

  /// Opens a stateful pager over the six queues. [ApprovalsFeed.loadMore] asks
  /// the API for the next page of every queue that still has one, appends any
  /// newly waiting rows and re-sorts the merged list newest-first.
  ApprovalsFeed createFeed({int queuePageSize = 50}) =>
      ApprovalsFeed._(this, pageSize: queuePageSize);

  /// Convenience wrapper for callers that only need the rows.
  Future<List<ApprovalItem>> loadPending() async =>
      (await loadPendingResult()).items;

  /// Sends a decision. EOD endpoints echo the decided record, so the caller
  /// gets the updated item (new status, approver, approval time) back for the
  /// confirmation sheet; other kinds return null and rely on the queue reload.
  Future<ApprovalItem?> approve(ApprovalItem item, {String? note}) async {
    final body = {if (note != null && note.isNotEmpty) 'notes': note};
    switch (item.kind) {
      case ApprovalKind.eod:
        final raw = await _api.post('eod/${item.id}/approve');
        return _mergeEod(item, raw);
      case ApprovalKind.refund:
        await _api.post('refunds/${item.id}/approve');
      case ApprovalKind.expense:
        await _api.patch('expenses/${item.id}/approve');
      case ApprovalKind.purchaseOrder:
        await _api.put(
          'suppliers/purchase-orders/${item.id}/approve',
          body: body,
        );
      case ApprovalKind.authorization:
        await _api.put('payment-authorizations/${item.id}/approve');
      case ApprovalKind.transfer:
        await _api.put('inventory/transfers/${item.id}/approve', body: body);
    }
    return null;
  }

  Future<ApprovalItem?> reject(
    ApprovalItem item, {
    required String reason,
  }) async {
    switch (item.kind) {
      case ApprovalKind.eod:
        final raw = await _api.post(
          'eod/${item.id}/reject',
          body: {'reason': reason},
        );
        return _mergeEod(item, raw);
      case ApprovalKind.refund:
        await _api.post('refunds/${item.id}/reject', body: {'reason': reason});
      case ApprovalKind.expense:
        throw ApiException(
          'Expenses have no reject endpoint. Edit or delete the expense in the '
          'web admin instead — nothing was changed here.',
        );
      case ApprovalKind.purchaseOrder:
        await _api.put(
          'suppliers/purchase-orders/${item.id}/reject',
          body: {'notes': reason},
        );
      case ApprovalKind.authorization:
        await _api.put(
          'payment-authorizations/${item.id}/reject',
          body: {'reason': reason},
        );
      case ApprovalKind.transfer:
        await _api.put(
          'inventory/transfers/${item.id}/reject',
          body: {'reason': reason},
        );
    }
    return null;
  }

  /// Per-staff shifts for one business date. A failed or forbidden read
  /// degrades to an empty list — the store-level EOD record is still complete
  /// on its own.
  Future<List<StaffShift>> loadShiftsForDate(String? businessDate) async {
    if (businessDate == null || businessDate.isEmpty) return const [];
    try {
      final raw = await _api.get(
        'eod/shifts',
        query: {'businessDate': businessDate, 'page': 1, 'limit': 50},
      );
      final rows = raw is List
          ? raw
          : raw is Map
          ? (raw['data'] ?? raw['items'] ?? const [])
          : const [];
      if (rows is! List) return const [];
      return [
        for (final row in rows)
          if (row is Map) _mapShift(Map<String, dynamic>.from(row)),
      ];
    } catch (_) {
      return const [];
    }
  }

  ApprovalItem _mergeEod(ApprovalItem item, dynamic raw) {
    if (raw is! Map) return item;
    final updated = _mapEod(Map<String, dynamic>.from(raw));
    final mapped = updated.eod;
    if (mapped == null) return updated;
    final eod = item.eod == null ? mapped : mapped.mergedWith(item.eod!);
    return updated.copyWith(subtitle: _eodSubtitle(eod), eod: eod);
  }

  StaffShift _mapShift(Map<String, dynamic> row) {
    final notes = pickString(row, ['varianceNotes']);
    final autoClosed =
        row['autoClosed'] == true ||
        (notes?.toLowerCase().startsWith('auto-closed') ?? false);
    return StaffShift(
      id: '${row['id']}',
      staff: StaffRef.fromJson(row['staff']),
      status: row['status'] as String?,
      systemTotal: pickAmount(row, ['systemTotal']),
      saleCount: pickAmount(row, ['systemSaleCount']),
      cashTotal: pickAmount(row, ['systemCashTotal']),
      physicalCashCount: pickAmount(row, ['physicalCashCount']),
      cashVariance: pickAmount(row, ['cashVariance']),
      momoConfirmed: pickAmount(row, ['momoConfirmed']),
      momoVariance: pickAmount(row, ['momoVariance']),
      varianceNotes: notes,
      autoClosed: autoClosed,
      openedAt: pickString(row, ['openedAt']),
      closedAt: pickString(row, ['closedAt']),
      approvedBy: StaffRef.fromJson(row['approvedBy']),
      approvedAt: pickString(row, ['approvedAt']),
    );
  }

  Future<_QueuePage> _fetchPagedQueue({
    required String path,
    required Map<String, dynamic>? baseQuery,
    required ApprovalItem Function(Map<String, dynamic> row) map,
    required int page,
    required int limit,
    required bool paginated,
  }) async {
    final query = <String, dynamic>{
      ...?baseQuery,
      if (paginated) 'page': page,
      if (paginated) 'limit': limit,
    };
    final raw = await _api.get(path, query: query.isEmpty ? null : query);
    final parsed = _parseQueuePage(raw, requestedPage: page, limit: limit);
    return _QueuePage(
      items: [for (final row in parsed.rows) map(row)],
      exhausted: parsed.exhausted,
    );
  }

  /// A row is waiting on us unless the API says it is already decided.
  /// Transfers only clear through approve while they are `pending_approval` —
  /// `in_transit` still needs receiving, which is a different action.
  bool _awaitsDecision(ApprovalItem item) {
    final status = (item.status ?? '').toLowerCase();
    if (status.isEmpty) return true; // shape unknown — better to show than hide
    if (item.kind == ApprovalKind.transfer) return status.contains('pending');
    const decided = {
      'approved',
      'completed',
      'received',
      'rejected',
      'cancelled',
      'voided',
      'paid',
      'disbursed',
      'closed',
      'expired',
      'settled',
    };
    return !decided.contains(status);
  }

  ApprovalItem _mapEod(Map<String, dynamic> row) {
    final date = pickString(row, ['businessDate', 'recordDate', 'date']);
    final notes = pickString(row, ['varianceNotes']);
    final closedAt = pickString(row, ['closedAt']);
    final hasCloser =
        row['closedBy'] is Map ||
        (row['closedById'] is String &&
            (row['closedById'] as String).isNotEmpty);
    final autoClosed =
        (notes?.toLowerCase().startsWith('auto-closed') ?? false) ||
        (closedAt != null && !hasCloser);
    final detail = EodDetail(
      businessDate: date,
      autoClosed: autoClosed,
      systemTotal: pickAmount(row, [
        'systemTotal',
        'totalSalesPesewas',
        'totalPesewas',
        'expectedCashPesewas',
        'closingBalancePesewas',
      ]),
      cashTotal: pickAmount(row, ['systemCashTotal']),
      momoTotal: pickAmount(row, ['systemMomoTotal']),
      cardTotal: pickAmount(row, ['systemCardTotal']),
      saleCount: pickAmount(row, ['systemSaleCount']),
      refundTotal: pickAmount(row, ['systemRefundTotal']),
      expenseTotal: pickAmount(row, ['systemExpenseTotal']),
      openingFloat: pickAmount(row, ['openingFloat']),
      physicalCashCount: pickAmount(row, ['physicalCashCount']),
      momoConfirmed: pickAmount(row, ['momoConfirmed']),
      terminalConfirmed: pickAmount(row, ['terminalConfirmed']),
      terminalVariance: pickAmount(row, ['terminalVariance']),
      terminalReportRef: pickString(row, ['terminalReportRef']),
      cashVariance: pickAmount(row, ['cashVariance']),
      momoVariance: pickAmount(row, ['momoVariance']),
      varianceNotes: notes,
      closedAt: closedAt,
      approvedAt: pickString(row, ['approvedAt']),
      rejectedAt: pickString(row, ['rejectedAt']),
      initiatedBy: StaffRef.fromJson(row['initiatedBy']),
      closedBy: StaffRef.fromJson(row['closedBy']),
      approvedBy: StaffRef.fromJson(row['approvedBy']),
      rejectedBy: StaffRef.fromJson(row['rejectedBy']),
      rejectionReason: pickString(row, ['rejectionReason']),
    );
    return ApprovalItem(
      kind: ApprovalKind.eod,
      id: '${row['id']}',
      title: 'EOD ${date ?? ''}'.trim(),
      subtitle: _eodSubtitle(detail),
      amountPesewas: detail.systemTotal,
      status: row['status'] as String?,
      createdAt: pickString(row, ['createdAt', 'businessDate']),
      eod: detail,
    );
  }

  /// Card subtitle: what a manager needs at a glance before opening the sheet.
  String _eodSubtitle(EodDetail detail) {
    final parts = <String>[];
    if (detail.autoClosed) {
      parts.add('Auto-closed by system');
    } else if (detail.closedBy != null) {
      parts.add('Closed by ${detail.closedBy!.fullName}');
    } else if (detail.initiatedBy != null) {
      parts.add('Opened by ${detail.initiatedBy!.fullName}');
    }
    final sales = detail.saleCount?.round();
    if (sales != null) parts.add('$sales sale${sales == 1 ? '' : 's'}');
    if (detail.hasVariance) {
      parts.add('variance found');
    } else if (detail.closedAt != null) {
      parts.add('balanced');
    }
    if (parts.isEmpty) {
      return detail.businessDate == null
          ? 'Awaiting approval'
          : 'EOD ${detail.businessDate}';
    }
    return parts.join(' · ');
  }

  ApprovalItem _mapRefund(Map<String, dynamic> row) => ApprovalItem(
    kind: ApprovalKind.refund,
    id: '${row['id']}',
    title:
        'Refund · ${(pickString(row, ['reason']) ?? 'requested').replaceAll('_', ' ')}',
    subtitle: pickString(row, ['notes', 'method', 'status']) ?? 'Requested',
    amountPesewas: pickAmount(row, [
      'totalAmountPesewas',
      'refundAmountPesewas',
      'amountPesewas',
    ]),
    status: row['status'] as String?,
    createdAt: row['createdAt'] as String?,
  );

  ApprovalItem _mapExpense(Map<String, dynamic> row) => ApprovalItem(
    kind: ApprovalKind.expense,
    id: '${row['id']}',
    title: pickString(row, ['description', 'title']) ?? 'Expense',
    subtitle: [
      pickString(row, ['categoryName']),
      pickString(row, ['vendor']),
    ].whereType<String>().join(' · '),
    amountPesewas: pickAmount(row, ['amountPesewas', 'totalPesewas']),
    // `expense` has no status column: an approver id *is* the decision.
    status: row['approvedById'] == null ? 'pending' : 'approved',
    createdAt: pickString(row, ['createdAt', 'expenseDate', 'date']),
  );

  ApprovalItem _mapPurchaseOrder(Map<String, dynamic> row) => ApprovalItem(
    kind: ApprovalKind.purchaseOrder,
    id: '${row['id']}',
    title: pickString(row, ['poNumber', 'orderNumber']) ?? 'Purchase order',
    subtitle: [
      pickString(row, ['storeName', 'supplierName']),
      pickString(row, ['paymentStatus']),
    ].whereType<String>().join(' · '),
    amountPesewas: pickAmount(row, [
      'totalPesewas',
      'totalAmountPesewas',
      'subtotalPesewas',
    ]),
    status: row['status'] as String?,
    createdAt: row['createdAt'] as String?,
  );

  ApprovalItem _mapAuthorization(Map<String, dynamic> row) => ApprovalItem(
    kind: ApprovalKind.authorization,
    id: '${row['id']}',
    title:
        pickString(row, ['title', 'purpose', 'description']) ??
        'Payment request',
    subtitle: [
      pickString(row, ['payeeName', 'payee']),
      pickString(row, ['paymentMethod']),
    ].whereType<String>().join(' · '),
    amountPesewas: pickAmount(row, ['amountPesewas', 'requestedAmountPesewas']),
    status: row['status'] as String?,
    createdAt: row['createdAt'] as String?,
  );

  ApprovalItem _mapTransfer(Map<String, dynamic> row) => ApprovalItem(
    kind: ApprovalKind.transfer,
    id: '${row['id']}',
    title: pickString(row, ['transferNumber', 'reference']) ?? 'Stock transfer',
    subtitle: _transferRoute(row),
    amountPesewas: pickAmount(row, ['totalCostPesewas', 'totalValuePesewas']),
    status: row['status'] as String?,
    createdAt: row['createdAt'] as String?,
  );

  String _transferRoute(Map<String, dynamic> row) {
    String? name(dynamic store) =>
        store is Map ? '${store['name'] ?? store['code'] ?? ''}' : null;
    final from = name(row['fromStore']) ?? pickString(row, ['fromStoreName']);
    final to = name(row['toStore']) ?? pickString(row, ['toStoreName']);
    final units = pickAmount(row, ['totalUnits']);
    return [
      if (from != null && to != null)
        '$from → $to'
      else if (to != null)
        'Into $to',
      if (units != null) '${units.toInt()} units',
    ].join(' · ');
  }
}

/// Normalises one queue response into rows plus whether another page exists.
///
/// Real endpoints return `{ data, meta: { page, limit, total, totalPages } }`;
/// a bare list is accepted for older shapes and mocks, and treated as the only
/// page because there is no cursor metadata to advance safely with.
({List<Map<String, dynamic>> rows, bool exhausted}) _parseQueuePage(
  dynamic raw, {
  required int requestedPage,
  required int limit,
}) {
  if (raw is List) {
    return (
      rows: [
        for (final row in raw)
          if (row is Map) Map<String, dynamic>.from(row),
      ],
      exhausted: true,
    );
  }
  if (raw is! Map) {
    return (rows: const <Map<String, dynamic>>[], exhausted: true);
  }
  final rowsRaw = raw['data'] ?? raw['items'] ?? raw['results'] ?? const [];
  final rows = rowsRaw is List
      ? [
          for (final row in rowsRaw)
            if (row is Map) Map<String, dynamic>.from(row),
        ]
      : <Map<String, dynamic>>[];
  final meta = raw['meta'] is Map ? raw['meta'] as Map : raw;
  final page = _toInt(meta['page']) ?? requestedPage;
  final metaLimit = _toInt(meta['limit']) ?? limit;
  final totalPages = _toInt(meta['totalPages']);
  final total = _toInt(meta['total']);
  final bool exhausted;
  if (rows.isEmpty) {
    exhausted = true;
  } else if (totalPages != null) {
    exhausted = page >= totalPages;
  } else if (total != null) {
    exhausted = page * metaLimit >= total;
  } else {
    exhausted = true;
  }
  return (rows: rows, exhausted: exhausted);
}

int? _toInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

/// Incremental pager over the six approval queues.
///
/// There is no merged `/approvals` endpoint, so pagination happens per queue:
/// [loadFirst] reads page 1 of every queue in parallel and [loadMore] advances
/// only the queues that still have pages. Decided rows are dropped as each page
/// arrives, and pages are scanned forward (bounded) until a waiting row turns
/// up so an all-decided page cannot masquerade as an empty queue.
class ApprovalsFeed {
  ApprovalsFeed._(this._repo, {this.pageSize = 50});

  final ApprovalsRepository _repo;
  final int pageSize;

  static const _maxPagesPerQueue = 5;

  final List<_QueueCursor> _cursors = [];
  final List<ApprovalItem> _items = [];
  final Set<String> _seen = {};
  bool _incomplete = false;
  bool _initialized = false;
  Future<ApprovalsResult>? _moreInFlight;

  /// True while at least one queue still has older pages on the server.
  bool get hasMore => _cursors.any((cursor) => !cursor.exhausted);

  List<_QueueCursor> _buildCursors() => [
    _QueueCursor(kind: ApprovalKind.eod, path: 'eod', map: _repo._mapEod),
    _QueueCursor(
      kind: ApprovalKind.refund,
      path: 'refunds',
      map: _repo._mapRefund,
    ),
    _QueueCursor(
      kind: ApprovalKind.expense,
      path: 'expenses',
      map: _repo._mapExpense,
    ),
    _QueueCursor(
      kind: ApprovalKind.purchaseOrder,
      path: 'suppliers/purchase-orders/store',
      map: _repo._mapPurchaseOrder,
    ),
    _QueueCursor(
      kind: ApprovalKind.authorization,
      path: 'payment-authorizations',
      baseQuery: const {'status': 'pending'},
      map: _repo._mapAuthorization,
    ),
    // Transfers has no page/limit parameters — one read returns the whole set.
    _QueueCursor(
      kind: ApprovalKind.transfer,
      path: 'inventory/transfers',
      map: _repo._mapTransfer,
      paginated: false,
    ),
  ];

  Future<ApprovalsResult> loadFirst() async {
    _cursors
      ..clear()
      ..addAll(_buildCursors());
    _items.clear();
    _seen.clear();
    _incomplete = false;
    _initialized = true;

    final outcomes = await Future.wait(
      _cursors.map((cursor) => _drain(cursor)),
    );
    for (final outcome in outcomes) {
      _merge(outcome);
    }
    _sort();
    return _snapshot();
  }

  Future<ApprovalsResult> loadMore() {
    if (!_initialized) return loadFirst();
    final inFlight = _moreInFlight;
    if (inFlight != null) return inFlight;
    final run = _loadMoreOnce().whenComplete(() => _moreInFlight = null);
    _moreInFlight = run;
    return run;
  }

  Future<ApprovalsResult> _loadMoreOnce() async {
    final active = _cursors.where((cursor) => !cursor.exhausted).toList();
    if (active.isEmpty) return _snapshot();
    final outcomes = await Future.wait(active.map((cursor) => _drain(cursor)));
    for (final outcome in outcomes) {
      _merge(outcome);
    }
    _sort();
    return _snapshot();
  }

  Future<_DrainOutcome> _drain(_QueueCursor cursor) async {
    final collected = <ApprovalItem>[];
    final localSeen = <String>{};
    var incomplete = false;
    var pagesRead = 0;

    while (!cursor.exhausted && pagesRead < _maxPagesPerQueue) {
      pagesRead++;
      final requestedPage = cursor.paginated ? cursor.nextPage : 1;
      try {
        final page = await _repo._fetchPagedQueue(
          path: cursor.path,
          baseQuery: cursor.baseQuery,
          map: cursor.map,
          page: requestedPage,
          limit: pageSize,
          paginated: cursor.paginated,
        );
        if (cursor.paginated) cursor.nextPage++;
        cursor.exhausted = page.exhausted;
        for (final item in page.items) {
          if (!_repo._awaitsDecision(item)) continue;
          final key = '${item.kind.name}:${item.id}';
          if (_seen.contains(key) || !localSeen.add(key)) continue;
          collected.add(item);
        }
        // Stop as soon as this drain produced a waiting row; otherwise move
        // on to the next page (an all-decided page is not an empty queue).
        if (collected.isNotEmpty) break;
      } on ApiException catch (e) {
        if (e.isNetworkFailure || (e.statusCode ?? 0) >= 500) {
          incomplete = true;
        }
        cursor.exhausted = true;
        break;
      } catch (_) {
        incomplete = true;
        cursor.exhausted = true;
        break;
      }
    }
    return _DrainOutcome(items: collected, incomplete: incomplete);
  }

  void _merge(_DrainOutcome outcome) {
    if (outcome.incomplete) _incomplete = true;
    for (final item in outcome.items) {
      final key = '${item.kind.name}:${item.id}';
      if (_seen.add(key)) _items.add(item);
    }
  }

  void _sort() {
    _items.sort((a, b) {
      final byDate = (b.createdAt ?? '').compareTo(a.createdAt ?? '');
      if (byDate != 0) return byDate;
      final byKind = a.kind.index.compareTo(b.kind.index);
      if (byKind != 0) return byKind;
      return a.id.compareTo(b.id);
    });
  }

  ApprovalsResult _snapshot() => ApprovalsResult(
    items: List<ApprovalItem>.unmodifiable(_items),
    incomplete: _incomplete,
    hasMore: hasMore,
  );
}

class _QueueCursor {
  _QueueCursor({
    required this.kind,
    required this.path,
    required this.map,
    this.baseQuery,
    this.paginated = true,
  });

  final ApprovalKind kind;
  final String path;
  final Map<String, dynamic>? baseQuery;
  final ApprovalItem Function(Map<String, dynamic> row) map;
  final bool paginated;
  int nextPage = 1;
  bool exhausted = false;
}

class _QueuePage {
  const _QueuePage({required this.items, required this.exhausted});
  final List<ApprovalItem> items;
  final bool exhausted;
}

class _DrainOutcome {
  const _DrainOutcome({required this.items, required this.incomplete});
  final List<ApprovalItem> items;
  final bool incomplete;
}
