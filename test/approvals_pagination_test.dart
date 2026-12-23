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

Map<String, dynamic> _paged(
  List<Map<String, dynamic>> rows, {
  required int page,
  required int totalPages,
  int? total,
}) => {
  'data': rows,
  'meta': {
    'page': page,
    'limit': 50,
    'total': total ?? rows.length,
    'totalPages': totalPages,
  },
};

Map<String, dynamic> _eodRow(
  String id,
  String createdAt, {
  String status = 'pending_approval',
  String? date,
}) => {
  'id': id,
  'businessDate': date ?? '2026-12-22',
  'status': status,
  'systemTotal': 100000,
  'systemSaleCount': 3,
  'createdAt': createdAt,
};

Map<String, dynamic> _transferRow(String id, String status) => {
  'id': id,
  'transferNumber': 'TR-$id',
  'status': status,
  'totalUnits': 4,
  'createdAt': '2026-12-22T10:00:00.000Z',
};

/// Stateful paged API stand-in. EOD is split across scripted pages; the other
/// five queues answer with an empty single page except transfers (which has no
/// page parameters and returns its whole list).
class _PagedServer {
  _PagedServer({
    required this.eodPages,
    required this.totalPages,
    required this.total,
    this.transferRows = const [],
    this.failEodPage2 = false,
  });

  final Map<int, List<Map<String, dynamic>>> eodPages;
  final int totalPages;
  final int total;
  final List<Map<String, dynamic>> transferRows;
  final bool failEodPage2;
  final Map<int, int> eodRequests = {};
  final List<Map<String, String>> eodQueries = [];
  int transfersCalls = 0;

  MockClient get client => MockClient((request) async {
    final path = request.url.path.replaceFirst(RegExp(r'^/api/v1/?'), '');
    if (request.method == 'GET' && path == 'eod') {
      final query = request.url.queryParameters;
      final page = int.tryParse(query['page'] ?? '1') ?? 1;
      eodRequests[page] = (eodRequests[page] ?? 0) + 1;
      eodQueries.add(Map<String, String>.from(query));
      if (failEodPage2 && page == 2) {
        return http.Response(
          jsonEncode({'success': false, 'message': 'Server exploded'}),
          500,
          headers: {'content-type': 'application/json'},
        );
      }
      return _ok(
        _paged(
          eodPages[page] ?? const [],
          page: page,
          totalPages: totalPages,
          total: total,
        ),
      );
    }
    if (request.method == 'GET' && path == 'inventory/transfers') {
      transfersCalls++;
      return _ok(transferRows);
    }
    return _ok(_paged(const [], page: 1, totalPages: 1));
  });
}

Future<SessionController> _session(_PagedServer server) async {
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

  group('approvals paging feed', () {
    test(
      'pages each queue, filters decided rows and keeps transfers once',
      () async {
        final server = _PagedServer(
          eodPages: {
            1: [
              _eodRow('eod-5', '2026-12-22T12:05:00.000Z'),
              _eodRow('eod-4', '2026-12-22T12:04:00.000Z'),
            ],
            2: [
              _eodRow('eod-3', '2026-12-22T12:03:00.000Z'),
              _eodRow('eod-2', '2026-12-22T12:02:00.000Z', status: 'approved'),
            ],
            3: [_eodRow('eod-1', '2026-12-22T12:01:00.000Z')],
          },
          totalPages: 3,
          total: 5,
          transferRows: [
            _transferRow('tr-1', 'pending_approval'),
            _transferRow('tr-2', 'in_transit'),
          ],
        );
        final session = await _session(server);
        addTearDown(session.dispose);

        final feed = ApprovalsRepository(session.api)
            .createFeed(queuePageSize: 2);
        final first = await feed.loadFirst();

        expect(
          first.items.map((item) => item.id),
          containsAll(['eod-5', 'eod-4', 'tr-1']),
        );
        expect(
          first.items.where((item) => item.kind == ApprovalKind.transfer),
          hasLength(1),
        );
        expect(first.hasMore, isTrue);
        expect(first.incomplete, isFalse);
        expect(server.eodQueries.first['page'], '1');
        expect(server.eodQueries.first['limit'], '2');
        expect(server.transfersCalls, 1);

        final second = await feed.loadMore();
        expect(
          second.items.map((item) => item.id),
          containsAll(['eod-5', 'eod-4', 'eod-3', 'tr-1']),
        );
        // The approved EOD row on page 2 never enters the queue.
        expect(second.items.any((item) => item.id == 'eod-2'), isFalse);
        expect(second.hasMore, isTrue);
        // Transfers is unpaginated: it is read once and never requested again.
        expect(server.transfersCalls, 1);

        final third = await feed.loadMore();
        expect(third.items.map((item) => item.id).toList(), [
          'eod-5',
          'eod-4',
          'eod-3',
          'eod-1',
          'tr-1',
        ]);
        expect(third.hasMore, isFalse);
        expect(server.eodRequests.keys, containsAll([1, 2, 3]));
      },
    );

    test('scans past all-decided pages to find older pending rows', () async {
      final server = _PagedServer(
        eodPages: {
          1: [
            _eodRow('eod-new', '2026-12-22T12:02:00.000Z', status: 'approved'),
          ],
          2: [_eodRow('eod-old', '2026-12-22T12:01:00.000Z')],
        },
        totalPages: 2,
        total: 2,
      );
      final session = await _session(server);
      addTearDown(session.dispose);

      final result = await ApprovalsRepository(session.api)
          .createFeed(queuePageSize: 2)
          .loadFirst();

      expect(result.items.map((item) => item.id), ['eod-old']);
      expect(result.hasMore, isFalse);
      expect(server.eodRequests.keys, containsAll([1, 2]));
    });

    test(
      'a failed older page marks the result incomplete and keeps loaded rows',
      () async {
        final server = _PagedServer(
          eodPages: {
            1: [_eodRow('eod-1', '2026-12-22T12:01:00.000Z')],
          },
          totalPages: 2,
          total: 2,
          failEodPage2: true,
        );
        final session = await _session(server);
        addTearDown(session.dispose);

        final feed = ApprovalsRepository(session.api)
            .createFeed(queuePageSize: 2);
        final first = await feed.loadFirst();
        expect(first.items, hasLength(1));
        expect(first.hasMore, isTrue);

        final after = await feed.loadMore();
        expect(after.items.map((item) => item.id), ['eod-1']);
        expect(after.incomplete, isTrue);
        expect(after.hasMore, isFalse);
      },
    );
  });

  group('approvals page pagination', () {
    testWidgets('shows 20 cards per page and loads older pages on demand', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      List<Map<String, dynamic>> pageRows(int start, int end) => [
        for (var i = start; i < end; i++)
          _eodRow(
            'eod-$i',
            DateTime.utc(
              2026,
              12,
              22,
              12,
            ).subtract(Duration(minutes: i)).toIso8601String(),
            date: 'day ${i + 1}',
          ),
      ];
      final server = _PagedServer(
        eodPages: {1: pageRows(0, 21), 2: pageRows(21, 23)},
        totalPages: 2,
        total: 23,
      );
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

      expect(pendingCount, 21);
      expect(
        find.text('21 open items · newest first · more available'),
        findsOneWidget,
      );
      expect(find.text('EOD day 1'), findsOneWidget);
      expect(find.text('EOD day 21'), findsNothing); // sliced at 20 cards
      expect(find.text('All 21'), findsOneWidget);

      final vertical = find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );
      Future<void> scrollTo(Finder finder) async {
        await tester.scrollUntilVisible(finder, 300, scrollable: vertical);
        // ListView builds a cache extent past the viewport; bring the found
        // child fully on-screen before tapping it.
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
      }

      await scrollTo(find.text('Load more approvals'));
      expect(
        find.text('Showing 20 of 21 loaded · older pages on server'),
        findsOneWidget,
      );
      expect(server.eodRequests[1], 1);
      expect(server.eodRequests[2], isNull);

      // First tap reveals the 21st card already in memory — no network yet.
      await tester.tap(find.text('Load more approvals'));
      await tester.pumpAndSettle();
      expect(server.eodRequests[2], isNull);
      await scrollTo(find.text('EOD day 21'));
      expect(find.text('EOD day 21'), findsOneWidget);

      // Second tap fetches page 2 from the server.
      await scrollTo(find.text('Load more approvals'));
      await tester.tap(find.text('Load more approvals'));
      await tester.pumpAndSettle();
      expect(server.eodRequests[2], 1);
      expect(pendingCount, 23);
      await scrollTo(find.text('Showing all 23 loaded'));
      await scrollTo(find.text('EOD day 23'));
      expect(find.text('EOD day 23'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
