import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/api_cache.dart';
import 'package:jadexpress_mobile/core/api_client.dart';
import 'package:jadexpress_mobile/core/session.dart';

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

Future<SessionController> _signedInSession(http.Client client) async {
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
  return session;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ── ApiCache unit behaviour ────────────────────────────────────────────────
  group('ApiCache', () {
    test('round-trips a payload with its timestamp', () async {
      final cache = ApiCache(MemoryKeyValueStore());
      final key = cache.keyFor(path: 'dashboard/kpis', storeId: 'store-1');
      await cache.write(key, {
        'today': {'revenuePesewas': 25000},
      });

      final hit = await cache.read(key);
      expect(hit, isNotNull);
      expect(
        (hit!.payload as Map<String, dynamic>)['today']['revenuePesewas'],
        25000,
      );
      expect(
        hit.storedAt.isBefore(DateTime.now().add(const Duration(seconds: 1))),
        isTrue,
      );
    });

    test(
      'keys are branch-, staff- and query-scoped and order-stable',
      () async {
        final cache = ApiCache(MemoryKeyValueStore());
        final a = cache.keyFor(
          path: 'sales',
          query: {'page': 1, 'limit': 30},
          storeId: 'store-1',
          staffId: 'staff-1',
        );
        final b = cache.keyFor(
          path: 'sales',
          query: {'limit': 30, 'page': 1},
          storeId: 'store-1',
          staffId: 'staff-1',
        );
        final otherBranch = cache.keyFor(
          path: 'sales',
          query: {'limit': 30, 'page': 1},
          storeId: 'store-2',
          staffId: 'staff-1',
        );
        final otherStaff = cache.keyFor(
          path: 'sales',
          query: {'limit': 30, 'page': 1},
          storeId: 'store-1',
          staffId: 'staff-2',
        );

        expect(a, b, reason: 'query order must not change the cache key');
        expect(a, isNot(otherBranch));
        expect(a, isNot(otherStaff));
      },
    );

    test('payments, auth and AI GETs are never cached', () {
      final cache = ApiCache(MemoryKeyValueStore());
      expect(cache.cacheableGet('payments/intents/abc'), isFalse);
      expect(cache.cacheableGet('payments/gateway/capabilities'), isFalse);
      expect(cache.cacheableGet('auth/roster'), isFalse);
      expect(cache.cacheableGet('ai/ocr'), isFalse);
      expect(cache.cacheableGet('dashboard/kpis'), isTrue);
      expect(cache.cacheableGet('sales/9f2c'), isTrue);
    });

    test('oversized payloads are skipped, not truncated', () async {
      final store = MemoryKeyValueStore();
      final cache = ApiCache(store, maxBlobChars: 200);
      final key = cache.keyFor(path: 'inventory/products');
      await cache.write(key, {'blob': 'x' * 500});

      expect(await cache.read(key), isNull);
    });

    test('evicts the oldest entries beyond the cap', () async {
      final cache = ApiCache(MemoryKeyValueStore(), maxEntries: 2);
      final k1 = cache.keyFor(path: 'reporting/summary');
      final k2 = cache.keyFor(path: 'reporting/by-day');
      final k3 = cache.keyFor(path: 'reporting/by-cashier');

      await cache.write(k1, {'i': 1});
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await cache.write(k2, {'i': 2});
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await cache.write(k3, {'i': 3});

      expect(await cache.read(k1), isNull, reason: 'oldest entry evicted');
      expect(await cache.read(k2), isNotNull);
      expect(await cache.read(k3), isNotNull);
    });

    test('clear removes only cache keys, never tokens or theme', () async {
      final store = MemoryKeyValueStore();
      await store.write('jx_access_token', 'token');
      await store.write('jx_theme_mode', 'dark');
      final cache = ApiCache(store);
      await cache.write(cache.keyFor(path: 'branches'), []);

      await cache.clear();

      expect(await store.read('jx_access_token'), 'token');
      expect(await store.read('jx_theme_mode'), 'dark');
      expect(await cache.keysWithPrefix(), isEmpty);
    });
  });

  // ── ApiClient offline behaviour ────────────────────────────────────────────
  group('ApiClient offline fallback', () {
    test('serves a cached GET when the network drops, and recovers', () async {
      var networkUp = true;
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        if (!networkUp) {
          throw http.ClientException('fetch failed', Uri.parse('x'));
        }
        return _ok({'revenuePesewas': 25000});
      });

      final session = await _signedInSession(client);

      // Prime the cache with a live read.
      final live = await session.api.get('dashboard/kpis');
      expect((live as Map)['revenuePesewas'], 25000);
      expect(session.api.offline.value, isFalse);

      // Let the fire-and-forget cache write land before pulling the plug.
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }

      networkUp = false;
      final cached = await session.api.get('dashboard/kpis');
      expect((cached as Map)['revenuePesewas'], 25000);
      expect(session.api.offline.value, isTrue);
      expect(session.api.lastCacheReadAt, isNotNull);

      // While offline, an uncached GET still fails with the honest message…
      await expectLater(
        session.api.get('reporting/summary', query: {'from': '2026-09-01'}),
        throwsA(isA<ApiException>()),
      );

      // …and a probe after the offline gap clears the banner on recovery.
      await Future<void>.delayed(const Duration(seconds: 16));
      networkUp = true;
      final again = await session.api.get('dashboard/kpis');
      expect((again as Map)['revenuePesewas'], 25000);
      expect(session.api.offline.value, isFalse);
      expect(session.api.lastCacheReadAt, isNull);
      expect(calls, greaterThanOrEqualTo(2));
    });

    test('payment status is never served from the offline cache', () async {
      var networkUp = true;
      var paymentsSeen = 0;
      final client = MockClient((request) async {
        if (request.url.path.contains('payments')) paymentsSeen++;
        if (!networkUp) {
          throw http.ClientException('fetch failed', Uri.parse('x'));
        }
        return _ok({'status': 'captured'});
      });

      final session = await _signedInSession(client);

      // Live read of payment state succeeds…
      final live = await session.api.get('payments/intents/abc');
      expect((live as Map)['status'], 'captured');

      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }

      // …but offline it attempts the network again and surfaces the honest
      // failure — it must never replay a cached payment verdict.
      networkUp = false;
      await expectLater(
        session.api.get('payments/intents/abc'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.isNetworkFailure,
            'isNetworkFailure',
            isTrue,
          ),
        ),
      );
      expect(session.api.offline.value, isTrue);
      expect(paymentsSeen, greaterThanOrEqualTo(1));
    });

    test(
      'the offline fast path skips the network for cached screens',
      () async {
        var networkUp = true;
        var calls = 0;
        final client = MockClient((_) async {
          calls++;
          if (!networkUp) {
            throw http.ClientException('fetch failed', Uri.parse('x'));
          }
          return _ok({'revenuePesewas': 9000});
        });

        final session = await _signedInSession(client);
        await session.api.get('dashboard/kpis');
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(Duration.zero);
        }

        networkUp = false;
        await session.api.get('dashboard/kpis'); // marks offline via fallback
        final before = calls;
        await session.api.get('dashboard/kpis'); // fast path: cache only
        expect(calls, before, reason: 'no request left the device');
      },
    );

    test('sign-out clears the offline cache for the next user', () async {
      final client = MockClient((_) async => _ok({'ok': true}));
      final session = await _signedInSession(client);

      await session.api.get('branches');
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(await session.apiCache.keysWithPrefix(), isNotEmpty);

      await session.signOut();
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(await session.apiCache.keysWithPrefix(), isEmpty);
    });
  });
}
