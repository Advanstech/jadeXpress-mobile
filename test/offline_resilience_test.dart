import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';
import 'package:jadexpress_mobile/features/approvals/approvals_repository.dart';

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

Future<SessionController> _session(http.Client client) async {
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
  });
  final session = SessionController(httpClient: client);
  await session.bootstrap();
  await session.api.refreshDraftCount();
  return session;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('offline flag recovery', () {
    test('a successful draftable write clears the offline flag', () async {
      var networkUp = false;
      final client = MockClient((request) async {
        if (!networkUp) {
          throw http.ClientException('fetch failed', Uri.parse('x'));
        }
        return _ok({'id': 'exp-1'});
      });
      final session = await _session(client);

      await session.api.postWithDraft(
        'expenses',
        body: {'amountPesewas': 100},
        kind: 'Expense claim',
      );
      expect(session.api.offline.value, isTrue);

      networkUp = true;
      await session.api.postWithDraft(
        'expenses',
        body: {'amountPesewas': 200},
        kind: 'Expense claim',
      );
      expect(session.api.offline.value, isFalse);
    });

    test('replaying a draft clears the offline flag', () async {
      var networkUp = false;
      final client = MockClient((request) async {
        if (!networkUp) {
          throw http.ClientException('fetch failed', Uri.parse('x'));
        }
        return _ok({'id': 'exp-1'});
      });
      final session = await _session(client);

      await session.api.postWithDraft(
        'expenses',
        body: {'amountPesewas': 100},
        kind: 'Expense claim',
      );
      expect(session.api.offline.value, isTrue);

      networkUp = true;
      final sent = await session.api.replayAllDrafts();
      expect(sent, 1);
      expect(session.api.draftCount.value, 0);
      expect(session.api.offline.value, isFalse);
    });

    test('probeConnection flips offline back to online', () async {
      var networkUp = false;
      final client = MockClient((request) async {
        if (!networkUp) {
          throw http.ClientException('fetch failed', Uri.parse('x'));
        }
        return _ok(const []);
      });
      final session = await _session(client);
      session.api.offline.value = true;

      expect(await session.api.probeConnection(), isFalse);
      expect(session.api.offline.value, isTrue);

      networkUp = true;
      expect(await session.api.probeConnection(), isTrue);
      expect(session.api.offline.value, isFalse);
    });
  });

  group('draft branch scope', () {
    test('replay keeps the branch that was active when queued', () async {
      var networkUp = false;
      final storeHeaders = <String?>[];
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/expenses')) {
          storeHeaders.add(request.headers['x-store-id']);
        }
        if (!networkUp) {
          throw http.ClientException('fetch failed', Uri.parse('x'));
        }
        return _ok({'id': 'exp-1'});
      });
      final session = await _session(client);

      await session.api.postWithDraft(
        'expenses',
        body: {'amountPesewas': 100},
        kind: 'Expense claim',
      );
      final draft = (await session.api.loadDrafts()).single;
      expect(draft.storeId, 'store-1');

      // Switching branches while offline still changes the active branch.
      await session.switchBranch(
        const Branch(id: 'store-2', code: 'DZW', name: 'Dzorwulu'),
      );
      expect(session.activeStoreId, 'store-2');

      networkUp = true;
      await session.api.replayAllDrafts();
      // The failed attempt used store-1; the replay must still target store-1.
      expect(storeHeaders, ['store-1', 'store-1']);
    });
  });

  group('approvals partial reads', () {
    test('queue network failures mark the result incomplete', () async {
      final client = MockClient(
        (_) async => throw http.ClientException('fetch failed', Uri.parse('x')),
      );
      final session = await _session(client);

      final result = await ApprovalsRepository(session.api).loadPendingResult();

      expect(result.items, isEmpty);
      expect(result.incomplete, isTrue);
    });

    test(
      'a 403 queue is treated as empty for the role, not incomplete',
      () async {
        final client = MockClient(
          (_) async => http.Response(
            jsonEncode({'success': false, 'message': 'Forbidden'}),
            403,
            headers: {'content-type': 'application/json'},
          ),
        );
        final session = await _session(client);

        final result = await ApprovalsRepository(session.api)
            .loadPendingResult();

        expect(result.items, isEmpty);
        expect(result.incomplete, isFalse);
      },
    );
  });
}
