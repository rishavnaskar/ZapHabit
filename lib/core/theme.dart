import 'package:flutter/material.dart';

/// App theme. Deliberately dependency-free (no runtime font fetch) — a
/// reliability-focused app shouldn't block its first paint on the network.
///
/// The dark scheme is hand-tuned rather than purely seeded: M3's tonal
/// derivation turns the electric-red seed into salmon/brown tonals, so the
/// brand red is pinned to exactly one job (the zap CTA) and every surface is a
/// cool neutral.
class ZapTheme {
  ZapTheme._();

  /// Pavlok-esque electric red. Appears only on the zap affordance.
  static const Color seed = Color(0xFFFF4438);
  static const Color zapOrange = Color(0xFFFF7A3D);

  // Cool neutral surfaces.
  static const Color bg = Color(0xFF0E0F13);
  static const Color card = Color(0xFF151821);
  static const Color cardHigh = Color(0xFF1A1D26);
  static const Color hairline = Color(0x14FFFFFF);
  static const Color hairlineStrong = Color(0x1FFFFFFF);

  // Text.
  static const Color textPrimary = Color(0xDEFFFFFF);
  static const Color textSecondary = Color(0xFF9BA1AE);
  static const Color textTertiary = Color(0xFF6B7080);

  // Status ramp.
  static const Color good = Color(0xFF35C759);
  static const Color progress = Color(0xFFFFC24B);
  static const Color degraded = Color(0xFFFF8A3D);
  static const Color idle = Color(0xFF8A8A8E);
  static const Color errorRed = Color(0xFFFF5C6E);

  /// Uppercase micro-header used above every section.
  static const TextStyle sectionHeader = TextStyle(
    fontSize: 11.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.4,
    color: textSecondary,
  );

  static const TextStyle tabularNumbers = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
    ).copyWith(
      primary: seed,
      onPrimary: Colors.white,
      secondaryContainer: const Color(0xFF1E212B),
      onSecondaryContainer: const Color(0xFFE4E7EE),
      surface: bg,
      surfaceContainerLow: card,
      outlineVariant: hairlineStrong,
      error: errorRed,
    );
    return _base(scheme);
  }

  static ThemeData light() {
    // Light mode ships for completeness; dark is the primary demo mode.
    final scheme = ColorScheme.fromSeed(seedColor: seed).copyWith(
      primary: seed,
      onPrimary: Colors.white,
    );
    return _base(scheme);
  }

  static ThemeData _base(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: dark ? bg : null,
      appBarTheme: AppBarTheme(
        backgroundColor: dark ? bg : null,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
          color: dark ? textPrimary : Colors.black87,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        color: dark ? card : null,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: dark ? hairline : Colors.black12),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF23262F),
        contentTextStyle: const TextStyle(
          color: textPrimary,
          fontSize: 13.5,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        elevation: 0,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: dark ? bg : null,
        surfaceTintColor: Colors.transparent,
        indicatorColor: dark ? const Color(0xFF23262F) : null,
        height: 68,
        labelTextStyle: WidgetStatePropertyAll(TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: dark ? textSecondary : null,
        )),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textSecondary,
          side: const BorderSide(color: hairlineStrong),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}
