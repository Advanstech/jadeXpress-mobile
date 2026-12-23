import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/money_text.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'report_export.dart';

/// Reporting endpoints always need a bounded window, so every report page
/// offers the same four presets (plus Custom) and never "All time".
const reportingPresets = [
  JadePeriodPreset.today,
  JadePeriodPreset.last7,
  JadePeriodPreset.last30,
  JadePeriodPreset.thisMonth,
];

/// Falls back to the last 7 days when a custom/all range leaves no bounds.
JadeDateRange reportRange(JadeDateRange range) => range.from == null
    ? JadeDateRange.forPreset(JadePeriodPreset.last7)
    : range;

/// Picks the period a report page opens on: an explicit range handed over by
/// the Report centre wins, otherwise the requested preset.
JadeDateRange reportInitialRange(
  JadeDateRange? range, {
  JadePeriodPreset fallback = JadePeriodPreset.last7,
}) => range != null && range.from != null
    ? range
    : JadeDateRange.forPreset(fallback);

/// Human scope label shared by every report hero, export and filename.
String reportScopeLabel(SessionController session, bool allBranches) =>
    allBranches
    ? 'All branches combined'
    : (session.activeStoreName ?? 'Active branch');

/// Branch / all-branches switch. Mirrors the API: only owner/root/super_admin
/// can read across branches, and it disappears for single-branch setups.
class ReportScopeToggle extends StatelessWidget {
  const ReportScopeToggle({
    super.key,
    required this.session,
    required this.allBranches,
    required this.onChanged,
    this.enabled = true,
  });

  final SessionController session;
  final bool allBranches;
  final ValueChanged<bool> onChanged;

  /// False on reports that can only be read for the active branch (stock
  /// movement and end-of-day are branch-only endpoints).
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final canMultiBranch =
        enabled &&
        (session.staff?.canSwitchBranches ?? false) &&
        session.branches.length > 1;
    if (!canMultiBranch) return const SizedBox.shrink();
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(
            value: false,
            icon: const Icon(Icons.storefront_outlined, size: 17),
            label: Text(
              session.activeStoreName ?? 'Branch',
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const ButtonSegment(
            value: true,
            icon: Icon(Icons.hub_outlined, size: 17),
            label: Text('All branches'),
          ),
        ],
        selected: {allBranches},
        onSelectionChanged: (value) => onChanged(value.first),
      ),
    );
  }
}

class ReportHeroStat {
  const ReportHeroStat({
    required this.label,
    this.value = '',
    this.amountPesewas,
    this.tone = ReportTone.neutral,
  });

  final String label;
  final String value;
  final num? amountPesewas;
  final ReportTone tone;
}

/// Branded headline card used at the top of every report: gradient background,
/// one hero figure, supporting stats and the export trigger.
class ReportHero extends StatelessWidget {
  const ReportHero({
    super.key,
    required this.eyebrow,
    this.amountPesewas,
    this.value,
    this.valueTone = ReportTone.neutral,
    this.caption,
    this.stats = const [],
    this.onExport,
    this.exportLabel = 'Export & share',
  });

  final String eyebrow;
  final num? amountPesewas;
  final String? value;
  final ReportTone valueTone;
  final String? caption;
  final List<ReportHeroStat> stats;
  final VoidCallback? onExport;
  final String exportLabel;

  Color _toneColor(ReportTone tone, {required bool onDark}) => switch (tone) {
    ReportTone.neutral => Colors.white,
    ReportTone.positive => onDark ? const Color(0xFF8FF0C8) : JadeTheme.jade,
    ReportTone.warning => onDark ? const Color(0xFFFFD58A) : JadeTheme.warning,
    ReportTone.danger => onDark ? const Color(0xFFFFB1B1) : JadeTheme.danger,
    ReportTone.gold => onDark ? JadeTheme.goldSoft : JadeTheme.gold,
  };

  @override
  Widget build(BuildContext context) {
    final heroColor = _toneColor(valueTone, onDark: true);
    final heroStyle = TextStyle(
      color: heroColor,
      fontSize: 34,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.8,
      fontFeatures: JadeTheme.tabularFigures,
    );
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: JadeTheme.executiveGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: JadeTheme.jadeDeep.withValues(alpha: 0.18),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            eyebrow.toUpperCase(),
            style: const TextStyle(
              color: JadeTheme.goldSoft,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 6),
          if (amountPesewas != null)
            MoneyText(amountPesewas, style: heroStyle)
          else
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value ?? '—', style: heroStyle),
            ),
          if (caption != null && caption!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              caption!,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.72),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ],
          if (stats.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < stats.length; i++) ...[
                  if (i > 0)
                    Container(
                      width: 1,
                      height: 36,
                      margin: const EdgeInsets.only(right: 12),
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  Expanded(
                    child: _HeroStatBlock(
                      stat: stats[i],
                      valueColor: _toneColor(stats[i].tone, onDark: true),
                    ),
                  ),
                ],
              ],
            ),
          ],
          if (onExport != null) ...[
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: JadeTheme.minTapTarget,
              child: OutlinedButton.icon(
                onPressed: onExport,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: Text(
                  exportLabel,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HeroStatBlock extends StatelessWidget {
  const _HeroStatBlock({required this.stat, required this.valueColor});

  final ReportHeroStat stat;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: valueColor,
      fontSize: 15.5,
      fontWeight: FontWeight.w800,
      fontFeatures: JadeTheme.tabularFigures,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          stat.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.65),
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        if (stat.amountPesewas != null)
          MoneyText(stat.amountPesewas, style: style)
        else
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(stat.value, style: style),
          ),
      ],
    );
  }
}

/// Compact metric cell for [JadeMetricRow].
class ReportMetric extends StatelessWidget {
  const ReportMetric({
    super.key,
    required this.label,
    this.amountPesewas,
    this.value,
    this.tone = ReportTone.neutral,
    this.caption,
  });

  final String label;
  final num? amountPesewas;
  final String? value;
  final ReportTone tone;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final valueColor = switch (tone) {
      ReportTone.neutral => colors.text,
      ReportTone.positive => colors.primaryStrong,
      ReportTone.warning => colors.warning,
      ReportTone.danger => colors.danger,
      ReportTone.gold => JadeTheme.gold,
    };
    final style = TextStyle(
      color: valueColor,
      fontSize: 16,
      fontWeight: FontWeight.w800,
      fontFeatures: JadeTheme.tabularFigures,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.muted,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 4),
        if (amountPesewas != null)
          MoneyText(amountPesewas, style: style)
        else
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value ?? '—', style: style),
          ),
        if (caption != null && caption!.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            caption!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: colors.muted),
          ),
        ],
      ],
    );
  }
}

/// One-line explanation card used for derived figures (ABC classes, scopes).
class ReportNoteCard extends StatelessWidget {
  const ReportNoteCard({super.key, required this.text, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon ?? Icons.info_outline_rounded,
            size: 18,
            color: colors.muted,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                color: colors.muted,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small tinted format strip telling the user every report exports as a
/// colour-coded Excel workbook.
class ReportExportHint extends StatelessWidget {
  const ReportExportHint({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.attentionSurface.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colors.attentionBorder.withValues(alpha: 0.7),
        ),
      ),
      child: Row(
        children: [
          const JadeIconBox(
            Icons.table_view_rounded,
            size: 38,
            color: JadeTheme.jadeDeep,
            background: JadeTheme.goldSoft,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Every report exports as a colour-coded Excel workbook (.xlsx), '
              'CSV or a shareable summary.',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: colors.text,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Quiet card used when a report section has no rows yet.
class ReportEmptyCard extends StatelessWidget {
  const ReportEmptyCard({super.key, required this.text, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon ?? Icons.inbox_outlined, size: 20, color: colors.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text, style: TextStyle(color: colors.muted)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the branded export sheet for a report. [buildDocument] runs when the
/// user picks a format so the document always reflects the latest figures on
/// screen. [context] must belong to the screen that owns the sheet so SnackBars
/// land on the right Scaffold after it closes.
Future<void> showReportExportSheet(
  BuildContext context, {
  required ReportDocument Function() buildDocument,
  String? shareText,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    builder: (sheetContext) => _ExportSheet(
      hostContext: context,
      buildDocument: buildDocument,
      shareText: shareText,
    ),
  );
}

class _ExportSheet extends StatefulWidget {
  const _ExportSheet({
    required this.hostContext,
    required this.buildDocument,
    this.shareText,
  });

  final BuildContext hostContext;
  final ReportDocument Function() buildDocument;
  final String? shareText;

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  ReportDocument? _doc;
  String? _buildError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    try {
      _doc = widget.buildDocument();
    } catch (_) {
      _buildError = 'The report could not be prepared. Refresh and try again.';
    }
  }

  void _toast(String message) {
    if (!widget.hostContext.mounted) return;
    ScaffoldMessenger.of(widget.hostContext)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _export(
    BuildContext originContext,
    ReportDocument doc,
    ReportExportFormat format,
  ) async {
    if (_busy) return;
    final box = originContext.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    HapticFeedback.selectionClick();
    setState(() => _busy = true);
    Navigator.of(context).pop();
    try {
      final result = await ReportExporter.share(
        doc,
        format: format,
        origin: origin,
        text: widget.shareText,
      );
      if (result.status == ShareResultStatus.success) {
        _toast('${format.label} shared');
      }
    } catch (_) {
      _toast('Could not open the share sheet. Please try again.');
    }
  }

  Future<void> _copySummary(ReportDocument doc) async {
    if (_busy) return;
    HapticFeedback.selectionClick();
    Navigator.of(context).pop();
    try {
      await ReportExporter.copySummary(doc);
      _toast('Report summary copied to clipboard');
    } catch (_) {
      _toast('Could not copy the summary. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final doc = _doc;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.line,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const JadeIconBox(
                    Icons.ios_share_rounded,
                    size: 44,
                    color: JadeTheme.jadeDeep,
                    background: JadeTheme.jadeSoft,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'EXPORT & SHARE',
                          style: TextStyle(
                            color: colors.primary,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          doc?.title ?? 'Report',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (_buildError != null)
                InlineError(
                  message: _buildError!,
                  title: 'Report unavailable',
                  onRetry: () {
                    try {
                      setState(() {
                        _doc = widget.buildDocument();
                        _buildError = null;
                      });
                    } catch (_) {
                      setState(
                        () => _buildError = 'The report could not be prepared. Refresh and try again.',
                      );
                    }
                  },
                )
              else if (doc != null) ...[
                _PreviewCard(doc: doc),
                const SizedBox(height: 16),
                _FormatTile(
                  icon: Icons.grid_on_rounded,
                  title: ReportExportFormat.xlsx.label,
                  detail: ReportExportFormat.xlsx.detail,
                  accent: JadeTheme.jade,
                  badge: 'RECOMMENDED',
                  onTap: (tileContext) =>
                      _export(tileContext, doc, ReportExportFormat.xlsx),
                ),
                const SizedBox(height: 10),
                _FormatTile(
                  icon: Icons.description_outlined,
                  title: ReportExportFormat.csv.label,
                  detail: ReportExportFormat.csv.detail,
                  accent: colors.muted,
                  onTap: (tileContext) =>
                      _export(tileContext, doc, ReportExportFormat.csv),
                ),
                const SizedBox(height: 10),
                _FormatTile(
                  icon: Icons.content_copy_rounded,
                  title: 'Copy text summary',
                  detail:
                      'Headline figures ready to paste into WhatsApp or email',
                  accent: JadeTheme.gold,
                  onTap: (_) => _copySummary(doc),
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 15,
                      color: colors.muted,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Files are built on this device and handed straight to '
                        'your phone’s share sheet — nothing is uploaded.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.muted,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.doc});

  final ReportDocument doc;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (doc.subtitle != null && doc.subtitle!.trim().isNotEmpty) ...[
            Text(
              doc.subtitle!,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: colors.text,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _PreviewChip(icon: Icons.event_rounded, label: doc.periodLabel),
              _PreviewChip(
                icon: Icons.storefront_rounded,
                label: doc.scopeLabel,
              ),
              _PreviewChip(
                icon: Icons.table_rows_rounded,
                label:
                    '${doc.tables.length} table${doc.tables.length == 1 ? '' : 's'}',
              ),
            ],
          ),
          if (doc.kpis.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final kpi in doc.kpis.take(4))
                  _KpiPill(label: kpi.label, value: kpi.cell.display),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PreviewChip extends StatelessWidget {
  const _PreviewChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: colors.muted),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: colors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiPill extends StatelessWidget {
  const _KpiPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: colors.muted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: colors.primaryStrong,
              fontFeatures: JadeTheme.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

class _FormatTile extends StatelessWidget {
  const _FormatTile({
    required this.icon,
    required this.title,
    required this.detail,
    required this.accent,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Color accent;
  final String? badge;
  final ValueChanged<BuildContext> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => onTap(context),
        child: Container(
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accent.withValues(alpha: 0.28)),
          ),
          child: Row(
            children: [
              Container(
                height: 44,
                width: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (badge != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: JadeTheme.jadeSoft,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: const Text(
                              'RECOMMENDED',
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.5,
                                color: JadeTheme.jadeDeep,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.muted,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.ios_share_rounded, size: 18, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}
