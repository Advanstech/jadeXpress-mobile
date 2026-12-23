import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/core/session.dart';

StaffMember _staff(String role) => StaffMember(
  id: 's1',
  firstName: 'Ama',
  lastName: 'Mensah',
  role: role,
  storeId: 'st1',
);

void main() {
  group('StaffMember.canViewAllStaffWork', () {
    // Must stay identical to ALL_STAFF_VIEW_ROLES in
    // api/src/common/utils/branch-scope.ts — the API is the enforcement point.
    for (final role in const [
      'supervisor',
      'manager',
      'head_pharmacist',
      'owner',
      'root',
      'super_admin',
    ]) {
      test('$role sees the whole branch', () {
        expect(_staff(role).canViewAllStaffWork, isTrue);
      });
    }

    for (final role in const [
      'cashier',
      'pharmacist',
      'chemical',
      'stock_officer',
    ]) {
      test('$role only sees their own work', () {
        expect(_staff(role).canViewAllStaffWork, isFalse);
      });
    }

    test('matches case-insensitively', () {
      expect(_staff('MANAGER').canViewAllStaffWork, isTrue);
      expect(_staff('Cashier').canViewAllStaffWork, isFalse);
    });

    test('a pharmacist is not treated as a supervisor', () {
      // Same rung on the approval ladder, different visibility rule.
      expect(_staff('pharmacist').canApprove, isTrue);
      expect(_staff('pharmacist').canViewAllStaffWork, isFalse);
    });
  });
}
