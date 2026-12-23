import '../../core/session.dart';

/// Which purchasing verbs the API will accept for a purchase order.
///
/// The controller is the authority — every rule here is copied from the
/// `@Roles(...)` decorators and the service guards in
/// `api/src/modules/suppliers`, so the phone never offers a button that will
/// come back 403/400. Pure functions on purpose: the sheet stays readable and
/// the rules are unit-tested without a network.
class PurchaseOrderRules {
  const PurchaseOrderRules._();

  /// Approval already happened; the PO is waiting on money, not a decision.
  static const _approvalDone = {'invoiced', 'paid', 'cancelled'};

  /// Nothing left to receive, or the order is dead.
  static const _closed = {'received', 'paid', 'cancelled'};

  static String status(String? raw) {
    final value = (raw ?? 'draft').toLowerCase().replaceAll('_', ' ');
    return value.isEmpty ? 'draft' : value;
  }

  static String paymentStatus(String? raw) {
    final value = (raw ?? 'pending').toLowerCase().replaceAll('_', ' ');
    return value.isEmpty ? 'pending' : value;
  }

  /// `PUT /purchase-orders/:id/approve` — manager, owner or supervisor.
  ///
  /// Approving auto-receives outstanding quantities, so it stays available
  /// while the order is still open, even if goods already arrived.
  static bool canApprove({
    required StaffMember? staff,
    required String? status,
  }) {
    if (staff?.canApprovePurchaseOrders != true) return false;
    return !_approvalDone.contains((status ?? 'draft').toLowerCase());
  }

  /// `PUT /purchase-orders/:id/reject` — same rung as approve. The service
  /// refuses once any money was recorded against the order.
  static bool canReject({
    required StaffMember? staff,
    required String? status,
    required num paidPesewas,
  }) {
    if (staff?.canApprovePurchaseOrders != true) return false;
    if (paidPesewas > 0) return false;
    final value = (status ?? 'draft').toLowerCase();
    return value != 'paid' && value != 'cancelled';
  }

  /// `POST /purchase-orders/receive` — manager, owner or stock officer, and
  /// only while some ordered quantity is still outstanding.
  static bool canReceive({
    required StaffMember? staff,
    required String? status,
    required num remainingUnits,
  }) {
    if (staff?.canRaisePurchaseOrders != true) return false;
    if (remainingUnits <= 0) return false;
    return !_closed.contains((status ?? 'draft').toLowerCase());
  }

  /// `POST /purchase-orders/:id/pay` — manager or owner only.
  static bool canPay({
    required StaffMember? staff,
    required String? status,
    required num balancePesewas,
  }) {
    if (staff?.canPayPurchaseOrders != true) return false;
    if (balancePesewas <= 0) return false;
    return (status ?? '').toLowerCase() != 'cancelled';
  }

  /// `DELETE /invoices/:id` — manager, owner or supervisor. The service also
  /// refuses a paid invoice and any receipt whose stock was already sold.
  static bool canDeleteInvoice({
    required StaffMember? staff,
    required num paidPesewas,
  }) {
    if (staff?.canApprovePurchaseOrders != true) return false;
    return paidPesewas <= 0;
  }

  /// Ordered minus already-received, never negative.
  static int remaining(Map<String, dynamic> item) {
    final ordered = (item['quantityOrdered'] as num?)?.toInt() ?? 0;
    final received = (item['quantityReceived'] as num?)?.toInt() ?? 0;
    return (ordered - received).clamp(0, ordered);
  }

  static int totalRemaining(List<Map<String, dynamic>> items) {
    var total = 0;
    for (final item in items) {
      total += remaining(item);
    }
    return total;
  }

  static bool isFullyReceived(List<Map<String, dynamic>> items) {
    if (items.isEmpty) return false;
    return items.every((item) => remaining(item) == 0);
  }

  /// `"GH₵1,250.00"` style input from a text field to integer pesewas.
  /// Returns null for anything that is not a non-negative amount.
  static int? parsePesewas(String? raw) {
    final text = (raw ?? '').replaceAll(',', '').trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    if (value == null || value.isNaN || value.isInfinite || value < 0) {
      return null;
    }
    return (value * 100).round();
  }

  /// `DateTime` → `YYYY-MM-DD` for `date` columns.
  static String isoDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
