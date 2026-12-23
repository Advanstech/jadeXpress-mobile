import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/api_client.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/core/theme.dart';
import 'package:jadexpress_mobile/features/drafts/drafts_page.dart';
import 'package:jadexpress_mobile/features/shell/workspace_drawer.dart';
import 'package:material_ui/material_ui.dart';

String _jwt() {
  String part(Object v) =>
      base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
  final exp =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
      1000;
  return '${part({'alg': 'HS256'})}.${part({'sub': 'staff-1', 'exp': exp})}.s';
}

http.Response _ok(Object data) => http.Response(
  jsonEncode({'success': true, 'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _draftJson({
  String id = 'd1',
  String kind = 'Expense claim',
  String method = 'POST',
  String path = 'expenses',
  int retries = 0,
  DateTime? savedAt,
}) => {
  'id': id,
  'kind': kind,
  'method': method,
  'path': path,
  'body': {'amountPesewas': 4500, 'note': 'Fuel'},
  'savedAt': (savedAt ?? DateTime.now()).toIso8601String(),
  'retries': retries,
};

Future<SessionController> _session(
  http.Client client, {
  Map<String, String>? extraStorage,
}) async {
  FlutterSecureStorage.setMockInitialValues({
    'jx_access_token': _jwt(),
    'jx_refresh_token': 'r',
    'jx_staff': jsonEncode({
      'id': 'staff-1',
      'firstName': 'Hannah',
      'lastName': 'O',
      'role': 'owner',
      'storeId': 'store-1',
    }),
    ...?extraStorage,
  });
  final session = SessionController(httpClient: client);
  await session.bootstrap();
  await session.api.refreshDraftCount();
  return session;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('draftable writes', () {
    test('network failure queues the POST and bumps draftCount', () async {
      var networkUp = true;
      final seen = <String>[];
      final client = MockClient((request) async {
        seen.add('${request.method} ${request.url.path}');
        if (!networkUp) {
          throw http.ClientException('fetch failed', Uri.parse('x'));
        }
        return _ok({'id': 'exp-1'});
      });
      final session = await _session(client);

      networkUp = false;
      final result = await session.api.postWithDraft(
        'expenses',
        body: {'amountPesewas': 4500, 'note': 'Fuel'},
        kind: 'Expense claim',
      );

      expect(result, isNull);
      expect(session.api.draftCount.value, 1);
      expect(session.api.offline.value, isTrue);
      final drafts = await session.api.loadDrafts();
      expect(drafts.single.kind, 'Expense claim');
      expect(drafts.single.body?['amountPesewas'], 4500);

      // Back online: replay sends it once and empties the queue.
      networkUp = true;
      final sent = await session.api.replayAllDrafts();
      expect(sent, 1);
      expect(session.api.draftCount.value, 0);
      expect(await session.api.loadDrafts(), isEmpty);
      expect(seen.where((s) => s.contains('expenses')).length, 2);
    });

    test('a 4xx is a server verdict and is never queued', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({'success': false, 'message': 'Amount is required'}),
          400,
          headers: {'content-type': 'application/json'},
        ),
      );
      final session = await _session(client);

      await expectLater(
        session.api.postWithDraft(
          'expenses',
          body: {'note': 'Fuel'},
          kind: 'Expense claim',
        ),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
      );
      expect(session.api.draftCount.value, 0);
      expect(await session.api.loadDrafts(), isEmpty);
    });

    test('putWithDraft queues a PUT on network failure', () async {
      final client = MockClient(
        (_) async => throw http.ClientException('fetch failed', Uri.parse('x')),
      );
      final session = await _session(client);

      final result = await session.api.putWithDraft(
        'staff/s1',
        body: {'firstName': 'Hannah'},
        kind: 'Profile update',
      );

      expect(result, isNull);
      final draft = (await session.api.loadDrafts()).single;
      expect(draft.method, 'PUT');
      expect(draft.path, 'staff/s1');
      expect(draft.kind, 'Profile update');
    });

    test('replay rejected by the server is discarded, not retried', () async {
      var networkUp = true;
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        if (!networkUp) {
          throw http.ClientException('fetch failed', Uri.parse('x'));
        }
        return http.Response(
          jsonEncode({'success': false, 'message': 'Duplicate claim'}),
          409,
          headers: {'content-type': 'application/json'},
        );
      });
      final session = await _session(client);

      networkUp = false;
      await session.api.postWithDraft(
        'expenses',
        body: {'amountPesewas': 4500},
        kind: 'Expense claim',
      );
      expect(session.api.draftCount.value, 1);

      networkUp = true;
      await expectLater(
        session.api.replayDraft((await session.api.loadDrafts()).single),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.message, 'message', 'Duplicate claim'),
        ),
      );
      expect(session.api.draftCount.value, 0);
      expect(await session.api.loadDrafts(), isEmpty);
      expect(calls, 2);
    });

    test(
      'replayAll continues past a rejected draft to send the next',
      () async {
        final client = MockClient((request) async {
          if (request.url.path.endsWith('/expenses')) {
            return http.Response(
              jsonEncode({'success': false, 'message': 'Duplicate claim'}),
              409,
              headers: {'content-type': 'application/json'},
            );
          }
          return _ok({'id': 'ok-1'});
        });
        final session = await _session(
          client,
          extraStorage: {
            'jx_draft_d1': jsonEncode(
              _draftJson(savedAt: DateTime(2026, 1, 1, 9)),
            ),
            'jx_draft_d2': jsonEncode(
              _draftJson(
                id: 'd2',
                kind: 'Stock adjustment',
                path: 'inventory/adjust',
                savedAt: DateTime(2026, 1, 1, 10),
              ),
            ),
          },
        );

        final sent = await session.api.replayAllDrafts();
        expect(sent, 1);
        expect(session.api.lastReplayRejected, 1);
        expect(session.api.lastReplayError, 'Duplicate claim');
        expect(await session.api.loadDrafts(), isEmpty);
        expect(session.api.draftCount.value, 0);
      },
    );

    test('two drafts queued back-to-back get distinct ids', () async {
      final client = MockClient(
        (_) async => throw http.ClientException('fetch failed', Uri.parse('x')),
      );
      final session = await _session(client);

      await session.api.postWithDraft(
        'expenses',
        body: {'n': 1},
        kind: 'Expense claim',
      );
      await session.api.postWithDraft(
        'expenses',
        body: {'n': 2},
        kind: 'Expense claim',
      );

      final drafts = await session.api.loadDrafts();
      expect(drafts.length, 2);
      expect(drafts.map((d) => d.id).toSet().length, 2);
      expect(session.api.draftCount.value, 2);
    });

    test('sign-out clears drafts and resets the badge', () async {
      final client = MockClient(
        (_) async => throw http.ClientException('fetch failed', Uri.parse('x')),
      );
      final session = await _session(
        client,
        extraStorage: {'jx_draft_d1': jsonEncode(_draftJson())},
      );
      expect(session.api.draftCount.value, 1);

      await session.signOut();
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(await session.api.loadDrafts(), isEmpty);
      expect(session.api.draftCount.value, 0);
    });
  });

  group('draft inbox UI', () {
    testWidgets('drawer footer shows the live draft count badge', (
      tester,
    ) async {
      final client = MockClient((_) async => _ok({'ok': true}));
      final session = await _session(
        client,
        extraStorage: {'jx_draft_d1': jsonEncode(_draftJson())},
      );
      addTearDown(session.dispose);
      final key = GlobalKey<ScaffoldState>();

      await tester.pumpWidget(
        MaterialApp(
          theme: JadeTheme.light(),
          home: Scaffold(
            key: key,
            drawer: WorkspaceDrawer(
              session: session,
              onSelectTab: (_) {},
              onBranchSwitched: () {},
              currentIndex: 0,
              pendingCount: 0,
            ),
            body: const SizedBox.shrink(),
          ),
        ),
      );
      key.currentState!.openDrawer();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Offline drafts'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Offline drafts'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);

      await tester.tap(find.text('Offline drafts'));
      await tester.pumpAndSettle();
      // The mock accepts the replay, so the inbox empties itself.
      expect(find.byType(DraftsPage), findsOneWidget);
      expect(session.api.draftCount.value, 0);
    });

    testWidgets('inbox lists a draft that cannot be sent while offline', (
      tester,
    ) async {
      final client = MockClient(
        (_) async => throw http.ClientException('fetch failed', Uri.parse('x')),
      );
      final session = await _session(
        client,
        extraStorage: {'jx_draft_d1': jsonEncode(_draftJson(retries: 2))},
      );
      addTearDown(session.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: JadeTheme.light(),
          home: DraftsPage(session: session),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('Expense claim'), findsOneWidget);
      expect(find.text('Send all'), findsOneWidget);
      expect(find.text('Send now'), findsOneWidget);
      expect(find.text('Discard'), findsOneWidget);
      // The failed replay attempt is counted and the queue is untouched.
      expect(session.api.draftCount.value, 1);
      expect(tester.takeException(), isNull);
    });
  });
}
