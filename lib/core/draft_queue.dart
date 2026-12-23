import 'dart:convert';

import 'api_cache.dart'; // re-use KeyValueStore seam

/// A single pending write that could not reach the server.
///
/// [kind] is a human-readable label shown in the draft inbox.
/// [method] is the HTTP verb (POST, PUT, PATCH, DELETE).
/// [path] is the API path without the base URL prefix.
/// [body] is the encoded JSON body, null for DELETE.
/// [savedAt] is the moment the draft was created.
/// [retries] counts how many times we tried and failed to replay this draft.
/// [storeId] is the branch active when the write was made, so a later replay
/// after a branch switch still lands on the branch the manager was standing in.
class PendingDraft {
  PendingDraft({
    required this.id,
    required this.kind,
    required this.method,
    required this.path,
    required this.savedAt,
    this.body,
    this.storeId,
    this.retries = 0,
  });

  final String id;
  final String kind;
  final String method;
  final String path;
  final Map<String, dynamic>? body;
  final String? storeId;
  final DateTime savedAt;
  final int retries;

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'method': method,
    'path': path,
    'body': body,
    'storeId': storeId,
    'savedAt': savedAt.toIso8601String(),
    'retries': retries,
  };

  factory PendingDraft.fromJson(Map<String, dynamic> json) => PendingDraft(
    id: '${json['id']}',
    kind: '${json['kind']}',
    method: '${json['method']}',
    path: '${json['path']}',
    body: json['body'] is Map
        ? Map<String, dynamic>.from(json['body'] as Map)
        : null,
    storeId: json['storeId'] as String?,
    savedAt: DateTime.tryParse('${json['savedAt']}') ?? DateTime.now(),
    retries: (json['retries'] as num?)?.toInt() ?? 0,
  );

  PendingDraft withRetries(int r) => PendingDraft(
    id: id,
    kind: kind,
    method: method,
    path: path,
    body: body,
    storeId: storeId,
    savedAt: savedAt,
    retries: r,
  );
}

/// Offline draft queue — persists writes that failed with a network error so
/// the manager can review and replay them when back online.
///
/// Only network failures are queued. A 4xx (validation, auth, permissions) is
/// a real server verdict and must surface immediately — queueing it would
/// mislead the user into thinking the action is pending, when the server
/// already rejected it. The UI checks [ApiException.isNetworkFailure] before
/// calling [enqueue].
///
/// Drafts are stored in the same encrypted store as tokens. Keys under
/// [prefix] are never touched by [ApiCache.clear], and [clear] here never
/// touches token or theme keys.
class DraftQueue {
  DraftQueue(this.store);

  static const prefix = 'jx_draft_';

  final KeyValueStore store;

  Future<List<PendingDraft>> loadAll() async {
    final keys = (await store.keys()).where((k) => k.startsWith(prefix));
    final drafts = <PendingDraft>[];
    for (final key in keys) {
      final raw = await store.read(key);
      if (raw == null) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          drafts.add(PendingDraft.fromJson(Map<String, dynamic>.from(decoded)));
        }
      } catch (_) {
        await store.delete(key);
      }
    }
    drafts.sort((a, b) => a.savedAt.compareTo(b.savedAt));
    return drafts;
  }

  Future<void> enqueue(PendingDraft draft) async {
    await store.write('$prefix${draft.id}', jsonEncode(draft.toJson()));
  }

  Future<void> remove(String id) async => store.delete('$prefix$id');

  Future<void> clear() async {
    final keys = (await store.keys()).where((k) => k.startsWith(prefix));
    for (final k in keys) {
      await store.delete(k);
    }
  }

  Future<int> count() async =>
      (await store.keys()).where((k) => k.startsWith(prefix)).length;
}
