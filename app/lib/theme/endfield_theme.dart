import 'package:flutter/material.dart';

enum AgySignalAccent {
  lime(Color(0xFFC8F526), Color(0xFF0B0C0E)),
  amber(Color(0xFFF06428), Color(0xFF0B0C0E)),
  cyan(Color(0xFF38BDF8), Color(0xFF0B0C0E)),
  mono(Color(0xFFEDF0F5), Color(0xFF0B0C0E));

  const AgySignalAccent(this.color, this.onColor);
  final Color color;
  final Color onColor;
}

class AgySurfaceTokens {
  const AgySurfaceTokens({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.border,
    required this.ink,
    required this.ink2,
    required this.ok,
    required this.danger,
  });

  final Color bg;
  final Color surface;
  final Color surface2;
  final Color border;
  final Color ink;
  final Color ink2;
  final Color ok;
  final Color danger;

  static const dark = AgySurfaceTokens(
    bg: Color(0xFF0B0C0E),
    surface: Color(0xFF121417),
    surface2: Color(0xFF191C21),
    border: Color(0x14FFFFFF),
    ink: Color(0xFFEDF0F5),
    ink2: Color(0xFF9AA2B1),
    ok: Color(0xFF34D399),
    danger: Color(0xFFF87171),
  );

  static const light = AgySurfaceTokens(
    bg: Color(0xFFF1F2F4),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFE8EAEE),
    border: Color(0x1A111317),
    ink: Color(0xFF111317),
    ink2: Color(0xFF525966),
    ok: Color(0xFF0F7A53),
    danger: Color(0xFFDC2626),
  );
}

ThemeData buildAgyIndustrialTheme({
  required Brightness brightness,
  AgySignalAccent accent = AgySignalAccent.lime,
}) {
  final isDark = brightness == Brightness.dark;
  final t = isDark ? AgySurfaceTokens.dark : AgySurfaceTokens.light;
  final primary = (!isDark && accent == AgySignalAccent.lime)
      ? const Color(0xFFB4E617)
      : (!isDark && accent == AgySignalAccent.mono)
          ? const Color(0xFF111317)
          : accent.color;
  final onPrimary = (!isDark && accent == AgySignalAccent.mono)
      ? const Color(0xFFFFFFFF)
      : accent.onColor;

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: t.bg,
    dividerColor: t.border,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      secondary: t.surface2,
      onSecondary: t.ink,
      error: t.danger,
      onError: Colors.white,
      surface: t.surface,
      onSurface: t.ink,
      outline: t.border,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(2),
        side: BorderSide(color: t.border, width: 1),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const BeveledRectangleBorder(
          borderRadius: BorderRadius.only(topRight: Radius.circular(7)),
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
  );
}
