import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jadexpress_mobile/core/session.dart';

/// The dashboard opens six requests at once. When the 15-minute access token
/// has expired they all get 401 in the same frame, and the API rotates on the
/// first refresh and treats the other five presentations of the old token as
/// reuse — revoking every session. These cases pin the client side of that
/// contract: one rotation, shared by everyone who was waiting.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('concurrent 401s share a single rotation', () async {
    final session = SessionController();
    await session.bootstrap();

    final first = session.refreshTokens();
    final second = session.refreshTokens();
    final third = session.refreshTokens();

    expect(identical(first, second), isTrue);
    expect(identical(first, third), isTrue);
    // No stored refresh token, so the shared attempt ends the session for all.
    await expectLater(first, completion(RefreshOutcome.rejected));
  });

  test('a new rotation starts once the previous one settles', () async {
    final session = SessionController();
    await session.bootstrap();

    final first = session.refreshTokens();
    await first;
    final second = session.refreshTokens();

    expect(identical(first, second), isFalse);
    await expectLater(second, completion(RefreshOutcome.rejected));
  });

  test('a missing token is a dead session, not a network blip', () async {
    final session = SessionController();
    await session.bootstrap();

    expect(await session.refreshTokens(), RefreshOutcome.rejected);
  });

  // ── Planning ahead from the token itself ──────────────────────────────────

  String jwt(Map<String, dynamic> claims) {
    String part(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    return '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part(claims)}.signature';
  }

  Map<String, String> storedSession(String accessToken) => {
    'jx_access_token': accessToken,
    'jx_refresh_token': 'refresh-token',
    'jx_staff': jsonEncode({
      'id': 'staff-1',
      'firstName': 'Hanson',
      'lastName': 'Peprah',
      'role': 'super_admin',
      'storeId': 'store-1',
    }),
  };

  test('expiry and session id are read out of the access token', () async {
    final expiry = DateTime.now().toUtc().add(const Duration(minutes: 12));
    FlutterSecureStorage.setMockInitialValues(
      storedSession(
        jwt({
          'sub': 'staff-1',
          'sid': 'family-9',
          'exp': expiry.millisecondsSinceEpoch ~/ 1000,
        }),
      ),
    );

    final session = SessionController();
    await session.bootstrap();

    expect(session.sessionId, 'family-9');
    expect(
      session.accessExpiresAt!.difference(expiry).inSeconds.abs() < 2,
      isTrue,
    );
  });

  test(
    'a token that is still fresh is used without touching the network',
    () async {
      FlutterSecureStorage.setMockInitialValues(
        storedSession(
          jwt({
            'sub': 'staff-1',
            'sid': 'family-9',
            'exp':
                DateTime.now()
                    .toUtc()
                    .add(const Duration(minutes: 10))
                    .millisecondsSinceEpoch ~/
                1000,
          }),
        ),
      );

      final session = SessionController();
      await session.bootstrap();

      // No refresh request is attempted — the token has ~10 minutes left.
      expect(await session.ensureFreshToken(), isTrue);
    },
  );

  // ── The rotation itself, against a mocked transport ───────────────────────

  SessionController sessionWith(
    MockClientHandler handler, {
    Duration accessTtl = const Duration(minutes: 10),
  }) {
    FlutterSecureStorage.setMockInitialValues(
      storedSession(
        jwt({
          'sub': 'staff-1',
          'sid': 'family-9',
          'exp':
              DateTime.now().toUtc().add(accessTtl).millisecondsSinceEpoch ~/
              1000,
        }),
      ),
    );
    return SessionController(httpClient: MockClient(handler));
  }

  http.Response rotationResponse(String accessToken) => http.Response(
    jsonEncode({
      'success': true,
      'data': {
        'accessToken': accessToken,
        'refreshToken': 'rotated-refresh',
        'expiresIn': '15m',
      },
    }),
    200,
    headers: {'content-type': 'application/json'},
  );

  test('a rotation stores both new tokens and shares one request', () async {
    var calls = 0;
    final newAccess = jwt({
      'sub': 'staff-1',
      'sid': 'family-9',
      'exp':
          DateTime.now()
              .toUtc()
              .add(const Duration(minutes: 15))
              .millisecondsSinceEpoch ~/
          1000,
    });
    final session = sessionWith((request) async {
      calls++;
      expect(request.url.path, endsWith('/auth/refresh'));
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['refreshToken'], 'refresh-token');
      return rotationResponse(newAccess);
    });
    await session.bootstrap();

    final outcomes = await Future.wait([
      session.refreshTokens(),
      session.refreshTokens(),
      session.refreshTokens(),
    ]);

    expect(calls, 1, reason: 'three concurrent 401s, one rotation');
    expect(outcomes, everyElement(RefreshOutcome.refreshed));
    expect(session.accessToken, newAccess);
    expect(session.refreshToken, 'rotated-refresh');
    // Persisted, so the next cold start does not replay the retired token.
    expect(
      await const FlutterSecureStorage().read(key: 'jx_refresh_token'),
      'rotated-refresh',
    );
    expect(
      await const FlutterSecureStorage().read(key: 'jx_access_token'),
      newAccess,
    );
  });

  test('signing out mid-rotation does not resurrect the session', () async {
    final release = Completer<void>();
    final session = sessionWith((request) async {
      if (request.url.path.endsWith('/auth/logout')) {
        return http.Response('{}', 200);
      }
      await release.future;
      return rotationResponse(jwt({'sub': 'staff-1', 'sid': 'family-9'}));
    });
    await session.bootstrap();

    final rotation = session.refreshTokens();
    await session.signOut();
    release.complete();

    expect(await rotation, RefreshOutcome.superseded);
    expect(session.isSignedIn, isFalse);
    expect(session.accessToken, isNull);
    expect(
      await const FlutterSecureStorage().read(key: 'jx_refresh_token'),
      isNull,
      reason: 'the rotated token must not be persisted after sign-out',
    );
  });

  test('a 401 from refresh is a rejection, a 500 is only an outage', () async {
    final rejected = sessionWith(
      (_) async =>
          http.Response('{"message":"Invalid or expired refresh token"}', 401),
    );
    await rejected.bootstrap();
    expect(await rejected.refreshTokens(), RefreshOutcome.rejected);

    final down = sessionWith((_) async => http.Response('oops', 500));
    await down.bootstrap();
    expect(await down.refreshTokens(), RefreshOutcome.unavailable);
    // The stored session is untouched — the user is not signed out by a 5xx.
    expect(down.isSignedIn, isTrue);
    expect(down.refreshToken, 'refresh-token');
  });

  test('a network failure is an outage, not a rejection', () async {
    final session = sessionWith(
      (_) async => throw http.ClientException('Connection reset'),
    );
    await session.bootstrap();

    expect(await session.refreshTokens(), RefreshOutcome.unavailable);
    expect(session.isSignedIn, isTrue);
  });

  test(
    'an expiring token renews ahead of the request, then backs off',
    () async {
      var calls = 0;
      final session = sessionWith((_) async {
        calls++;
        return http.Response('slow down', 429);
      }, accessTtl: const Duration(seconds: 5));
      await session.bootstrap();

      // 45-second leeway: five seconds of life left means renew now.
      expect(await session.ensureFreshToken(), isFalse);
      expect(calls, 1);
      // Throttled: the next screen does not immediately fire another rotation.
      expect(await session.ensureFreshToken(), isFalse);
      expect(calls, 1);
      expect(session.isSignedIn, isTrue);
    },
  );
}
