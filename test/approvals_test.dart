import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/approvals/approvals_page.dart';
import 'package:jadexpress_mobile/features/approvals/approvals_repository.dart';
import 'package:material_ui/material_ui.dart';

const _storeId = '11111111-1111-4111-8111-111111111111';

String _jwt() {
  String part(Object v) =>
      base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
  final exp =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
      1000;
  return '${part({'alg': 'HS256'})}.${part({'sub': 'staff-1', 'exp': exp})}.s';
}

http.Response _ok(Object? data) => http.Response(
  jsonEncode({'success': true, 'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _eodRow({String status = 'pending_approval'}) => {
  'id': 'eod-1',
  'businessDate': '2026-12-22',
  'status': status,
  'systemCashTotal': 120000,
  'systemMomoTotal': 30000,
  'systemCardTotal': 50000,
  'systemTotal': 200000,
  'systemSaleCount': 7,
  'systemRefundTotal': 0,
  'systemExpenseTotal': 0,
  'openingFloat': 10000,
  'physicalCashCount': 125000,
  'momoConfirmed': 30000,
  'terminalConfirmed': null,
  'terminalVariance': null,
  'terminalReportRef': null,
  'cashVariance': -5000,
  'momoVariance': 0,
  'varianceNotes': 'Auto-closed at end of day',
  'closedById': null,
  'closedAt': '2026-12-22T23:55:00.000Z',
  'approvedById': null,
  'approvedAt': null,
  'createdAt': '2026-12-22T13:48:00.000Z',
  'initiatedBy': {'firstName': 'Kofi', 'lastName': 'Mensah', 'role': 'cashier'},
  'closedBy': null,
  'approvedBy': null,
};

const _approver = {
  'id': 'staff-1',
  'firstName': 'Hannah',
  'lastName': 'Aseidu',
  'role': 'owner',
};

const _expenseRow = {
  'id': 'exp-1',
  'description': 'Cleaning supplies',
  'amountPesewas': 4500,
  'createdAt': '2026-12-22T12:00:00.000Z',
};

const _shiftRow = {
  'id': 'shift-1',
  'status': 'pending_approval',
  'systemCashTotal': 60000,
  'systemTotal': 80000,
  'systemSaleCount': 3,
  'physicalCashCount': 50000,
  'cashVariance': -10000,
  'momoConfirmed': 20000,
  'momoVariance': 0,
  'varianceNotes': null,
  'autoClosed': false,
  'openedAt': '2026-12-22T08:00:00.000Z',
  'closedAt': '2026-12-22T18:00:00.000Z',
  'approvedById': null,
  'approvedAt': null,
  'staff': {'firstName': 'Ama', 'lastName': 'Boateng', 'role': 'cashier'},
  'closedBy': {'firstName': 'Ama', 'lastName': 'Boateng', 'role': 'cashier'},
  'approvedBy': null,
};

/// Stateful stand-in for the API. [pending] flips to false as soon as the EOD
/// approval lands, mirroring what the server does — so the reloaded queue no
/// longer carries the decided item.
class _Server {
  _Server({this.withExpense = false});

  final bool withExpense;
  bool pending = true;
  int eodListCalls = 0;
  int approveCalls = 0;
  int rejectCalls = 0;

  MockClient get client => MockClient((request) async {
    final path = request.url.path.replaceFirst(RegExp(r'^/api/v1/?'), '');
    if (request.method == 'GET' && path == 'eod') {
      eodListCalls++;
      return _ok(pending ? [_eodRow()] : const []);
    }
    if (request.method == 'GET' && path == 'eod/shifts') {
      return _ok([_shiftRow]);
    }
    if (request.method == 'POST' && path == 'eod/eod-1/approve') {
      approveCalls++;
      pending = false;
      return _ok({
        ..._eodRow(status: 'completed'),
        'approvedById': 'staff-1',
        'approvedAt': '2026-12-22T20:10:00.000Z',
        'approvedBy': _approver,
      });
    }
    if (request.method == 'POST' && path == 'eod/eod-1/reject') {
      rejectCalls++;
      pending = false;
      return _ok({
        ..._eodRow(status: 'rejected'),
        'rejectedBy': _approver,
        'rejectedAt': '2026-12-22T20:15:00.000Z',
        'rejectionReason': 'Count mismatch',
      });
    }
    if (request.method == 'GET' && path == 'expenses') {
      return _ok(withExpense ? [_expenseRow] : const []);
    }
    return _ok(const []);
  });
}

Future<SessionController> _session(_Server server) async {
  FlutterSecureStorage.setMockInitialValues({
    'jx_access_token': _jwt(),
    'jx_refresh_token': 'r',
    'jx_staff': jsonEncode({
      'id': 'staff-1',
      'firstName': 'Hannah',
      'lastName': 'Aseidu',
      'role': 'owner',
      'storeId': _storeId,
    }),
    'jx_active_store_id': _storeId,
  });
  final session = SessionController(httpClient: server.client);
  await session.bootstrap();
  return session;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('approvals repository — EOD detail', () {
    test('maps the breakdown, auto-closed notice and relations', () async {
      final server = _Server();
      final session = await _session(server);
      addTearDown(session.dispose);

      final result = await ApprovalsRepository(session.api).loadPendingResult();
      final eod = result.items.firstWhere((i) => i.kind == ApprovalKind.eod);
      final detail = eod.eod!;

      expect(eod.title, 'EOD 2026-12-22');
      expect(eod.status, 'pending_approval');
      expect(eod.amountPesewas, 200000);
      expect(detail.autoClosed, isTrue);
      expect(detail.saleCount, 7);
      expect(detail.cashTotal, 120000);
      expect(detail.momoTotal, 30000);
      expect(detail.cardTotal, 50000);
      expect(detail.openingFloat, 10000);
      expect(detail.expectedCash, 130000);
      expect(detail.expectedMomo, 30000);
      expect(detail.hasVariance, isTrue);
      expect(detail.initiatedBy!.fullName, 'Kofi Mensah');
      expect(detail.closedAt, isNotNull);
      expect(eod.subtitle, contains('Auto-closed by system'));
      expect(eod.subtitle, contains('7 sales'));
      expect(eod.subtitle, contains('variance found'));
    });

    test('loadShiftsForDate maps staff, closer and approver', () async {
      final server = _Server();
      final session = await _session(server);
      addTearDown(session.dispose);

      final shifts = await ApprovalsRepository(session.api)
          .loadShiftsForDate('2026-12-22');

      expect(shifts, hasLength(1));
      final shift = shifts.single;
      expect(shift.staff!.fullName, 'Ama Boateng');
      expect(shift.status, 'pending_approval');
      expect(shift.systemTotal, 80000);
      expect(shift.saleCount, 3);
      expect(shift.physicalCashCount, 50000);
      expect(shift.cashVariance, -10000);
      expect(shift.autoClosed, isFalse);
      expect(shift.approvedBy, isNull);
    });

    test('a failed shift read degrades to an empty list', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({'success': false, 'message': 'Forbidden'}),
          403,
          headers: {'content-type': 'application/json'},
        ),
      );
      FlutterSecureStorage.setMockInitialValues({
        'jx_access_token': _jwt(),
        'jx_refresh_token': 'r',
        'jx_staff': jsonEncode({
          'id': 'staff-1',
          'firstName': 'Hannah',
          'lastName': 'Aseidu',
          'role': 'manager',
          'storeId': _storeId,
        }),
      });
      final session = SessionController(httpClient: client);
      await session.bootstrap();
      addTearDown(session.dispose);

      final shifts = await ApprovalsRepository(session.api)
          .loadShiftsForDate('2026-12-22');
      expect(shifts, isEmpty);
    });

    test('approve merges the approver and keeps queue detail', () async {
      final server = _Server();
      final session = await _session(server);
      addTearDown(session.dispose);
      final repo = ApprovalsRepository(session.api);
      final eod = (await repo.loadPending()).firstWhere(
        (i) => i.kind == ApprovalKind.eod,
      );

      final updated = await repo.approve(eod);

      expect(server.approveCalls, 1);
      expect(updated, isNotNull);
      expect(updated!.status, 'completed');
      expect(updated.eod!.approvedBy!.fullName, 'Hannah Aseidu');
      expect(updated.eod!.approvedBy!.roleLabel, 'owner');
      expect(updated.eod!.approvedAt, '2026-12-22T20:10:00.000Z');
      // Kept from the queue row the decision response does not repeat.
      expect(updated.eod!.closedAt, '2026-12-22T23:55:00.000Z');
      expect(updated.eod!.initiatedBy!.fullName, 'Kofi Mensah');
      expect(updated.eod!.autoClosed, isTrue);
      expect(updated.subtitle, contains('Auto-closed by system'));

      // The decided record is gone from the live queue.
      final after = await repo.loadPendingResult();
      expect(after.items.where((i) => i.kind == ApprovalKind.eod), isEmpty);
    });

    test('reject merges the rejecter, time and reason', () async {
      final server = _Server();
      final session = await _session(server);
      addTearDown(session.dispose);
      final repo = ApprovalsRepository(session.api);
      final eod = (await repo.loadPending()).firstWhere(
        (i) => i.kind == ApprovalKind.eod,
      );

      final updated = await repo.reject(eod, reason: 'Count mismatch');

      expect(server.rejectCalls, 1);
      expect(updated, isNotNull);
      expect(updated!.status, 'rejected');
      expect(updated.eod!.rejectedBy!.fullName, 'Hannah Aseidu');
      expect(updated.eod!.rejectedAt, '2026-12-22T20:15:00.000Z');
      expect(updated.eod!.rejectionReason, 'Count mismatch');
      expect(updated.eod!.initiatedBy!.fullName, 'Kofi Mensah');
    });
  });

  group('approvals page — EOD decision sheet', () {
    testWidgets('shows full detail, records who approved and syncs the filter', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final server = _Server(withExpense: true);
      final session = await _session(server);
      addTearDown(session.dispose);
      var pendingCount = -1;

      await tester.pumpWidget(
        MaterialApp(
          theme: JadeTheme.light(),
          home: Scaffold(
            body: ApprovalsPage(
              session: session,
              onPendingChanged: (n) => pendingCount = n,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'initial load');

      // Two open items: one EOD, one expense.
      expect(find.text('EOD 2026-12-22'), findsOneWidget);
      expect(find.text('Cleaning supplies'), findsOneWidget);

      // Narrow the queue to EOD, then open the request.
      await tester.tap(find.text('EOD 1'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'filtered to EOD');
      expect(find.text('Cleaning supplies'), findsNothing);

      await tester.tap(find.text('EOD 2026-12-22'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'sheet opened');
      final listCallsBeforeDecision = server.eodListCalls;

      expect(find.text('REVIEW REQUEST'), findsOneWidget);
      expect(find.text('SALES TOTAL'), findsOneWidget);
      expect(find.text('DAY BREAKDOWN'), findsOneWidget);
      expect(find.text('Cash sales'), findsOneWidget);
      expect(find.text('Opening float'), findsOneWidget);
      expect(find.text('RECONCILIATION'), findsOneWidget);
      expect(find.text('Cash drawer'), findsOneWidget);
      expect(find.text('Unverified'), findsOneWidget);
      expect(find.text('AUTO-CLOSED'), findsOneWidget);
      expect(find.text('AUDIT TRAIL'), findsOneWidget);
      expect(find.text('Auto-closed by system'), findsWidgets);
      expect(find.textContaining('STAFF SHIFTS'), findsOneWidget);
      expect(find.text('Ama Boateng'), findsWidgets);
      expect(find.textContaining('short'), findsWidgets);

      // Approve → confirm → server records it.
      await tester.ensureVisible(find.text('Approve request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approve request'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm your approval'), findsOneWidget);
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'after approve');

      expect(server.approveCalls, 1);
      expect(server.eodListCalls, greaterThan(listCallsBeforeDecision));
      expect(pendingCount, 1);

      // The sheet stays open and proves the decision.
      expect(find.text('DECISION RECORDED'), findsOneWidget);
      expect(find.text('Approved by Hannah Aseidu'), findsOneWidget);
      expect(find.text('completed'), findsOneWidget);
      expect(find.textContaining('Status is now completed'), findsOneWidget);
      expect(find.text('Approve request'), findsNothing);

      // Done closes the sheet. The queue reloaded, the EOD filter is no longer
      // stranded, and the remaining expense is visible under All.
      await tester.ensureVisible(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'after Done');

      expect(find.text('EOD 2026-12-22'), findsNothing);
      expect(find.text('All 1'), findsOneWidget);
      expect(find.text('Cleaning supplies'), findsOneWidget);
      expect(find.text('EOD 1'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rejection receipt carries the rejecter and the reason', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final server = _Server();
      final session = await _session(server);
      addTearDown(session.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: JadeTheme.light(),
          home: Scaffold(body: ApprovalsPage(session: session)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('EOD 2026-12-22'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Reject with a reason'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reject with a reason'));
      await tester.pumpAndSettle();

      // Reject sheet: pick a quick reason and send it.
      await tester.tap(find.text('Count mismatch'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Confirm rejection'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm rejection'));
      await tester.pumpAndSettle();

      expect(server.rejectCalls, 1);
      expect(find.text('DECISION RECORDED'), findsOneWidget);
      expect(find.text('Rejected by Hannah Aseidu'), findsOneWidget);
      expect(find.text('rejected'), findsOneWidget);
      expect(find.text('Reason: Count mismatch'), findsOneWidget);
      expect(find.textContaining('Status is now rejected'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
