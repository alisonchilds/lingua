import 'package:flutter/material.dart';

/// Ableton-inspired dark studio design system for Babelfish.
/// Matte graphite surfaces, 1px hairline borders, restrained warm amber-orange
/// transport accents, cyan secondary channel cues, and LED meter greens.
class AppTheme {
  AppTheme._();

  // ── Core studio surfaces ──────────────────────────────────────────────────
  static const Color bg            = Color(0xFF141416); // main matte canvas
  static const Color bgPure        = Color(0xFF070709); // OLED blackout surface
  static const Color console       = Color(0xFF0F0F11); // app bar / bottom nav
  static const Color surface       = Color(0xFF1B1B1F); // cards / clip panels
  static const Color surfaceRaised = Color(0xFF232329); // pills / inputs / btns
  static const Color border        = Color(0xFF2C2C33); // crisp 1px hairline
  static const Color borderSubtle  = Color(0xFF222228); // subtle internal line

  // ── Typography ink ────────────────────────────────────────────────────────
  static const Color textPrimary   = Color(0xFFF2F2F5);
  static const Color textSecondary = Color(0xFF9898A3);
  static const Color textMuted     = Color(0xFF63636E);

  // ── Ableton signature accents ─────────────────────────────────────────────
  static const Color accent        = Color(0xFFFF764D); // warm Ableton orange
  static const Color accentBright  = Color(0xFFFF965A);
  static const Color cyan          = Color(0xFF56B4E9); // partner track blue
  static const Color meterGreen    = Color(0xFF4ADE80); // LED live / nominal
  static const Color meterAmber    = Color(0xFFF59E0B); // LED peak warning
  static const Color redEnd        = Color(0xFFEF4444); // stop / mute / error

  // ── Semantic aliases ──────────────────────────────────────────────────────
  static const Color errorColor    = redEnd;

  // ── Dark studio ThemeData ─────────────────────────────────────────────────
  static ThemeData get darkTheme => ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: const ColorScheme.dark(
          primary: accent,
          onPrimary: Color(0xFF111113),
          secondary: cyan,
          onSecondary: Color(0xFF111113),
          surface: surface,
          onSurface: textPrimary,
          error: redEnd,
          onError: Colors.white,
          outline: border,
        ),
        scaffoldBackgroundColor: bg,
        canvasColor: surface,
        dividerColor: borderSubtle,
        fontFamily: 'Roboto',
        appBarTheme: const AppBarTheme(
          backgroundColor: console,
          foregroundColor: textPrimary,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          iconTheme: IconThemeData(color: textSecondary),
          actionsIconTheme: IconThemeData(color: textSecondary),
        ),
        cardTheme: const CardTheme(
          elevation: 0,
          color: surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            side: BorderSide(color: border),
          ),
        ),
        dialogTheme: const DialogTheme(
          backgroundColor: surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
            side: BorderSide(color: border),
          ),
          titleTextStyle: TextStyle(
            color: textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
          contentTextStyle: TextStyle(
            color: textSecondary,
            fontSize: 14,
            height: 1.45,
          ),
        ),
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: surfaceRaised,
          contentTextStyle: TextStyle(
            color: textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(8)),
            side: BorderSide(color: border),
          ),
          behavior: SnackBarBehavior.floating,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: surfaceRaised,
          hintStyle: const TextStyle(color: textMuted, fontSize: 13),
          prefixIconColor: textMuted,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: accent, width: 1.2),
          ),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected) ? console : textSecondary),
          trackColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected) ? accent : surfaceRaised),
          trackOutlineColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected) ? accent : border),
        ),
        sliderTheme: const SliderThemeData(
          activeTrackColor: accent,
          inactiveTrackColor: border,
          thumbColor: accent,
          overlayColor: Color(0x29FF764D),
          trackHeight: 3,
          thumbShape: RoundSliderThumbShape(enabledThumbRadius: 7),
        ),
      );
}
