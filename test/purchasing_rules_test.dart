import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/features/management/purchasing_rules.dart';

StaffMember _staff(String role) => StaffMember(
  id: 's1',
  firstName: 'Ama',
  lastName: 'Mensah',
  role: role,
  storeId: 'st1',
);

Map<String, dynamic> _item(int ordered, int received) => {
  'quantityOrdered': ordered,
  'quantityReceived': received,
};

void main() {
  group('StaffMember purchasing roles', () {
    // Every set below is copied from the @Roles decorators in
    // api/src/modules/suppliers/suppliers.controller.ts.
    const canRaise = {
      'manager',
      'owner',
      'stock_officer',
      'root',
      'super_admin',
    };
    const canApprove = {
      'manager',
      'owner',
      'supervisor',
      'root',
      'super_admin',
    };
    const canPay = {'manager', 'owner', 'root', 'super_admin'};
    const canManage = {'manager', 'owner', 'root', 'super_admin'};
    // Mirrors @Roles('manager', 'owner', 'stock_officer') through ROLE_HIERARCHY,
    // so every role at stock-officer level or above may edit the catalogue.
    const canManageInventory = {
      'stock_officer',
      'pharmacist',
      'supervisor',
      'head_pharmacist',
      'manager',
      'owner',
      'root',
      'super_admin',
    };

    for (final role in const [
      'cashier',
      'chemical',
      'pharmacist',
      'stock_officer',
      'supervisor',
      'head_pharmacist',
      'manager',
      'owner',
      'root',
      'super_admin',
    ]) {
      test('$role matches the API decorators', () {
        final staff = _staff(role);
        expect(staff.canRaisePurchaseOrders, canRaise.contains(role));
        expect(staff.canApprovePurchaseOrders, canApprove.contains(role));
        expect(staff.canPayPurchaseOrders, canPay.contains(role));
        expect(staff.canManageSuppliers, canManage.contains(role));
        expect(
          staff.canManageInventory,
          canManageInventory.contains(role),
          reason: '$role catalogue writes',
        );
      });
    }

    test('a stock officer can raise but not approve or pay', () {
      final staff = _staff('stock_officer');
      expect(staff.canRaisePurchaseOrders, isTrue);
      expect(staff.canApprovePurchaseOrders, isFalse);
      expect(staff.canPayPurchaseOrders, isFalse);
    });

    test('a supervisor approves but a pharmacist does not', () {
      expect(_staff('supervisor').canApprovePurchaseOrders, isTrue);
      expect(_staff('pharmacist').canApprovePurchaseOrders, isFalse);
    });
  });

  group('PurchaseOrderRules verbs', () {
    test('approve stays available while the order is open', () {
      final manager = _staff('manager');
      for (final status in const [
        'draft',
        'submitted',
        'acknowledged',
        'partial',
        'received',
      ]) {
        expect(
          PurchaseOrderRules.canApprove(staff: manager, status: status),
          isTrue,
          reason: status,
        );
      }
      for (final status in const ['invoiced', 'paid', 'cancelled']) {
        expect(
          PurchaseOrderRules.canApprove(staff: manager, status: status),
          isFalse,
          reason: status,
        );
      }
    });

    test('reject disappears once money is on the order', () {
      final owner = _staff('owner');
      expect(
        PurchaseOrderRules.canReject(
          staff: owner,
          status: 'submitted',
          paidPesewas: 0,
        ),
        isTrue,
      );
      expect(
        PurchaseOrderRules.canReject(
          staff: owner,
          status: 'submitted',
          paidPesewas: 1,
        ),
        isFalse,
      );
      expect(
        PurchaseOrderRules.canReject(
          staff: owner,
          status: 'cancelled',
          paidPesewas: 0,
        ),
        isFalse,
      );
    });

    test('receive needs an outstanding quantity and an open order', () {
      final stockOfficer = _staff('stock_officer');
      expect(
        PurchaseOrderRules.canReceive(
          staff: stockOfficer,
          status: 'submitted',
          remainingUnits: 3,
        ),
        isTrue,
      );
      expect(
        PurchaseOrderRules.canReceive(
          staff: stockOfficer,
          status: 'submitted',
          remainingUnits: 0,
        ),
        isFalse,
      );
      expect(
        PurchaseOrderRules.canReceive(
          staff: stockOfficer,
          status: 'paid',
          remainingUnits: 3,
        ),
        isFalse,
      );
      expect(
        PurchaseOrderRules.canReceive(
          staff: _staff('cashier'),
          status: 'submitted',
          remainingUnits: 3,
        ),
        isFalse,
      );
    });

    test('pay needs a balance, the owner rung, and a live order', () {
      final manager = _staff('manager');
      expect(
        PurchaseOrderRules.canPay(
          staff: manager,
          status: 'invoiced',
          balancePesewas: 5000,
        ),
        isTrue,
      );
      expect(
        PurchaseOrderRules.canPay(
          staff: manager,
          status: 'invoiced',
          balancePesewas: 0,
        ),
        isFalse,
      );
      expect(
        PurchaseOrderRules.canPay(
          staff: manager,
          status: 'cancelled',
          balancePesewas: 5000,
        ),
        isFalse,
      );
      expect(
        PurchaseOrderRules.canPay(
          staff: _staff('supervisor'),
          status: 'invoiced',
          balancePesewas: 5000,
        ),
        isFalse,
      );
    });

    test('an invoice with payments cannot be deleted', () {
      final supervisor = _staff('supervisor');
      expect(
        PurchaseOrderRules.canDeleteInvoice(staff: supervisor, paidPesewas: 0),
        isTrue,
      );
      expect(
        PurchaseOrderRules.canDeleteInvoice(staff: supervisor, paidPesewas: 1),
        isFalse,
      );
      expect(
        PurchaseOrderRules.canDeleteInvoice(
          staff: _staff('stock_officer'),
          paidPesewas: 0,
        ),
        isFalse,
      );
    });

    test('labels fall back instead of rendering null', () {
      expect(PurchaseOrderRules.status(null), 'draft');
      expect(PurchaseOrderRules.status('PARTIAL'), 'partial');
      expect(PurchaseOrderRules.paymentStatus(null), 'pending');
    });
  });

  group('PurchaseOrderRules quantities', () {
    test('remaining never goes negative', () {
      expect(PurchaseOrderRules.remaining(_item(10, 4)), 6);
      expect(PurchaseOrderRules.remaining(_item(10, 10)), 0);
      expect(PurchaseOrderRules.remaining(_item(10, 14)), 0);
      expect(PurchaseOrderRules.remaining(const {}), 0);
    });

    test('totals and the fully-received flag', () {
      final items = [_item(5, 5), _item(3, 1)];
      expect(PurchaseOrderRules.totalRemaining(items), 2);
      expect(PurchaseOrderRules.isFullyReceived(items), isFalse);
      expect(
        PurchaseOrderRules.isFullyReceived([_item(5, 5), _item(3, 3)]),
        isTrue,
      );
      // An order with no lines is not "received" — there is nothing to receive.
      expect(PurchaseOrderRules.isFullyReceived(const []), isFalse);
    });
  });

  group('PurchaseOrderRules parsing', () {
    test('cedi input becomes integer pesewas', () {
      expect(PurchaseOrderRules.parsePesewas('1,250.50'), 125050);
      expect(PurchaseOrderRules.parsePesewas('12'), 1200);
      expect(PurchaseOrderRules.parsePesewas(' 8.5 '), 850);
    });

    test('junk and negatives are refused', () {
      expect(PurchaseOrderRules.parsePesewas(null), isNull);
      expect(PurchaseOrderRules.parsePesewas(''), isNull);
      expect(PurchaseOrderRules.parsePesewas('abc'), isNull);
      expect(PurchaseOrderRules.parsePesewas('-5'), isNull);
    });

    test('dates go out as YYYY-MM-DD', () {
      expect(PurchaseOrderRules.isoDate(DateTime(2026, 3, 7)), '2026-03-07');
      expect(PurchaseOrderRules.isoDate(DateTime(2026, 12, 31)), '2026-12-31');
    });
  });
}
