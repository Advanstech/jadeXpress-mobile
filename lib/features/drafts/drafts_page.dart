import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/draft_queue.dart';
import '../../core/format.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';

/// Lists every pending offline draft and lets the manager replay or discard
/// individual items. Auto-replay fires when the page opens and the client
/// reports it is back online.
class DraftsPage extends StatefulWidget {
  const DraftsPage({super.key, required this.session});
  final SessionController session;

  @override
  State<DraftsPage> createState() => _DraftsPageState();
}

class _DraftsPageState extends State<DraftsPage> {
  List<PendingDraft> _drafts = const [];
  bool _loading = true;
  bool _replaying = false;
  String? _error;

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _drafts = await _api.loadDrafts();
      // Keep the drawer badge in step with what this screen just read.
      await _api.refreshDraftCount();
    } catch (e) {
      _error = '$e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }

    // Auto-replay if we are back online and have drafts.
    if (!_api.offline.value && _drafts.isNotEmpty) {
      _replayAll();
    }
  }

  Future<void> _replayAll() async {
    if (_replaying) return;
    setState(() => _replaying = true);
    try {
      final sent = await _api.replayAllDrafts();
      if (!mounted) return;
      final rejected = _api.lastReplayRejected;
      if (rejected > 0) {
        final reason = _api.lastReplayError;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$sent sent, $rejected refused by the server'
              '${reason != null ? ' (last: $reason)' : ''}. '
              'Refused drafts were removed from the queue.',
            ),
          ),
        );
      } else if (sent > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              sent == _drafts.length
                  ? 'All drafts sent successfully.'
                  : '$sent of ${_drafts.length} drafts sent.',
            ),
          ),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
        // A 4xx removed the rejected draft — reload so the list is not stale.
        await _load();
      }
    } finally {
      if (mounted) setState(() => _replaying = false);
    }
  }

  Future<void> _replaySingle(PendingDraft draft) async {
    if (_replaying) return;
    setState(() => _replaying = true);
    try {
      final ok = await _api.replayDraft(draft);
      if (!mounted) return;
      if (ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Draft sent successfully.')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Still offline — draft kept.')),
        );
      }
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
        await _load();
      }
    } finally {
      if (mounted) setState(() => _replaying = false);
    }
  }

  Future<void> _discard(PendingDraft draft) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard draft?'),
        content: Text(
          'This permanently removes "${draft.kind}". '
          'The action will not reach the server.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ctx.jadeColors.danger,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _api.discardDraft(draft.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Offline drafts'),
        actions: [
          if (_drafts.isNotEmpty && !_replaying)
            TextButton.icon(
              onPressed: _replayAll,
              icon: const Icon(Icons.send_rounded, size: 18),
              label: const Text('Send all'),
            ),
          if (_replaying)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: ResponsiveLayout.listPadding(context),
          children: [
            PageIntro(
              eyebrow: 'PENDING ACTIONS',
              title: 'Offline drafts',
              subtitle: _drafts.isEmpty
                  ? 'Nothing queued — all actions reached the server.'
                  : '${_drafts.length} action${_drafts.length == 1 ? '' : 's'} '
                        'saved while offline. Connect to send them.',
              trailing: JadeIconBox(
                Icons.outbox_outlined,
                size: 48,
                color: _drafts.isEmpty ? colors.primary : colors.warning,
              ),
            ),
            const SizedBox(height: 10),
            // Offline indicator banner
            ValueListenableBuilder<bool>(
              valueListenable: _api.offline,
              builder: (context, isOffline, _) {
                if (!isOffline) return const SizedBox.shrink();
                return Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.attentionSurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: colors.attentionBorder),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.wifi_off_rounded,
                        size: 18,
                        color: JadeTheme.warning,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'You\'re offline. Drafts will be sent automatically '
                          'when the connection returns.',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            if (_loading)
              const LoadingState(label: 'Loading drafts…')
            else if (_error != null)
              InlineError(message: _error!, onRetry: _load)
            else if (_drafts.isEmpty)
              _EmptyState(colors: colors)
            else
              for (final draft in _drafts)
                _DraftCard(
                  draft: draft,
                  replaying: _replaying,
                  onReplay: () => _replaySingle(draft),
                  onDiscard: () => _discard(draft),
                ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.colors});
  final JadeColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          JadeIconBox(
            Icons.check_circle_outline_rounded,
            size: 60,
            color: colors.primary,
          ),
          const SizedBox(height: 14),
          Text(
            'Nothing pending',
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            'All actions have reached the server.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.muted),
          ),
        ],
      ),
    );
  }
}

class _DraftCard extends StatelessWidget {
  const _DraftCard({
    required this.draft,
    required this.replaying,
    required this.onReplay,
    required this.onDiscard,
  });

  final PendingDraft draft;
  final bool replaying;
  final VoidCallback onReplay;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final verb = draft.method == 'DELETE'
        ? 'Delete'
        : draft.method == 'PUT'
        ? 'Update'
        : 'Create';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                JadeIconBox(
                  Icons.outbox_outlined,
                  size: 40,
                  color: colors.warning,
                  background: colors.attentionSurface,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        draft.kind,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$verb · ${draft.path} · '
                        'saved ${dateTimeLabel(draft.savedAt.toIso8601String())}',
                        style: TextStyle(fontSize: 12, color: colors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (draft.retries > 0) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: colors.attentionSurface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.attentionBorder),
                ),
                child: Text(
                  '${draft.retries} failed attempt${draft.retries == 1 ? '' : 's'}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: JadeTheme.warning,
                  ),
                ),
              ),
            ],
            if (draft.body != null) ...[
              const SizedBox(height: 10),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Review payload',
                  style: TextStyle(fontSize: 13, color: colors.muted),
                ),
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.surfaceAlt,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Text(
                        const JsonEncoder.withIndent('  ').convert(draft.body),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: replaying ? null : onDiscard,
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: const Text('Discard'),
                  style: TextButton.styleFrom(foregroundColor: colors.danger),
                ),
                const SizedBox(width: 6),
                FilledButton.icon(
                  onPressed: replaying
                      ? null
                      : () {
                          HapticFeedback.lightImpact();
                          onReplay();
                        },
                  icon: const Icon(Icons.send_rounded, size: 16),
                  label: const Text('Send now'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
