import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/privacy_shield.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'core/ui.dart';
import 'features/onboarding/launch_flow.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final session = SessionController();
  await session.bootstrap();
  runApp(JadeXpressApp(session: session));
}

class JadeXpressApp extends StatelessWidget {
  const JadeXpressApp({super.key, required this.session});

  final SessionController session;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) => MaterialApp(
        title: 'JadeXpress Manager',
        debugShowCheckedModeBanner: false,
        theme: JadeTheme.light(),
        darkTheme: JadeTheme.dark(),
        themeMode: session.themeMode,
        builder: (context, child) {
          final brightness = Theme.of(context).brightness;
          final isDark = brightness == Brightness.dark;
          final overlay = SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: isDark
                ? Brightness.light
                : Brightness.dark,
            statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarDividerColor: Colors.transparent,
            systemNavigationBarIconBrightness: isDark
                ? Brightness.light
                : Brightness.dark,
            systemNavigationBarContrastEnforced: false,
          );
          // Honour the phone's text-size setting, but inside a window the dense
          // ledger rows can survive. Flutter's default ignores the clamp the
          // other way round — a 2x/3x setting shreds every card on this app.
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              textScaler: media.textScaler.clamp(
                minScaleFactor: 1.0,
                maxScaleFactor: JadeTheme.maxTextScale,
              ),
            ),
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: overlay,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () {
                  final focus = FocusManager.instance.primaryFocus;
                  if (focus != null && focus.hasFocus) {
                    focus.unfocus();
                  }
                },
                child: PrivacyShield(child: child ?? const SizedBox.shrink()),
              ),
            ),
          );
        },
        home: session.isReady
            ? LaunchGate(session: session)
            : Scaffold(
                body: Container(
                  decoration: const BoxDecoration(
                    gradient: JadeTheme.heroGradient,
                  ),
                  child: const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BrandLockup(onDark: true, markSize: 56),
                        SizedBox(height: 30),
                        SizedBox(
                          height: 26,
                          width: 26,
                          child: CircularProgressIndicator(
                            color: JadeTheme.goldSoft,
                            strokeWidth: 2.4,
                          ),
                        ),
                        SizedBox(height: 16),
                        Text(
                          'Preparing your workspace…',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
