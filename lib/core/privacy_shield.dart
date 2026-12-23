import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'ui.dart';

/// Covers the app with the brand screen whenever it leaves the foreground.
///
/// The OS snapshots the last frame for the app switcher; without this, the
/// day's revenue, payables and staff details are readable by anyone glancing
/// at the phone's recents. The cover is painted on `inactive` (before the
/// snapshot) and lifted on `resumed`.
class PrivacyShield extends StatefulWidget {
  const PrivacyShield({super.key, required this.child});

  final Widget child;

  @override
  State<PrivacyShield> createState() => _PrivacyShieldState();
}

class _PrivacyShieldState extends State<PrivacyShield>
    with WidgetsBindingObserver {
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final cover = state != AppLifecycleState.resumed;
    if (cover != _covered) setState(() => _covered = cover);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_covered)
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: JadeTheme.heroGradient),
              child: Center(child: BrandLockup(onDark: true, markSize: 56)),
            ),
          ),
      ],
    );
  }
}
