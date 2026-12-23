import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A cached GET payload plus the moment it was last served by the network.
class CachedPayload {
  const CachedPayload({required this.payload, required this.storedAt});
  final dynamic payload;
  final DateTime storedAt;
}

/// Minimal key/value contract the cache needs. Production wraps the same
/// encrypted store the session tokens live in; tests (and any future platform
/// without secure storage) inject an in-memory implementation.
abstract class KeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<Set<String>> keys();
}

/// Backs the cache with the app's existing encrypted store. Only keys under
/// [ApiCache.prefix] are ever listed or removed, so token and theme entries
/// are never touched by cache housekeeping.
class SecureKeyValueStore implements KeyValueStore {
  SecureKeyValueStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<Set<String>> keys() async {
    final all = await _storage.readAll();
    return all.keys.toSet();
  }
}

/// In-memory store for tests — same contract, no platform channels.
class MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _entries = {};

  @override
  Future<String?> read(String key) async => _entries[key];

  @override
  Future<void> write(String key, String value) async => _entries[key] = value;

  @override
  Future<void> delete(String key) async => _entries.remove(key);

  @override
  Future<Set<String>> keys() async => _entries.keys.toSet();
}

/// Offline read cache for the manager app.
///
/// The app is a thin, auditable client: every decision still happens on the
/// server. Offline therefore means *reading yesterday's truth, clearly
/// labelled*, never acting on it:
///
/// * Only GET responses of read endpoints are cached — payments status and
///   the auth/refresh rails are excluded so a stale "paid" or a stale session
///   verdict can never come from local storage.
/// * Writes (approve, reject, journal entries) are never queued or replayed.
///   They fail with the client's existing connection message; the offline
///   banner explains why, and the server's own audit trail stays the single
///   record of a decision.
/// * Cache keys include the active branch and the signed-in staff member,
///   because the API scopes the same path per branch and per role — serving
///   another branch's or manager's rows from this device would be wrong even
///   online.
/// * Sign-out clears the cache for the same reason.
class ApiCache {
  ApiCache(this.store, {this.maxEntries = 40, this.maxBlobChars = 300_000});

  static const prefix = 'jx_cache_';

  final KeyValueStore store;
  final int maxEntries;
  final int maxBlobChars;

  /// Whether a GET to [path] may be cached and served from cache offline.
  /// Anything that reports money state or credentials stays network-only.
  bool cacheableGet(String path) {
    if (path.startsWith('auth/')) return false;
    if (path.startsWith('payments/')) return false;
    if (path.startsWith('ai/')) return false;
    return true;
  }

  /// Stable cache key for one GET: branch + staff + path + sorted query.
  String keyFor({
    required String path,
    Map<String, dynamic>? query,
    String? storeId,
    String? staffId,
  }) {
    final params = query == null
        ? ''
        : (query.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
              .where((e) => e.value != null)
              .map((e) => '${e.key}=${e.value}')
              .join('&');
    return '$prefix${storeId ?? '-'}|${staffId ?? '-'}|$path'
        '${params.isEmpty ? '' : '?$params'}';
  }

  /// Persists [payload] with its timestamp. Oversized payloads are skipped
  /// rather than truncated — a half receipt is worse than none — and the
  /// oldest entries are evicted beyond [maxEntries].
  Future<void> write(String key, dynamic payload) async {
    try {
      final blob = jsonEncode({
        'at': DateTime.now().toUtc().toIso8601String(),
        'payload': payload,
      });
      if (blob.length > maxBlobChars) return;

      final existing = (await keysWithPrefix());
      if (!existing.contains(key) && existing.length >= maxEntries) {
        final oldest = await _oldestEntries(existing, key);
        for (final victim in oldest) {
          await store.delete(victim);
        }
      }
      await store.write(key, blob);
    } catch (_) {
      // Storage full or unavailable: offline reads simply stay without this
      // entry, the network path is unaffected.
    }
  }

  Future<CachedPayload?> read(String key) async {
    try {
      final blob = await store.read(key);
      if (blob == null) return null;
      final decoded = jsonDecode(blob);
      if (decoded is! Map) return null;
      final at = DateTime.tryParse('${decoded['at'] ?? ''}');
      if (at == null) return null;
      return CachedPayload(payload: decoded['payload'], storedAt: at);
    } catch (_) {
      return null;
    }
  }

  /// Removes every cache entry — used on sign-out so one manager's scoped
  /// rows are never served to whoever signs in next on this device.
  Future<void> clear() async {
    try {
      for (final key in await keysWithPrefix()) {
        await store.delete(key);
      }
    } catch (_) {}
  }

  Future<Set<String>> keysWithPrefix() async {
    final all = await store.keys();
    return all.where((k) => k.startsWith(prefix)).toSet();
  }

  /// Keys of the oldest cached entries, enough to bring the count back under
  /// the cap once [key] is added. Reads each blob's timestamp; entry counts
  /// are capped at [maxEntries], so this stays a handful of small reads.
  Future<List<String>> _oldestEntries(
    Set<String> existing,
    String incoming,
  ) async {
    final stamped = <({String key, DateTime at})>[];
    for (final key in existing) {
      final hit = await read(key);
      if (hit != null) stamped.add((key: key, at: hit.storedAt));
    }
    stamped.sort((a, b) => a.at.compareTo(b.at));
    final overflow = existing.length + 1 - maxEntries;
    if (overflow <= 0) return const [];
    return stamped
        .where((e) => e.key != incoming)
        .take(overflow)
        .map((e) => e.key)
        .toList();
  }
}
