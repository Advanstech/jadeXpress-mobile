import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/product_images.dart' show Json;
import '../../core/theme.dart';
import '../../core/ui.dart';

// `Json` is declared once, in core/product_images.dart; re-exported here so the
// purchasing sheets only need to import the kit.
export '../../core/product_images.dart' show Json;

/// Clamp every management bottom sheet to the same height and padding so the
/// drill-downs feel like one family.
class SheetScaffold extends StatelessWidget {
  const SheetScaffold({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.icon,
    required this.children,
    this.leading,
    this.trailing,
    this.maxHeightFactor = 0.88,
  });

  final String eyebrow;
  final String title;
  final IconData icon;
  final List<Widget> children;
  final Widget? leading;
  final Widget? trailing;
  final double maxHeightFactor;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    final size = MediaQuery.sizeOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // `showModalBottomSheet` does not avoid the soft keyboard on its own: lift
    // the sheet above it and cap the height to the space that is actually
    // visible. Dragging the sheet also drops focus so the keyboard can leave.
    final available = math.max(0.0, size.height - keyboard);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: available * maxHeightFactor),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    leading ?? JadeIconBox(icon, size: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        eyebrow,
                        style: TextStyle(
                          color: colors.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                    ?trailing,
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(title, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 14),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DetailRow extends StatelessWidget {
  const DetailRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: TextStyle(color: colors.muted, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w700, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: colors.muted,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class HeroStat extends StatelessWidget {
  const HeroStat({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.surfaceAlt,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 16, color: colors.muted),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  color: colors.primaryStrong,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  fontFeatures: JadeTheme.tabularFigures,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(color: colors.muted, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

/// The quiet footnote shown when a section has nothing to list.
class EmptyHint extends StatelessWidget {
  const EmptyHint(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        message,
        style: TextStyle(color: context.jadeColors.muted, fontSize: 14),
      ),
    );
  }
}

List<Json> jsonList(dynamic raw) => raw is List
    ? raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
    : const <Json>[];

/// Rows in list endpoints are usually wrapped (`{data: [...]}`) or bare.
List<Json> rowsFrom(dynamic raw) {
  if (raw is List) return jsonList(raw);
  if (raw is Map) {
    for (final key in const ['data', 'items', 'rows', 'results']) {
      if (raw[key] is List) return jsonList(raw[key]);
    }
  }
  return const <Json>[];
}

Widget sheetActions(
  BuildContext context, {
  VoidCallback? onEdit,
  VoidCallback? onDelete,
  String deleteLabel = 'Delete',
}) {
  if (onEdit == null && onDelete == null) return const SizedBox.shrink();
  final colors = context.jadeColors;
  return Padding(
    padding: const EdgeInsets.only(top: 18),
    child: Row(
      children: [
        if (onEdit != null)
          Expanded(
            child: FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                onEdit();
              },
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit record'),
            ),
          ),
        if (onEdit != null && onDelete != null) const SizedBox(width: 10),
        if (onDelete != null)
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                onDelete();
              },
              icon: Icon(Icons.delete_outline, size: 18, color: colors.danger),
              label: Text(deleteLabel, style: TextStyle(color: colors.danger)),
            ),
          ),
      ],
    ),
  );
}
