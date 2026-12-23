import 'package:flutter/services.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// JadeXpress' shared brand tokens, mirrored from the POS and storefront.
///
/// The interface intentionally uses gold as an accent rather than a second
/// primary colour: jade communicates trust and action, gold marks attention.
class JadeTheme {
  static const jade = Color(0xFF0E6B4F);
  static const jadeBright = Color(0xFF12855F);
  static const jadeDeep = Color(0xFF084C3A);
  static const jadeSoft = Color(0xFFE3F3EC);
  static const jadeWash = Color(0xFFF0F8F4);
  static const gold = Color(0xFFC9A24B);
  static const goldSoft = Color(0xFFF4E9CE);
  static const cream = Color(0xFFF7F3EA);
  static const charcoal = Color(0xFF1C1F1D);
  static const muted = Color(0xFF69736D);
  static const line = Color(0xFFDDE5DF);
  static const danger = Color(0xFFB83A3A);
  static const warning = Color(0xFF9A650D);

  // Kept as aliases for existing feature imports.
  static const seed = jade;
  static const accent = gold;
  static const surfaceTint = cream;

  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [jadeDeep, jade, jadeBright],
  );

  static const executiveGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF063A2C), jadeDeep, Color(0xFF117556)],
  );

  static const tabularFigures = [FontFeature.tabularFigures()];

  /// Minimum comfortable tap target. Apple asks for 44 and Material for 48;
  /// the owner reads this screen with a vision concern, so every interactive
  /// control now clears 52 and the whole ramp sits one step above the previous
  /// one (font, buttons, cards — see [_textTheme]).
  static const minTapTarget = 52.0;

  /// Ceiling for the OS text-size setting. Phones expose up to ~3x, which no
  /// dense ledger layout can survive; 1.3 is still a visible step for someone
  /// squinting at the screen and keeps every card on one line where it matters.
  static const maxTextScale = 1.3;

  /// Every route — drawer destinations, sheets pushed as pages, dialogs — uses
  /// one short fade-and-rise so a screen change reads as one surface settling
  /// rather than a hard cut. On Android the same transition scrubs with the
  /// system predictive-back gesture (see [JadePageTransitionsBuilder]).
  static const pageTransitions = PageTransitionsTheme(
    builders: {
      TargetPlatform.android: JadePageTransitionsBuilder(),
      // Apple platforms keep the native slide: it carries the edge-swipe-back
      // gesture, which a custom fade silently removes.
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: JadePageTransitionsBuilder(),
      TargetPlatform.linux: JadePageTransitionsBuilder(),
      TargetPlatform.fuchsia: JadePageTransitionsBuilder(),
    },
  );

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final colors = isDark ? JadeColors.dark : JadeColors.light;
    final scheme = isDark
        ? const ColorScheme.dark(
            primary: JadeColors.darkPrimary,
            onPrimary: JadeColors.darkOnPrimary,
            primaryContainer: JadeColors.darkPrimaryContainer,
            onPrimaryContainer: JadeColors.darkOnPrimaryContainer,
            secondary: gold,
            onSecondary: charcoal,
            secondaryContainer: Color(0xFF332B18),
            onSecondaryContainer: goldSoft,
            surface: JadeColors.darkSurface,
            onSurface: JadeColors.darkText,
            surfaceContainerLow: JadeColors.darkBackground,
            surfaceContainerHighest: JadeColors.darkSurfaceAlt,
            outline: JadeColors.darkLine,
            outlineVariant: JadeColors.darkLine,
            error: JadeColors.darkDanger,
            onError: Color(0xFF331010),
          )
        : const ColorScheme.light(
            primary: jade,
            onPrimary: Colors.white,
            primaryContainer: jadeSoft,
            onPrimaryContainer: jadeDeep,
            secondary: gold,
            onSecondary: charcoal,
            secondaryContainer: goldSoft,
            onSecondaryContainer: charcoal,
            surface: Colors.white,
            onSurface: charcoal,
            surfaceContainerLow: cream,
            surfaceContainerHighest: jadeSoft,
            outline: line,
            outlineVariant: line,
            error: danger,
            onError: Colors.white,
          );

    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    final text = _textTheme(base.textTheme, colors);

    return base.copyWith(
      textTheme: text,
      pageTransitionsTheme: pageTransitions,
      scaffoldBackgroundColor: colors.background,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: colors.background,
        foregroundColor: colors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 68,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        ),
        titleTextStyle: TextStyle(
          color: colors.text,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colors.line),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(60),
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: scheme.primary.withValues(alpha: 0.35),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(58),
          foregroundColor: colors.primaryStrong,
          side: BorderSide(color: colors.line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.primary,
          minimumSize: const Size(48, minTapTarget),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: colors.text,
          minimumSize: const Size(minTapTarget, minTapTarget),
          iconSize: 26,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceAlt,
        hintStyle: TextStyle(
          color: colors.muted,
          fontWeight: FontWeight.w400,
          fontSize: 17,
        ),
        labelStyle: TextStyle(color: colors.muted, fontSize: 16),
        floatingLabelStyle: TextStyle(
          color: colors.primary,
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
        errorMaxLines: 2,
        prefixIconColor: colors.muted,
        suffixIconColor: colors.muted,
        // 17 + 17 plus a ~22px line carries every field past the 56dp that
        // Material 3 calls comfortable, without a fixed height that would clip
        // scaled text.
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 19,
          vertical: 18,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: colors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: colors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: colors.primary, width: 1.7),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: colors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: colors.danger, width: 1.7),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        // 82 keeps the 27px icon and 13.5px label from touching the indicator
        // once someone runs the OS at 1.3x.
        height: 82,
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        indicatorColor: colors.primaryContainer,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? colors.primaryStrong
                : colors.muted,
            size: 27,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 13.5,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w800
                : FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? colors.primaryStrong
                : colors.muted,
          ),
        ),
      ),
      badgeTheme: const BadgeThemeData(
        backgroundColor: gold,
        textColor: charcoal,
        textStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.surface,
        selectedColor: colors.primaryContainer,
        checkmarkColor: colors.primaryStrong,
        side: BorderSide(color: colors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: colors.text,
        ),
        secondaryLabelStyle: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: colors.onPrimaryContainer,
        ),
        // Chips are the date-range and filter row on several screens, so they
        // get the same comfort as buttons instead of the old hairline.
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          selectedBackgroundColor: scheme.secondaryContainer,
          selectedForegroundColor: scheme.onSecondaryContainer,
          foregroundColor: colors.text,
          side: BorderSide(color: colors.line),
        ),
      ),
      dividerTheme: DividerThemeData(color: colors.line, thickness: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: colors.line,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: colors.primary),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        dismissDirection: DismissDirection.horizontal,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        backgroundColor: isDark ? const Color(0xFF21362C) : charcoal,
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: colors.primary,
        textColor: colors.text,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      ),
    );
  }

  static TextTheme _textTheme(TextTheme base, JadeColors colors) {
    return base
        .copyWith(
          displaySmall: TextStyle(
            fontSize: 38,
            height: 1.08,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.1,
            color: colors.text,
          ),
          headlineMedium: TextStyle(
            fontSize: 32,
            height: 1.15,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.75,
            color: colors.text,
          ),
          headlineSmall: TextStyle(
            fontSize: 27,
            height: 1.2,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.45,
            color: colors.text,
          ),
          titleLarge: TextStyle(
            fontSize: 21.5,
            height: 1.25,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: colors.text,
          ),
          titleMedium: TextStyle(
            fontSize: 18,
            height: 1.3,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.15,
            color: colors.text,
          ),
          titleSmall: TextStyle(
            fontSize: 16,
            height: 1.3,
            fontWeight: FontWeight.w700,
            color: colors.text,
          ),
          bodyLarge: const TextStyle(fontSize: 18, height: 1.5),
          bodyMedium: const TextStyle(fontSize: 16, height: 1.45),
          bodySmall: TextStyle(fontSize: 14, height: 1.45, color: colors.muted),
          labelLarge: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
          labelMedium: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
          labelSmall: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.55,
          ),
        )
        .apply(bodyColor: colors.text, displayColor: colors.text);
  }
}

/// The app's single route transition: a short fade with a small upward rise.
///
/// It replaces the platform defaults so a destination opened from the drawer,
/// a pushed sheet or a sign-in step all settle the same way instead of cutting.
/// On Android the gesture controller is wired into the system predictive-back
/// gesture, so dragging from the screen edge previews the previous route with
/// this same fade-and-rise; releasing commits the pop, pulling back cancels it.
class JadePageTransitionsBuilder extends PageTransitionsBuilder {
  const JadePageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 300);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 220);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final fade = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final rise = Tween<Offset>(
      begin: const Offset(0, 0.03),
      end: Offset.zero,
    ).animate(fade);
    return _AndroidBackGestureDetector(
      route: route,
      child: FadeTransition(
        opacity: fade,
        child: SlideTransition(position: rise, child: child),
      ),
    );
  }
}

/// Feeds the Android system predictive-back gesture into the route controller
/// so the jade transition scrubs with the finger instead of waiting for the
/// lift. Uses only the public [WidgetsBindingObserver] callbacks and the
/// route's own gesture methods; without a registered observer the system falls
/// back to a plain pop on release (no preview).
class _AndroidBackGestureDetector extends StatefulWidget {
  const _AndroidBackGestureDetector({required this.route, required this.child});

  final PageRoute<dynamic> route;
  final Widget child;

  @override
  State<_AndroidBackGestureDetector> createState() =>
      _AndroidBackGestureDetectorState();
}

class _AndroidBackGestureDetectorState
    extends State<_AndroidBackGestureDetector>
    with WidgetsBindingObserver {
  bool get _canHandle =>
      widget.route.isCurrent && widget.route.popGestureEnabled;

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
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_canHandle) return false;
    widget.route.handleStartBackGesture(progress: 1 - backEvent.progress);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    widget.route.handleUpdateBackGestureProgress(
      progress: 1 - backEvent.progress,
    );
  }

  @override
  void handleCancelBackGesture() {
    widget.route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    widget.route.handleCommitBackGesture();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Semantic interface colours that follow the active Material brightness.
/// Use `context.jadeColors` in widgets instead of hard-coding the light tokens.
class JadeColors {
  const JadeColors({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.text,
    required this.muted,
    required this.line,
    required this.primary,
    required this.primaryStrong,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.danger,
    required this.warning,
    required this.attentionSurface,
    required this.attentionBorder,
  });

  static const darkPrimary = Color(0xFF61D0A4);
  static const darkOnPrimary = Color(0xFF082B1F);
  static const darkPrimaryContainer = Color(0xFF173D2F);
  static const darkOnPrimaryContainer = Color(0xFFC8F5E1);
  static const darkBackground = Color(0xFF0B1411);
  static const darkSurface = Color(0xFF121F19);
  static const darkSurfaceAlt = Color(0xFF172A22);
  static const darkText = Color(0xFFEDF5F0);
  static const darkMuted = Color(0xFFA4B5AC);
  static const darkLine = Color(0xFF2A4036);
  static const darkDanger = Color(0xFFFF8F8F);
  static const darkWarning = Color(0xFFE9BB63);

  static const light = JadeColors(
    background: JadeTheme.cream,
    surface: Colors.white,
    surfaceAlt: JadeTheme.jadeWash,
    text: JadeTheme.charcoal,
    muted: JadeTheme.muted,
    line: JadeTheme.line,
    primary: JadeTheme.jade,
    primaryStrong: JadeTheme.jadeDeep,
    primaryContainer: JadeTheme.jadeSoft,
    onPrimaryContainer: JadeTheme.jadeDeep,
    danger: JadeTheme.danger,
    warning: JadeTheme.warning,
    attentionSurface: JadeTheme.goldSoft,
    attentionBorder: Color(0xFFE3C884),
  );

  static const dark = JadeColors(
    background: darkBackground,
    surface: darkSurface,
    surfaceAlt: darkSurfaceAlt,
    text: darkText,
    muted: darkMuted,
    line: darkLine,
    primary: darkPrimary,
    primaryStrong: darkOnPrimaryContainer,
    primaryContainer: darkPrimaryContainer,
    onPrimaryContainer: darkOnPrimaryContainer,
    danger: darkDanger,
    warning: darkWarning,
    attentionSurface: Color(0xFF262115),
    attentionBorder: Color(0xFF5A4B26),
  );

  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color text;
  final Color muted;
  final Color line;
  final Color primary;
  final Color primaryStrong;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color danger;
  final Color warning;
  final Color attentionSurface;
  final Color attentionBorder;
}

extension JadeColorsX on BuildContext {
  JadeColors get jadeColors {
    final brightness = Theme.of(this).brightness;
    return brightness == Brightness.dark ? JadeColors.dark : JadeColors.light;
  }
}
