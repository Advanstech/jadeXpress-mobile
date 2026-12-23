import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:http/http.dart' as http;

import 'api_cache.dart';
import 'draft_queue.dart';
import 'session.dart';

/// Thrown for every non-2xx API response. The API wraps payloads as
/// `{ success, data, timestamp }`, so callers never see the envelope.
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.isNetworkFailure = false});

  final String message;
  final int? statusCode;

  /// Timeout or unreachable server — the request never reached the API, so a
  /// cached read is legitimate and the session must survive. Contrast a 4xx,
  /// which is a real server verdict and must surface as-is.
  final bool isNetworkFailure;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

/// Thin client for the JadeXpress API (NestJS, global prefix `/api/v1`).
///
/// Every request carries the staff JWT plus, when a branch is active, the
/// `X-Store-Id` header — the API's `StoreScopeGuard` turns that into the
/// effective branch for the whole request, exactly like the web POS.
class ApiClient {
  ApiClient(
    this._session, {
    http.Client? httpClient,
    ApiCache? cache,
    DraftQueue? drafts,
  }) : _http = httpClient ?? http.Client(),
       _cache = cache ?? ApiCache(SecureKeyValueStore()),
       _drafts = drafts ?? DraftQueue(MemoryKeyValueStore());

  final SessionController _session;
  final http.Client _http;
  final ApiCache _cache;
  final DraftQueue _drafts;

  /// True while GETs are being served from the offline cache. The shell's
  /// banner listens to this; it flips back to false on the first response
  /// that reaches the network again.
  final ValueNotifier<bool> offline = ValueNotifier<bool>(false);

  /// When the payload currently being shown was last confirmed by the API.
  /// Null while reads are live.
  DateTime? lastCacheReadAt;

  /// While offline, cached screens skip the network entirely — except for a
  /// bounded probe every so often, otherwise recovery would never flip the
  /// banner back until some uncached GET happened to run.
  DateTime? _lastNetworkProbe;
  static const _offlineProbeGap = Duration(seconds: 15);

  /// Every build — debug included — talks to the production Railway API by
  /// default, because this app is almost always run on a physical phone or
  /// the Chrome harness against live data. Local API development is the
  /// explicit override:
  ///   flutter run --dart-define=API_BASE_URL=http://localhost:3001/api/v1
  /// (Android emulators reach the host machine on 10.0.2.2 instead of
  /// localhost; a physical phone on the LAN needs the Mac's network IP.)
  ///
  /// The Chrome harness is browser-bound by the API's production CORS list —
  /// pin the whitelisted port with `--web-port 59210` or use a native target.
  ///
  /// `dart:io` is not imported, so this compiles for the Chrome test harness
  /// as well as Android/iOS.
  static String get baseUrl {
    const override = String.fromEnvironment('API_BASE_URL');
    if (override.isNotEmpty) {
      return override.endsWith('/')
          ? override.substring(0, override.length - 1)
          : override;
    }
    return 'https://jadexpress-api-production.up.railway.app/api/v1';
  }

  /// GETs are the only offline-tolerant verb. A network failure falls back to
  /// the encrypted read cache; writes keep their live-or-fail behaviour so no
  /// approval, refund or journal entry is ever invented locally.
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    final cacheable = _cache.cacheableGet(path);
    final key = _cache.keyFor(
      path: path,
      query: query,
      storeId: _session.activeStoreId,
      staffId: _session.staff?.id,
    );

    // Fast path: we already know we are offline and have this screen cached —
    // do not make the manager wait out a 30-second timeout per tab. A probe
    // is still sent occasionally so the banner clears itself on recovery.
    final probeDue =
        _lastNetworkProbe == null ||
        DateTime.now().difference(_lastNetworkProbe!) > _offlineProbeGap;
    if (offline.value && cacheable && !probeDue) {
      final hit = await _cache.read(key);
      if (hit != null) {
        lastCacheReadAt = hit.storedAt;
        return hit.payload;
      }
    }
    _lastNetworkProbe = DateTime.now();

    try {
      final data = await _send('GET', path, query: query);
      _markOnline();
      if (cacheable) {
        unawaited(_cache.write(key, data));
      }
      return data;
    } on ApiException catch (e) {
      if (!e.isNetworkFailure || !cacheable) {
        if (e.isNetworkFailure) offline.value = true;
        rethrow;
      }
      final hit = await _cache.read(key);
      if (hit == null) {
        offline.value = true;
        rethrow;
      }
      offline.value = true;
      lastCacheReadAt = hit.storedAt;
      return hit.payload;
    }
  }

  /// Clears every cached read — called by sign-out so the next user on this
  /// device can never be served another staff member's scoped rows.
  Future<void> clearCache() => _cache.clear();

  /// Any response that reached the API proves the connection is back — a
  /// successful write must clear the banner just like a successful GET.
  void _markOnline() {
    lastCacheReadAt = null;
    if (offline.value) offline.value = false;
  }

  /// One cheap request used by the shell (on resume and on a timer while
  /// offline) to find out whether the API is reachable again. Never throws.
  Future<bool> probeConnection() async {
    _lastNetworkProbe = DateTime.now();
    try {
      await _send('GET', 'branches');
      _markOnline();
      return true;
    } on ApiException catch (e) {
      if (e.isNetworkFailure) offline.value = true;
      return false;
    }
  }

  // ── Draftable writes ──────────────────────────────────────────────────────

  /// How many drafts are currently sitting in the queue. Drive the drawer
  /// badge with `ValueListenableBuilder(valueListenable: api.draftCount, …)`.
  final ValueNotifier<int> draftCount = ValueNotifier<int>(0);

  /// Sync [draftCount] with the persisted queue — call on bootstrap and after
  /// every replay.
  Future<void> refreshDraftCount() async {
    draftCount.value = await _drafts.count();
  }

  Future<List<PendingDraft>> loadDrafts() => _drafts.loadAll();

  Future<void> discardDraft(String id) async {
    await _drafts.remove(id);
    await refreshDraftCount();
  }

  /// True while a [replayAllDrafts] run is in progress. The shell checks this
  /// before starting its own run so two loops cannot post the same draft.
  bool get replayingDrafts => _replayInFlight != null;
  Future<int>? _replayInFlight;

  /// Replay one draft. Returns true when the server accepted it.
  Future<bool> replayDraft(PendingDraft draft) async {
    try {
      await _send(
        draft.method,
        draft.path,
        body: draft.body,
        storeId: draft.storeId,
      );
      await _drafts.remove(draft.id);
      await refreshDraftCount();
      _markOnline();
      return true;
    } on ApiException catch (e) {
      if (!e.isNetworkFailure) {
        // 4xx — the server answered (so we are online) and rejected; remove
        // and rethrow the reason.
        await _drafts.remove(draft.id);
        await refreshDraftCount();
        _markOnline();
        rethrow;
      }
      offline.value = true;
      await _drafts.enqueue(draft.withRetries(draft.retries + 1));
      return false;
    }
  }

  /// Replay every draft in order, stop at first network failure.
  /// Returns the count successfully sent. Single-flight: a second caller joins
  /// the run already in progress instead of replaying the same rows twice.
  ///
  /// A 4xx on one draft (e.g. "Duplicate claim" or a product deleted since)
  /// must not hold up the rest of the queue: the rejected draft is removed
  /// and recorded in [lastReplayRejected]/[lastReplayError], then the loop
  /// continues with the next draft. [replayDraft] itself still throws for
  /// single-draft callers.
  Future<int> replayAllDrafts() {
    final inFlight = _replayInFlight;
    if (inFlight != null) return inFlight;
    final run = _replayAllDraftsOnce().whenComplete(
      () => _replayInFlight = null,
    );
    _replayInFlight = run;
    return run;
  }

  /// How many drafts the last [replayAllDrafts] run had refused by the server
  /// (4xx) and removed from the queue.
  int lastReplayRejected = 0;

  /// The server's reason for the most recent rejected draft in the last run.
  String? lastReplayError;

  Future<int> _replayAllDraftsOnce() async {
    var sent = 0;
    lastReplayRejected = 0;
    lastReplayError = null;
    for (final draft in await _drafts.loadAll()) {
      try {
        if (!await replayDraft(draft)) break;
        sent++;
      } on ApiException catch (e) {
        // The server answered and refused this draft; replayDraft already
        // removed it. Keep draining the queue so one bad row cannot strand
        // every queued action behind it.
        lastReplayRejected++;
        lastReplayError = e.message;
      }
    }
    return sent;
  }

  /// POST that queues a draft on network failure instead of throwing.
  /// Returns the server response, or null when saved offline.
  Future<dynamic> postWithDraft(
    String path, {
    required Object body,
    required String kind,
  }) async {
    try {
      final data = await _send('POST', path, body: body);
      _markOnline();
      return data;
    } on ApiException catch (e) {
      if (!e.isNetworkFailure) rethrow;
      await _enqueue(kind: kind, method: 'POST', path: path, body: body);
      return null;
    }
  }

  /// PUT that queues a draft on network failure instead of throwing.
  Future<dynamic> putWithDraft(
    String path, {
    required Object body,
    required String kind,
  }) async {
    try {
      final data = await _send('PUT', path, body: body);
      _markOnline();
      return data;
    } on ApiException catch (e) {
      if (!e.isNetworkFailure) rethrow;
      await _enqueue(kind: kind, method: 'PUT', path: path, body: body);
      return null;
    }
  }

  /// Monotonic suffix so two drafts queued in the same microsecond (e.g. a
  /// batch of offline approvals) never overwrite each other's storage key.
  int _draftSeq = 0;

  Future<void> _enqueue({
    required String kind,
    required String method,
    required String path,
    required Object body,
  }) async {
    final draft = PendingDraft(
      id: '${DateTime.now().microsecondsSinceEpoch}-${_draftSeq++}',
      kind: kind,
      method: method,
      path: path,
      body: body is Map ? Map<String, dynamic>.from(body) : null,
      storeId: _session.activeStoreId,
      savedAt: DateTime.now(),
    );
    await _drafts.enqueue(draft);
    offline.value = true;
    await refreshDraftCount();
  }

  Future<dynamic> post(String path, {Object? body}) =>
      _send('POST', path, body: body);

  Future<dynamic> put(String path, {Object? body}) =>
      _send('PUT', path, body: body);

  Future<dynamic> patch(String path, {Object? body}) =>
      _send('PATCH', path, body: body);

  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, dynamic>? query,
    Object? body,
    bool allowRefresh = true,
    String? storeId,
  }) async {
    final uri = Uri.parse('$baseUrl/$path').replace(
      queryParameters: query == null
          ? null
          : {
              for (final e in query.entries)
                if (e.value != null) e.key: '${e.value}',
            },
    );

    // Renew shortly before the access token expires, so the first screen after
    // a 15-minute idle does not pay for a 401 plus a retry. Best effort: if the
    // server cannot be reached the request still goes out with what we have.
    if (allowRefresh && _session.isSignedIn && !_isCredentialPath(path)) {
      await _session.ensureFreshToken();
    }

    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (_session.accessToken != null)
        'Authorization': 'Bearer ${_session.accessToken}',
      if ((storeId ?? _session.activeStoreId) != null)
        'X-Store-Id': storeId ?? _session.activeStoreId!,
    };

    late http.Response res;
    try {
      final request = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      res = await http.Response.fromStream(
        await _http.send(request).timeout(const Duration(seconds: 30)),
      );
    } on TimeoutException {
      throw ApiException(
        'The server took too long to respond. Check your connection.',
        isNetworkFailure: true,
      );
    } on http.ClientException {
      // On Android/iOS the http package wraps `SocketException` in this; in the
      // browser it is the failed fetch. One catch covers both.
      throw ApiException(
        'Cannot reach JadeXpress at $baseUrl.',
        isNetworkFailure: true,
      );
    }

    if (res.statusCode == 401 &&
        allowRefresh &&
        _session.refreshToken != null) {
      final outcome = await _session.refreshTokens();
      if (outcome == RefreshOutcome.refreshed) {
        return _send(
          method,
          path,
          query: query,
          body: body,
          allowRefresh: false,
          storeId: storeId,
        );
      }
      if (outcome == RefreshOutcome.superseded) {
        throw ApiException(
          'Your session changed. Please try again.',
          statusCode: 401,
        );
      }
      if (outcome == RefreshOutcome.rejected) {
        await _session.signOut();
        throw ApiException(
          'Your session expired. Please sign in again.',
          statusCode: 401,
        );
      }
      // Server unreachable or throttled — the stored session is still good,
      // and the GET caller may still have a cached read of this screen.
      throw ApiException(
        'Could not confirm your session. Check your connection and try again.',
        isNetworkFailure: true,
      );
    }

    final dynamic decoded = res.body.isEmpty ? null : jsonDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (decoded is Map && decoded['success'] == true) return decoded['data'];
      return decoded;
    }

    // The server's wording is written for logs, not for a cashier mid-queue.
    if (res.statusCode == 429) {
      throw ApiException(
        'Too many attempts. Please wait a minute, then try again.',
        statusCode: 429,
      );
    }
    if (res.statusCode >= 500) {
      throw ApiException(
        'The server is having trouble right now. Try again in a moment.',
        statusCode: res.statusCode,
      );
    }

    final message =
        _errorMessage(decoded) ?? 'Request failed (${res.statusCode}).';
    throw ApiException(message, statusCode: res.statusCode);
  }

  /// Sign-in and refresh must never trigger the proactive refresh.
  bool _isCredentialPath(String path) =>
      path.startsWith('auth/login') ||
      path.startsWith('auth/pin-login') ||
      path.startsWith('auth/refresh');

  String? _errorMessage(dynamic decoded) {
    if (decoded is! Map) return null;
    var message = decoded['message'] ?? decoded['error'];
    // Validation failures nest the reason one level down:
    // { message: { message: 'Validation failed', errors: { email: [...] } } }
    if (message is Map) {
      final detail = _flattenErrors(message['errors']);
      if (detail != null) return detail;
      message = message['message'] ?? message['error'];
    }
    if (message is List) return message.map((m) => '$m').join('\n');
    if (message is String && message.isNotEmpty) return message;
    return null;
  }

  /// Turns `{ email: ['Invalid email'], pin: ['Required'] }` into readable
  /// lines — field names are dropped because the form already labels them.
  String? _flattenErrors(dynamic errors) {
    if (errors is! Map) return null;
    final lines = <String>[];
    for (final value in errors.values) {
      if (value is List) {
        lines.addAll(value.map((e) => '$e'));
      } else if (value != null) {
        lines.add('$value');
      }
    }
    return lines.isEmpty ? null : lines.join('\n');
  }
}
