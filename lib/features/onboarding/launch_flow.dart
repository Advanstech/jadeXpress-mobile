import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import 'hero_stage.dart';
import '../auth/login_page.dart';
import '../shell/home_shell.dart';

class LaunchGate extends StatefulWidget {
  const LaunchGate({super.key, required this.session});

  final SessionController session;

  @override
  State<LaunchGate> createState() => _LaunchGateState();
}

class _LaunchGateState extends State<LaunchGate> {
  static const _seenKey = 'jx_onboarding_seen_v1';
  final _storage = const FlutterSecureStorage();
  final _pages = PageController();
  int _step = 0;
  bool _ready = false;
  bool _seen = false;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 1200), () async {
      final seen = await _storage.read(key: _seenKey) == 'yes';
      if (!mounted) return;
      setState(() {
        _ready = true;
        _seen = seen;
      });
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _complete() async {
    await _storage.write(key: _seenKey, value: 'yes');
    if (mounted) setState(() => _seen = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SplashScreen();
    if (!_seen) {
      return OnboardingView(
        controller: _pages,
        step: _step,
        onChanged: (value) => setState(() => _step = value),
        onComplete: _complete,
      );
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 400),
      child: widget.session.isSignedIn
          ? HomeShell(key: const ValueKey('workspace'), session: widget.session)
          : LoginPage(key: const ValueKey('login'), session: widget.session),
    );
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    // 320dp Sonys get 30, a 430dp Samsung gets 39.6 — the lockup holds the
    // same optical weight on every board instead of looking lost on a big one.
    final titleSize = (width * 0.092).clamp(30.0, 40.0);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: JadeTheme.heroGradient),
        child: Stack(
          children: [
            Positioned(
              right: -110,
              top: -80,
              child: _Glow(
                size: 320,
                color: JadeTheme.gold.withValues(alpha: 0.10),
              ),
            ),
            Positioned(
              left: -110,
              bottom: -70,
              child: _Glow(
                size: 280,
                color: Colors.white.withValues(alpha: 0.06),
              ),
            ),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BrandMark(size: 76, onDark: true),
                  const SizedBox(height: 20),
                  Text(
                    'JadeXpress',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: titleSize,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.9,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'ENTERPRISE IN YOUR PALM',
                    style: TextStyle(
                      color: JadeTheme.goldSoft,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2.0,
                    ),
                  ),
                  const SizedBox(height: 36),
                  const SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      color: JadeTheme.goldSoft,
                      strokeWidth: 2.4,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              // Clears the Android gesture bar and the iPhone home indicator.
              bottom: 26 + bottomInset,
              left: 20,
              right: 20,
              child: Text(
                'Vitamins · Supplements · Beauty & care',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}

class OnboardingView extends StatelessWidget {
  const OnboardingView({
    super.key,
    required this.controller,
    required this.step,
    required this.onChanged,
    required this.onComplete,
  });

  final PageController controller;
  final int step;
  final ValueChanged<int> onChanged;
  final VoidCallback onComplete;

  static const _items = [
    (
      'Know the business\nwithout being in the shop.',
      'Revenue, baskets and stock signals from every branch, refreshed from the same live ledger your POS uses.',
      'LIVE BRANCH INTELLIGENCE',
    ),
    (
      'Protect every unit,\nevery cedi, every decision.',
      'Low-stock warnings, expiry risk, supplier commitments and approvals keep your team accountable.',
      'PHARMACEUTICAL-GRADE CONTROL',
    ),
    (
      'See what needs you,\nright when it happens.',
      'Payments, approvals and daily close in one calm workspace. Pull to refresh anytime you need the latest.',
      'YOUR DAILY COMMAND CENTRE',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: JadeTheme.heroGradient),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
            child: Column(
              children: [
                Row(
                  children: [
                    // A 320dp board at 1.3x leaves no slack: the lockup gives
                    // up a hair of size rather than pushing Skip off the edge.
                    const Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: BrandLockup(onDark: true, markSize: 40),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        onComplete();
                      },
                      child: const Text(
                        'Skip',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: PageView.builder(
                    controller: controller,
                    itemCount: _items.length,
                    onPageChanged: onChanged,
                    itemBuilder: (context, index) {
                      final item = _items[index];
                      return LayoutBuilder(
                        builder: (context, constraints) {
                          final compact = constraints.maxHeight < 460;
                          return SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                // The page can be measured at zero height
                                // transiently (first frame, keyboard) — never
                                // let the subtraction go negative.
                                minHeight: (constraints.maxHeight - 24).clamp(
                                  0.0,
                                  double.infinity,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  HeroStage(index: index, compact: compact),
                                  SizedBox(height: compact ? 14 : 22),
                                  // 440 caps the line length on a tablet; on a
                                  // phone it is simply the page width.
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 440,
                                    ),
                                    child: Column(
                                      children: [
                                        Text(
                                          item.$2,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: JadeTheme.goldSoft,
                                            fontSize: 13,
                                            height: 1.45,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.1,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          item.$1,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: compact ? 28 : 32,
                                            height: 1.16,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.5,
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        Text(
                                          item.$3,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                              alpha: 0.78,
                                            ),
                                            fontSize: 16,
                                            height: 1.5,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: 1.3,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(
                          _items.length,
                          (index) => AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            width: step == index ? 28 : 8,
                            height: 8,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: step == index
                                  ? JadeTheme.goldSoft
                                  : Colors.white30,
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          if (step == _items.length - 1) {
                            onComplete();
                          } else {
                            controller.nextPage(
                              duration: const Duration(milliseconds: 400),
                              curve: Curves.easeOutCubic,
                            );
                          }
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: JadeTheme.goldSoft,
                          foregroundColor: JadeTheme.jadeDeep,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // Wraps to two lines at 1.3x on a 320dp board
                            // instead of truncating the action.
                            Flexible(
                              child: Text(
                                step == _items.length - 1
                                    ? 'Enter your workspace'
                                    : 'Continue',
                                textAlign: TextAlign.center,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(Icons.arrow_forward_rounded, size: 20),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
