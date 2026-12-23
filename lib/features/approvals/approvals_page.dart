import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/format.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'approvals_repository.dart';

class ApprovalsPage extends StatefulWidget {
  const ApprovalsPage({
    super.key,
    required this.session,
    this.onPendingChanged,
  });

  final SessionController session;
  final ValueChanged<int>? onPendingChanged;

  @override
  State<ApprovalsPage> createState() => ApprovalsPageState();
}

class ApprovalsPageState extends State<ApprovalsPage> {
  static const _visiblePageSize = 20;

  late final _repo = ApprovalsRepository(widget.session.api);
  ApprovalsFeed? _feed;
  ApprovalsResult? _result;
  String? _error;
  bool _loading = true;
  bool _loadingMore = false;
  ApprovalKind? _filter;
  int _visibleCount = _visiblePageSize;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _runLoad();
  }

  Future<void> _runLoad() async {
    final generation = ++_loadGeneration;
    final feed = _repo.createFeed();
    try {
      final result = await feed.loadFirst();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _feed = feed;
        _result = result;
        _error = null;
        _loading = false;
        _loadingMore = false;
        _visibleCount = _visiblePageSize;
        // After a decision empties the queue that was open, drop the filter so
        // the manager lands on the live queue instead of a stranded empty view.
        if (_filter != null &&
            !result.items.any((item) => item.kind == _filter)) {
          _filter = null;
        }
      });
      widget.onPendingChanged?.call(result.items.length);
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = e is ApiException
            ? e.message
            : 'The approval queues could not be loaded.';
      });
    }
  }

  /// A block body is essential here: an arrow callback would return the newly
  /// assigned Future to setState, which Flutter rejects at runtime.
  void reload() {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    _runLoad();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    await _runLoad();
  }

  void _selectFilter(ApprovalKind? kind) {
    setState(() {
      _filter = kind;
      _visibleCount = _visiblePageSize;
    });
  }

  Future<void> _loadMore() async {
    final feed = _feed;
    final current = _result;
    if (_loadingMore || feed == null || current == null) return;

    final currentItems = _filter == null
        ? current.items
        : current.items.where((item) => item.kind == _filter).toList();

    // Reveal the next slice of rows already in memory before paying for a
    // network round-trip.
    if (_visibleCount < currentItems.length) {
      setState(() => _visibleCount += _visiblePageSize);
      return;
    }
    if (!current.hasMore) return;

    final oldMatching = currentItems.length;
    final shownBefore = _visibleCount < oldMatching
        ? _visibleCount
        : oldMatching;
    setState(() => _loadingMore = true);
    try {
      var updated = await feed.loadMore();
      if (!mounted) return;
      // A kind filter may only exist on older pages; keep scanning so one tap
      // lands on rows the manager can actually see.
      for (var i = 0; i < 3 && _filter != null && updated.hasMore; i++) {
        final matching = updated.items
            .where((item) => item.kind == _filter)
            .length;
        if (matching > oldMatching) break;
        updated = await feed.loadMore();
        if (!mounted) return;
      }
      setState(() {
        _result = updated;
        _loadingMore = false;
        _visibleCount = shownBefore + _visiblePageSize;
        if (_filter != null &&
            !updated.items.any((item) => item.kind == _filter)) {
          _filter = null;
        }
      });
      widget.onPendingChanged?.call(updated.items.length);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException
                ? e.message
                : 'Older approvals could not be loaded.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(onRefresh: _refresh, child: _buildBody(context));
  }

  Widget _buildBody(BuildContext context) {
    final padding = ResponsiveLayout.listPadding(
      context,
      top: 18,
      bottom: 32,
      includeBottomSafeArea: false,
    );
    if (_loading) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        children: const [
          PageIntro(
            eyebrow: 'DECISION DESK',
            title: 'Approvals',
            subtitle: 'Everything waiting for your review, in one place.',
          ),
          SizedBox(height: 70),
          LoadingState(label: 'Gathering every approval queue…'),
        ],
      );
    }
    if (_error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        children: [
          const PageIntro(
            eyebrow: 'DECISION DESK',
            title: 'Approvals',
            subtitle: 'Everything waiting for your review, in one place.',
          ),
          const SizedBox(height: 24),
          InlineError(message: _error!, onRetry: reload),
        ],
      );
    }

    final result =
        _result ?? const ApprovalsResult(items: [], incomplete: true);
    final allItems = result.items;
    final incomplete = result.incomplete;
    final colors = context.jadeColors;
    final items = _filter == null
        ? allItems
        : allItems.where((item) => item.kind == _filter).toList();
    final visible = items.length <= _visibleCount
        ? items
        : items.sublist(0, _visibleCount);
    final hasLocalMore = visible.length < items.length;
    final hasMore = hasLocalMore || result.hasMore;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      children: [
        PageIntro(
          eyebrow: 'DECISION DESK',
          title: 'Approvals',
          subtitle: allItems.isEmpty
              ? (incomplete
                    ? 'Some approval queues could not be read. Pull down to try again.'
                    : (result.hasMore
                          ? 'No open items on the newest page · older records may still need review.'
                          : 'Your queues are clear. Pull down to check again.'))
              : '${allItems.length} open item${allItems.length == 1 ? '' : 's'} · newest first${result.hasMore ? ' · more available' : ''}',
          trailing: allItems.isEmpty || incomplete
              ? null
              : const JadeIconBox(Icons.fact_check_outlined, size: 44),
        ),
        const SizedBox(height: 18),
        if (incomplete) ...[
          InlineWarning(
            title: 'Not every queue could be read',
            message: allItems.isEmpty
                ? 'You are offline or the server did not answer, so this is not a confirmed all-clear. Decisions still need a connection.'
                : 'Offline or the server did not answer — some queues may be missing below. Items shown are from the last successful read.',
          ),
          const SizedBox(height: 18),
        ],
        if (allItems.isEmpty && !incomplete && !result.hasMore)
          _AllClear(onRefresh: reload)
        else if (allItems.isEmpty && !incomplete)
          _OlderQueuePrompt(loading: _loadingMore, onLoadMore: _loadMore)
        else if (allItems.isEmpty)
          Center(
            child: OutlinedButton.icon(
              onPressed: reload,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Try again'),
            ),
          )
        else ...[
          _QueueSummary(items: allItems),
          const SizedBox(height: 16),
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _FilterChip(
                  label: 'All ${allItems.length}',
                  selected: _filter == null,
                  onSelected: () => _selectFilter(null),
                ),
                for (final kind in ApprovalKind.values)
                  if (allItems.any((item) => item.kind == kind)) ...[
                    const SizedBox(width: 8),
                    _FilterChip(
                      label:
                          '${_shortLabel(kind)} ${allItems.where((item) => item.kind == kind).length}',
                      selected: _filter == kind,
                      onSelected: () => _selectFilter(kind),
                    ),
                  ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (items.isEmpty)
            _FilteredEmpty(
              label: _filter?.label ?? '',
              onClear: () => _selectFilter(null),
            )
          else
            for (final item in visible) ...[
              _ApprovalCard(
                item: item,
                canApprove:
                    widget.session.staff != null &&
                    item.kind.canBeApprovedBy(widget.session.staff!),
                onDecide: () => _openDecision(item),
              ),
              const SizedBox(height: 12),
            ],
          if (hasMore) ...[
            const SizedBox(height: 4),
            Center(
              child: Column(
                children: [
                  Text(
                    'Showing ${visible.length} of ${items.length} loaded'
                    '${result.hasMore ? ' · older pages on server' : ''}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.muted,
                      fontSize: 12,
                      fontFeatures: JadeTheme.tabularFigures,
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _loadingMore ? null : _loadMore,
                    icon: _loadingMore
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.expand_more_rounded, size: 18),
                    label: Text(
                      _loadingMore
                          ? 'Loading older approvals…'
                          : 'Load more approvals',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ] else if (items.isNotEmpty) ...[
            const SizedBox(height: 4),
            Center(
              child: Text(
                'Showing all ${items.length} loaded',
                style: TextStyle(
                  color: colors.muted,
                  fontSize: 12,
                  fontFeatures: JadeTheme.tabularFigures,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          Center(
            child: Text(
              'Every decision is verified by the API and written to the audit log.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.muted, fontSize: 12, height: 1.45),
            ),
          ),
        ],
      ],
    );
  }

  String _shortLabel(ApprovalKind kind) => switch (kind) {
    ApprovalKind.eod => 'EOD',
    ApprovalKind.refund => 'Refunds',
    ApprovalKind.expense => 'Expenses',
    ApprovalKind.purchaseOrder => 'POs',
    ApprovalKind.authorization => 'Payments',
    ApprovalKind.transfer => 'Transfers',
  };

  Future<void> _openDecision(ApprovalItem item) async {
    final staff = widget.session.staff;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _DecisionSheet(
        item: item,
        repo: _repo,
        staff: staff,
        canApprove: staff != null && item.kind.canBeApprovedBy(staff),
        onDecided: reload,
      ),
    );
  }
}

class _DecisionSheet extends StatefulWidget {
  const _DecisionSheet({
    required this.item,
    required this.repo,
    required this.staff,
    required this.canApprove,
    required this.onDecided,
  });

  final ApprovalItem item;
  final ApprovalsRepository repo;
  final StaffMember? staff;
  final bool canApprove;

  /// Fired after the server accepts the decision, so the queue behind the
  /// sheet reloads and its filter chips/counts stay in sync.
  final VoidCallback onDecided;

  @override
  State<_DecisionSheet> createState() => _DecisionSheetState();
}

class _DecisionSheetState extends State<_DecisionSheet> {
  late ApprovalItem _item = widget.item;
  final _note = TextEditingController();
  bool _busy = false;
  bool _shiftsDone = false;
  List<StaffShift> _shifts = const [];

  /// This session's decision, if one was just made. Kept so the sheet can
  /// show the new status and who approved/rejected instead of vanishing.
  bool? _approved;
  StaffRef? _decidedBy;
  String? _decidedAt;
  String? _rejectReason;

  bool get _decided => _approved != null;

  @override
  void initState() {
    super.initState();
    if (_item.kind == ApprovalKind.eod && _item.eod != null) {
      _loadShifts();
    } else {
      _shiftsDone = true;
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadShifts() async {
    final shifts = await widget.repo.loadShiftsForDate(_item.eod?.businessDate);
    if (!mounted) return;
    setState(() {
      _shifts = shifts;
      _shiftsDone = true;
    });
  }

  StaffRef? get _signedInStaff =>
      widget.staff == null ? null : StaffRef.fromStaff(widget.staff!);

  Future<void> _approve() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(
          Icons.fact_check_outlined,
          color: context.jadeColors.primary,
        ),
        title: const Text('Confirm your approval'),
        content: Text(
          '${_item.kind.label} · ${_item.title}\n\nThis action is recorded in the audit log against your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Approve'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    final note = _note.text.trim();
    final fallback = _signedInStaff;
    final now = DateTime.now().toUtc().toIso8601String();
    try {
      final updated = await widget.repo.approve(_item, note: note);
      if (!mounted) return;
      var next = updated ?? _item.copyWith(status: 'approved');
      final eod = next.eod;
      if (eod != null && eod.approvedBy == null) {
        next = next.copyWith(
          eod: eod.copyWith(approvedBy: fallback, approvedAt: now),
        );
      }
      setState(() {
        _item = next;
        _approved = true;
        _decidedBy = next.eod?.approvedBy ?? fallback;
        _decidedAt = next.eod?.approvedAt ?? now;
        _busy = false;
      });
      widget.onDecided();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${_item.kind.label} approved')));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'The decision could not be saved. Check your connection and try again.',
          ),
        ),
      );
    }
  }

  Future<void> _reject() async {
    if (_busy) return;
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _RejectReasonSheet(item: _item),
    );
    if (reason == null || !mounted) return;

    setState(() => _busy = true);
    final fallback = _signedInStaff;
    final now = DateTime.now().toUtc().toIso8601String();
    try {
      final updated = await widget.repo.reject(_item, reason: reason);
      if (!mounted) return;
      var next = updated ?? _item.copyWith(status: 'rejected');
      final eod = next.eod;
      if (eod != null &&
          (eod.rejectedBy == null || eod.rejectionReason == null)) {
        next = next.copyWith(
          eod: eod.copyWith(
            rejectedBy: eod.rejectedBy ?? fallback,
            rejectedAt: eod.rejectedAt ?? now,
            rejectionReason: eod.rejectionReason ?? reason,
          ),
        );
      }
      setState(() {
        _item = next;
        _approved = false;
        _decidedBy = next.eod?.rejectedBy ?? fallback;
        _decidedAt = next.eod?.rejectedAt ?? now;
        _rejectReason = reason;
        _busy = false;
      });
      widget.onDecided();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${_item.kind.label} rejected')));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'The decision could not be saved. Check your connection and try again.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final eod = _item.eod;
    final status = _item.status ?? (_approved == true ? 'approved' : 'pending');
    final supportsNote =
        _item.kind == ApprovalKind.purchaseOrder ||
        _item.kind == ApprovalKind.transfer;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  JadeIconBox(_item.kind.icon, size: 42),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _decided ? 'DECISION RECORDED' : 'REVIEW REQUEST',
                          style: TextStyle(
                            color: colors.muted,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _item.kind.label,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                _item.title.isEmpty ? _item.kind.label : _item.title,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (_item.subtitle.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  _item.subtitle,
                  style: TextStyle(color: colors.muted, height: 1.5),
                ),
              ],
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.surfaceAlt,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _item.kind == ApprovalKind.eod
                                ? 'SALES TOTAL'
                                : 'AMOUNT',
                            style: TextStyle(
                              color: colors.muted,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            money(_item.amountPesewas),
                            style: TextStyle(
                              color: colors.primaryStrong,
                              fontSize: 27,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              fontFeatures: JadeTheme.tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                    StatusChip(status: status),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(Icons.schedule_outlined, size: 16, color: colors.muted),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'Submitted ${dateTimeLabel(_item.createdAt)}',
                      style: TextStyle(color: colors.muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
              if (_decided) ...[
                const SizedBox(height: 16),
                _DecisionReceipt(
                  approved: _approved == true,
                  status: status,
                  by: _decidedBy,
                  at: _decidedAt,
                  reason: _approved == true ? null : _rejectReason,
                ),
              ],
              if (_item.kind == ApprovalKind.eod && eod != null) ...[
                if (eod.autoClosed) ...[
                  const SizedBox(height: 16),
                  _AutoClosedNote(detail: eod),
                ],
                const SizedBox(height: 16),
                _EodBreakdown(detail: eod),
                const SizedBox(height: 12),
                _EodReconciliation(detail: eod),
                if (_hasAuditTrail(eod)) ...[
                  const SizedBox(height: 12),
                  _EodAuditTrail(detail: eod, submittedAt: _item.createdAt),
                ],
                if (!_shiftsDone || _shifts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _StaffShiftsCard(
                    businessDate: eod.businessDate,
                    shifts: _shifts,
                    loading: !_shiftsDone,
                  ),
                ],
              ],
              const SizedBox(height: 20),
              if (_decided) ...[
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
                const SizedBox(height: 12),
                const _SignedFooter(),
              ] else if (!widget.canApprove)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.attentionSurface,
                    border: Border.all(color: colors.attentionBorder),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Text(
                    _item.kind == ApprovalKind.expense
                        ? 'Expenses need manager or owner level to sign off. You can review the details, but the API will not accept a decision from this role.'
                        : 'Your role can review this request but cannot sign it off.',
                    style: const TextStyle(fontSize: 13, height: 1.45),
                  ),
                )
              else ...[
                if (supportsNote) ...[
                  TextField(
                    controller: _note,
                    textInputAction: TextInputAction.done,
                    textCapitalization: TextCapitalization.sentences,
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    decoration: const InputDecoration(
                      labelText: 'Sign-off note (optional)',
                      hintText: 'Add instructions or audit note…',
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                FilledButton.icon(
                  onPressed: _busy ? null : _approve,
                  icon: _busy
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_rounded),
                  label: const Text('Approve request'),
                ),
                if (_item.kind.canReject) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _reject,
                    icon: const Icon(Icons.close_rounded),
                    label: const Text('Reject with a reason'),
                  ),
                ],
                const SizedBox(height: 12),
                const _SignedFooter(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

bool _hasAuditTrail(EodDetail detail) =>
    detail.initiatedBy != null ||
    detail.closedBy != null ||
    detail.approvedBy != null ||
    detail.rejectedBy != null ||
    detail.autoClosed ||
    detail.closedAt != null;

class _SignedFooter extends StatelessWidget {
  const _SignedFooter();

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.verified_user_outlined, size: 14, color: colors.muted),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            'Signed against your staff account',
            style: TextStyle(color: colors.muted, fontSize: 12),
          ),
        ),
      ],
    );
  }
}

class _DecisionReceipt extends StatelessWidget {
  const _DecisionReceipt({
    required this.approved,
    required this.status,
    this.by,
    this.at,
    this.reason,
  });

  final bool approved;
  final String status;
  final StaffRef? by;
  final String? at;
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final accent = approved ? colors.primary : colors.danger;
    final who = by?.fullName;
    final role = by?.roleLabel ?? '';
    final title = approved
        ? (who == null ? 'Approved' : 'Approved by $who')
        : (who == null ? 'Rejected' : 'Rejected by $who');
    final meta = [
      if (role.isNotEmpty) role,
      if (at != null) dateTimeLabel(at),
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.07),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            approved ? Icons.verified_rounded : Icons.cancel_outlined,
            color: accent,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: TextStyle(color: colors.muted, fontSize: 12.5),
                  ),
                ],
                if (!approved && reason != null && reason!.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Text(
                    'Reason: $reason',
                    style: const TextStyle(fontSize: 13, height: 1.4),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  'Status is now ${status.replaceAll('_', ' ')}. The rest of the queue is refreshed.',
                  style: TextStyle(color: colors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({
    required this.title,
    required this.children,
    this.trailing,
  });

  final String title;
  final String? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        border: Border.all(color: colors.line),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.muted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              if (trailing != null)
                Text(
                  trailing!,
                  style: TextStyle(color: colors.muted, fontSize: 11.5),
                ),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

class _AutoClosedNote extends StatelessWidget {
  const _AutoClosedNote({required this.detail});

  final EodDetail detail;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final notes = detail.varianceNotes;
    final text = notes != null && notes.toLowerCase().startsWith('auto-closed')
        ? notes
        : 'Auto-closed at end of day — nobody closed this manually. Counted cash was assumed to match the system.';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.attentionSurface,
        border: Border.all(color: colors.attentionBorder),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.nightlight_round, size: 18, color: colors.warning),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AUTO-CLOSED',
                  style: TextStyle(
                    color: colors.warning,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 3),
                Text(text, style: const TextStyle(fontSize: 13, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRowData {
  const _DetailRowData(this.label, this.value, {this.danger = false});

  final String label;
  final String value;
  final bool danger;
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({required this.data});

  final _DetailRowData data;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              data.label,
              style: TextStyle(fontSize: 13, color: colors.text),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            data.value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: data.danger ? colors.danger : colors.text,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

class _EodBreakdown extends StatelessWidget {
  const _EodBreakdown({required this.detail});

  final EodDetail detail;

  @override
  Widget build(BuildContext context) {
    final sales = detail.saleCount?.round();
    final rows = <_DetailRowData>[
      _DetailRowData('Cash sales', money(detail.cashTotal)),
      _DetailRowData('MoMo sales', money(detail.momoTotal)),
      _DetailRowData('Card sales', money(detail.cardTotal)),
      if ((detail.openingFloat ?? 0) > 0)
        _DetailRowData('Opening float', money(detail.openingFloat)),
      if ((detail.refundTotal ?? 0) > 0)
        _DetailRowData(
          'Refunds',
          '- ${money(detail.refundTotal)}',
          danger: true,
        ),
      if ((detail.expenseTotal ?? 0) > 0)
        _DetailRowData(
          'Petty expenses',
          '- ${money(detail.expenseTotal)}',
          danger: true,
        ),
    ];
    return _DetailCard(
      title: 'DAY BREAKDOWN',
      trailing: sales == null
          ? null
          : '$sales transaction${sales == 1 ? '' : 's'}',
      children: [for (final row in rows) _KeyValueRow(data: row)],
    );
  }
}

class _VarianceBadge extends StatelessWidget {
  const _VarianceBadge({required this.variance});

  final num? variance;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final value = variance;
    if (value == null) return const SizedBox.shrink();
    final rounded = value.round();
    final Color color;
    final String label;
    if (rounded == 0) {
      color = colors.primary;
      label = 'Balanced';
    } else if (rounded > 0) {
      color = colors.warning;
      label = '+${money(rounded)} over';
    } else {
      color = colors.danger;
      label = '${money(rounded.abs())} short';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          fontFeatures: JadeTheme.tabularFigures,
        ),
      ),
    );
  }
}

class _TenderRow extends StatelessWidget {
  const _TenderRow({
    required this.label,
    required this.expected,
    required this.counted,
    required this.countedLabel,
    required this.variance,
    this.note,
  });

  final String label;
  final num? expected;
  final num? counted;
  final String countedLabel;
  final num? variance;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final sub = [
      if (expected != null) 'Expected ${money(expected)}',
      if (counted != null) '$countedLabel ${money(counted)}',
    ].join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (sub.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  sub,
                  style: TextStyle(
                    color: colors.muted,
                    fontSize: 12,
                    fontFeatures: JadeTheme.tabularFigures,
                  ),
                ),
              ],
              if (note != null && note!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  note!,
                  style: TextStyle(color: colors.muted, fontSize: 11.5),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: _VarianceBadge(variance: variance),
        ),
      ],
    );
  }
}

class _UnreconciledTerminal extends StatelessWidget {
  const _UnreconciledTerminal();

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Card terminal',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                'No terminal settlement was recorded at close.',
                style: TextStyle(color: colors.muted, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: colors.warning.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            'Unverified',
            style: TextStyle(
              color: colors.warning,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}

class _EodReconciliation extends StatelessWidget {
  const _EodReconciliation({required this.detail});

  final EodDetail detail;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final card = detail.cardTotal ?? 0;
    final terminalShown = detail.terminalConfirmed != null;
    final notes = detail.varianceNotes;
    final showNotes =
        notes != null &&
        notes.isNotEmpty &&
        !(detail.autoClosed && notes.toLowerCase().startsWith('auto-closed'));
    return _DetailCard(
      title: 'RECONCILIATION',
      children: [
        _TenderRow(
          label: 'Cash drawer',
          expected: detail.expectedCash,
          counted: detail.physicalCashCount,
          countedLabel: 'Counted',
          variance: detail.cashVariance,
        ),
        const SizedBox(height: 10),
        _TenderRow(
          label: 'MoMo wallet',
          expected: detail.expectedMomo,
          counted: detail.momoConfirmed,
          countedLabel: 'Confirmed',
          variance: detail.momoVariance,
        ),
        if (terminalShown || card > 0) ...[
          const SizedBox(height: 10),
          if (terminalShown)
            _TenderRow(
              label: 'Card terminal',
              expected: detail.cardTotal,
              counted: detail.terminalConfirmed,
              countedLabel: 'Settled',
              variance: detail.terminalVariance,
              note: detail.terminalReportRef == null
                  ? null
                  : 'Ref ${detail.terminalReportRef}',
            )
          else
            const _UnreconciledTerminal(),
        ],
        if (showNotes) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'VARIANCE NOTES',
                  style: TextStyle(
                    color: colors.muted,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 4),
                Text(notes, style: const TextStyle(fontSize: 13, height: 1.4)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _AuditLine extends StatelessWidget {
  const _AuditLine({required this.label, this.by, this.at, this.fallback = ''});

  final String label;
  final StaffRef? by;
  final String? at;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final name = by?.fullName ?? (fallback.isNotEmpty ? fallback : 'System');
    final meta = [
      if (by != null && by!.roleLabel.isNotEmpty) by!.roleLabel,
      if (at != null) dateTimeLabel(at),
    ].join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: TextStyle(
              color: colors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (meta.isNotEmpty)
                Text(meta, style: TextStyle(color: colors.muted, fontSize: 12)),
            ],
          ),
        ),
      ],
    );
  }
}

class _EodAuditTrail extends StatelessWidget {
  const _EodAuditTrail({required this.detail, this.submittedAt});

  final EodDetail detail;
  final String? submittedAt;

  @override
  Widget build(BuildContext context) {
    final lines = <Widget>[];
    void add(String label, StaffRef? by, String? at, {String fallback = ''}) {
      if (by == null && at == null && fallback.isEmpty) return;
      if (lines.isNotEmpty) lines.add(const SizedBox(height: 9));
      lines.add(_AuditLine(label: label, by: by, at: at, fallback: fallback));
    }

    add('OPENED', detail.initiatedBy, submittedAt);
    if (detail.autoClosed) {
      add('CLOSED', null, detail.closedAt, fallback: 'Auto-closed by system');
    } else {
      add('CLOSED', detail.closedBy, detail.closedAt);
    }
    if (detail.approvedBy != null || detail.approvedAt != null) {
      add('APPROVED', detail.approvedBy, detail.approvedAt);
    }
    if (detail.rejectedBy != null || detail.rejectedAt != null) {
      add('REJECTED', detail.rejectedBy, detail.rejectedAt);
    }
    if (lines.isEmpty) return const SizedBox.shrink();
    return _DetailCard(title: 'AUDIT TRAIL', children: lines);
  }
}

class _ShiftTile extends StatelessWidget {
  const _ShiftTile({required this.shift});

  final StaffShift shift;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final name = shift.staff?.fullName ?? 'Staff';
    final role = shift.staff?.roleLabel ?? '';
    final sales = shift.saleCount?.round();
    final meta = [
      if (role.isNotEmpty) role,
      if (sales != null) '$sales sale${sales == 1 ? '' : 's'}',
      if (shift.autoClosed) 'auto-closed',
      if (shift.approvedBy != null) 'approved by ${shift.approvedBy!.fullName}',
    ].join(' · ');
    final notes = shift.varianceNotes;
    final showNotes =
        notes != null &&
        notes.isNotEmpty &&
        !(shift.autoClosed && notes.toLowerCase().startsWith('auto-closed'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (shift.status != null) ...[
              const SizedBox(width: 8),
              StatusChip(status: shift.status, compact: true),
            ],
          ],
        ),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(meta, style: TextStyle(color: colors.muted, fontSize: 12)),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              money(shift.systemTotal),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                fontFeatures: JadeTheme.tabularFigures,
              ),
            ),
            if (shift.physicalCashCount != null)
              Text(
                'Cash counted ${money(shift.physicalCashCount)}',
                style: TextStyle(
                  color: colors.muted,
                  fontSize: 12,
                  fontFeatures: JadeTheme.tabularFigures,
                ),
              ),
            if (shift.cashVariance != null)
              _VarianceBadge(variance: shift.cashVariance),
          ],
        ),
        if (showNotes) ...[
          const SizedBox(height: 5),
          Text(
            notes,
            style: TextStyle(color: colors.muted, fontSize: 12, height: 1.35),
          ),
        ],
      ],
    );
  }
}

class _StaffShiftsCard extends StatelessWidget {
  const _StaffShiftsCard({
    required this.businessDate,
    required this.shifts,
    required this.loading,
  });

  final String? businessDate;
  final List<StaffShift> shifts;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final datePart = businessDate == null
        ? ''
        : ' · ${shortDayLabel(businessDate)}';
    return _DetailCard(
      title: 'STAFF SHIFTS$datePart',
      trailing: loading ? null : '${shifts.length}',
      children: [
        if (loading)
          const Row(
            children: [
              SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Loading per-staff counts…',
                  style: TextStyle(fontSize: 13),
                ),
              ),
            ],
          )
        else
          for (var i = 0; i < shifts.length; i++) ...[
            if (i > 0) const Divider(height: 20),
            _ShiftTile(shift: shifts[i]),
          ],
      ],
    );
  }
}

class _RejectReasonSheet extends StatefulWidget {
  const _RejectReasonSheet({required this.item});
  final ApprovalItem item;

  @override
  State<_RejectReasonSheet> createState() => _RejectReasonSheetState();
}

class _RejectReasonSheetState extends State<_RejectReasonSheet> {
  static const _quickReasons = [
    'Count mismatch',
    'Missing documentation',
    'Incorrect amount',
    'Needs manager review',
  ];

  final _form = GlobalKey<FormState>();
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_form.currentState?.validate() ?? false)) return;
    Navigator.pop(context, _controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    JadeIconBox(
                      Icons.rate_review_outlined,
                      size: 40,
                      color: colors.warning,
                      background: colors.warning.withValues(alpha: 0.12),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Reject ${widget.item.kind.label}',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(
                            widget.item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: colors.muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in _quickReasons)
                      ActionChip(
                        label: Text(preset),
                        onPressed: () {
                          _controller.text = preset;
                          _controller.selection = TextSelection.fromPosition(
                            TextPosition(offset: preset.length),
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _controller,
                  maxLines: 3,
                  textInputAction: TextInputAction.done,
                  textCapitalization: TextCapitalization.sentences,
                  scrollPadding: const EdgeInsets.only(bottom: 120),
                  onFieldSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(
                    labelText: 'Reason for rejection',
                    hintText: 'Explain what needs to change…',
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.length < 3) {
                      return 'Enter at least 3 characters so the team knows what to fix.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 18),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.danger,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  ),
                  onPressed: _submit,
                  child: const Text('Confirm rejection'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QueueSummary extends StatelessWidget {
  const _QueueSummary({required this.items});

  final List<ApprovalItem> items;

  @override
  Widget build(BuildContext context) {
    final categories = items.map((item) => item.kind).toSet().length;
    final totalPesewas = items.fold<num>(
      0,
      (sum, item) => sum + (item.amountPesewas ?? 0),
    );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: JadeTheme.executiveGradient,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Container(
            height: 48,
            width: 48,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(15),
            ),
            alignment: Alignment.center,
            child: Text(
              '${items.length}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22.5,
                fontWeight: FontWeight.w800,
                fontFeatures: JadeTheme.tabularFigures,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Ready for your review',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Across $categories categor${categories == 1 ? 'y' : 'ies'}${totalPesewas > 0 ? ' · ${compactMoney(totalPesewas)} total' : ''}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.74),
                    fontSize: 13,
                    fontFeatures: JadeTheme.tabularFigures,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.filter_list_rounded, color: JadeTheme.goldSoft),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onSelected(),
    );
  }
}

class _ApprovalCard extends StatelessWidget {
  const _ApprovalCard({
    required this.item,
    required this.canApprove,
    required this.onDecide,
  });

  final ApprovalItem item;
  final bool canApprove;
  final VoidCallback onDecide;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Card(
      child: InkWell(
        onTap: onDecide,
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  JadeIconBox(item.kind.icon, size: 38),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      item.kind.label.toUpperCase(),
                      style: TextStyle(
                        color: colors.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.85,
                      ),
                    ),
                  ),
                  if (!canApprove) ...[
                    Text(
                      'VIEW ONLY',
                      style: TextStyle(
                        color: colors.muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  StatusChip(status: item.status ?? 'pending', compact: true),
                ],
              ),
              const SizedBox(height: 15),
              Text(
                item.title.isEmpty ? item.kind.label : item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
              if (item.subtitle.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  item.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.muted,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 15),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dateTimeLabel(item.createdAt),
                          style: TextStyle(color: colors.muted, fontSize: 12),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          money(item.amountPesewas),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            fontFeatures: JadeTheme.tabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      Text(
                        canApprove ? 'Review' : 'Inspect',
                        style: TextStyle(
                          color: colors.primary,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Icon(
                        Icons.arrow_forward_rounded,
                        color: colors.primary,
                        size: 16,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OlderQueuePrompt extends StatelessWidget {
  const _OlderQueuePrompt({required this.loading, required this.onLoadMore});

  final bool loading;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        children: [
          const JadeIconBox(Icons.history_rounded, size: 60),
          const SizedBox(height: 18),
          Text(
            'Older records may still need review',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            'The newest page had no open items, but some queues have older pages on the server.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.muted, height: 1.5),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: loading ? null : onLoadMore,
            icon: loading
                ? const SizedBox(
                    height: 16,
                    width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.expand_more_rounded, size: 18),
            label: Text(
              loading ? 'Checking older records…' : 'Load older approvals',
            ),
          ),
        ],
      ),
    );
  }
}

class _AllClear extends StatelessWidget {
  const _AllClear({required this.onRefresh});

  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 42),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        children: [
          const JadeIconBox(Icons.verified_outlined, size: 68),
          const SizedBox(height: 20),
          Text(
            'A clear desk. A good day.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'End of day, refunds, expenses, purchase orders, payments and transfers are all clear.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.muted, height: 1.5),
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Check again'),
          ),
        ],
      ),
    );
  }
}

class _FilteredEmpty extends StatelessWidget {
  const _FilteredEmpty({required this.label, required this.onClear});

  final String label;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          children: [
            const JadeIconBox(Icons.filter_alt_off_outlined, size: 52),
            const SizedBox(height: 14),
            Text('No $label requests in this view.'),
            const SizedBox(height: 10),
            TextButton(
              onPressed: onClear,
              child: const Text('Show all queues'),
            ),
          ],
        ),
      ),
    );
  }
}
