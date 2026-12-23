import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'ui.dart';

/// Covers the app with the brand screen whenever it leaves the foreground on
/// mobile devices.
///
/// Android and iOS snapshot the last frame for the app switcher; without this,
/// the day's revenue, payables and staff details are readable by anyone
/// glancing at the phone's recents. Web and desktop windows emit `inactive`
/// whenever DevTools or another window is focused, so the shield only covers
/// mobile targets.
class PrivacyShield extends StatefulWidget {
  const PrivacyShield({super.key, required this.child});

  final Widget child;

  static bool get enabledForCurrentPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  State<PrivacyShield> createState() => _PrivacyShieldState();
}

class _PrivacyShieldState extends State<PrivacyShield>
    with WidgetsBindingObserver {
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    if (PrivacyShield.enabledForCurrentPlatform) {
      WidgetsBinding.instance.addObserver(this);
    }
  }

  @override
  void dispose() {
    if (PrivacyShield.enabledForCurrentPlatform) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!PrivacyShield.enabledForCurrentPlatform) return;
    final cover = state != AppLifecycleState.resumed;
    if (cover != _covered) setState(() => _covered = cover);
  }

  @override
  Widget build(BuildContext context) {
    if (!PrivacyShield.enabledForCurrentPlatform) return widget.child;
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
