import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design tokens. Source of truth: docs/DESIGN_SYSTEM.md — keep these in
/// sync if that doc changes, and vice versa.
const appBackground = Color(0xFF121214);
const appSurface = Color(0xFF1B1C1F);
const appSurfaceElevated = Color(0xFF222428);
const appLine = Color(0xFF2A2B2F);
const appLineStrong = Color(0xFF383A40);
const appAccent = Color(0xFFFFB020);
const appAccentSoft = Color(0xFFFFC14D);
const appPaper = Color(0xFFF5F4F0);
const appTextMuted = Color(0xFF8B8D93);

class AppColors {
  AppColors._();

  static const background = appBackground;
  static const surface = appSurface;
  static const surfaceElevated = appSurfaceElevated;
  static const line = appLine;
  static const lineStrong = appLineStrong;
  static const accent = appAccent;
  static const accentSoft = appAccentSoft;
  static const paper = appPaper;
  static const textMuted = appTextMuted;
}

class AppMotion {
  AppMotion._();

  static const Duration instant = Duration(milliseconds: 90);
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration normal = Duration(milliseconds: 220);
  static const Duration beam = Duration(milliseconds: 420);

  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
  static const Curve snap = Curves.easeOutQuart;
}

/// Crisp, fast shared page route so navigation feels immediate (~220ms)
/// without stock Android slide sluggishness. Honors reduced-motion.
class AppPageRoute<T> extends PageRouteBuilder<T> {
  AppPageRoute({required WidgetBuilder builder, super.settings})
      : super(
          transitionDuration: AppMotion.normal,
          reverseTransitionDuration: AppMotion.fast,
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            if (MediaQuery.disableAnimationsOf(context)) {
              return child;
            }
            final curved = CurvedAnimation(
              parent: animation,
              curve: AppMotion.enter,
              reverseCurve: AppMotion.exit,
            );
            return FadeTransition(
              opacity: Tween<double>(begin: 0.0, end: 1.0).animate(curved),
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0.0, 0.035),
                  end: Offset.zero,
                ).animate(curved),
                child: child,
              ),
            );
          },
        );
}

/// Helper text styles keeping tabular numerals on receipt/scanner metadata.
TextStyle monoMetaStyle({
  double fontSize = 12,
  Color color = appTextMuted,
  FontWeight fontWeight = FontWeight.normal,
}) {
  return GoogleFonts.jetBrainsMono(
    fontSize: fontSize,
    color: color,
    fontWeight: fontWeight,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

ThemeData buildAppTheme() {
  return ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: AppColors.background,
    splashFactory: InkSparkle.splashFactory,
    colorScheme: const ColorScheme.dark(
      surface: AppColors.background,
      primary: AppColors.accent,
      onPrimary: AppColors.background,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: appSurfaceElevated,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: appLine),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: appSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: appLine),
      ),
    ),
    fontFamily: 'Inter',
  );
}
