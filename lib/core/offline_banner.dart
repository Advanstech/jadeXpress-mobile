import 'package:material_ui/material_ui.dart';

import 'api_client.dart';
import 'theme.dart';

/// Amber strip shown while the API is unreachable. The shell pins one above
/// its tabs; pushed pages and drill-down sheets add their own so cached rows
/// and refused decisions never look live when the connection is down.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({
    super.key,
    required this.api,
    this.message =
        'Offline — decisions need a connection. Saved screens stay readable.',
    this.margin = EdgeInsets.zero,
    this.compact = false,
  });

  final ApiClient api;
  final String message;
  final EdgeInsetsGeometry margin;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.jadeColors;
    return ValueListenableBuilder<bool>(
      valueListenable: api.offline,
      builder: (context, offlineMode, _) {
        if (!offlineMode) return const SizedBox.shrink();
        final stamp = api.lastCacheReadAt;
        final text = stamp == null
            ? message
            : '$message Figures saved as of '
                  '${stamp.toLocal().hour.toString().padLeft(2, '0')}:'
                  '${stamp.toLocal().minute.toString().padLeft(2, '0')}.';
        return Padding(
          padding: margin,
          child: Material(
            color: colors.attentionSurface,
            borderRadius: BorderRadius.circular(compact ? 14 : 0),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 12 : 16,
                vertical: compact ? 7 : 8,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.wifi_off_rounded,
                    size: compact ? 16 : 18,
                    color: JadeTheme.warning,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: compact ? 12 : 12.5,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
