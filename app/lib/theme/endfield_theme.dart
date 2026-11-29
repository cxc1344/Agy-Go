import 'package:material_ui/material_ui.dart';

enum AgySignalAccent {
  industrialYellow(Color(0xFFFFE600), Color(0xFF171700)),
  amber(Color(0xFFF06428), Color(0xFF17100B)),
  cyan(Color(0xFF38BDF8), Color(0xFF07141B)),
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
    required this.paper,
    required this.border,
    required this.ink,
    required this.ink2,
    required this.ok,
    required this.danger,
  });

  final Color bg;
  final Color surface;
  final Color surface2;
  final Color paper;
  final Color border;
  final Color ink;
  final Color ink2;
  final Color ok;
  final Color danger;

  static const dark = AgySurfaceTokens(
    bg: Color(0xFF101112),
    surface: Color(0xFF191B1E),
    surface2: Color(0xFF24272B),
    paper: Color(0xFFF2F1EC),
    border: Color(0xFF3A3D42),
    ink: Color(0xFFF4F4F0),
    ink2: Color(0xFFA7ABB2),
    ok: Color(0xFF45D483),
    danger: Color(0xFFFF6B70),
  );

  static const light = AgySurfaceTokens(
    bg: Color(0xFFE9EAE6),
    surface: Color(0xFFF8F8F4),
    surface2: Color(0xFFDDDFDA),
    paper: Color(0xFFFFFFFF),
    border: Color(0xFFB9BDB7),
    ink: Color(0xFF17181A),
    ink2: Color(0xFF565C61),
    ok: Color(0xFF087747),
    danger: Color(0xFFBC2630),
  );
}

ThemeData buildAgyIndustrialTheme({
  required Brightness brightness,
  AgySignalAccent accent = AgySignalAccent.industrialYellow,
}) {
  final isDark = brightness == Brightness.dark;
  final t = isDark ? AgySurfaceTokens.dark : AgySurfaceTokens.light;
  final primary = accent == AgySignalAccent.mono && !isDark ? const Color(0xFF17181A) : accent.color;
  final onPrimary = accent == AgySignalAccent.mono && !isDark ? Colors.white : accent.onColor;
  const cutShape = BeveledRectangleBorder(
    borderRadius: BorderRadius.only(topRight: Radius.circular(10), bottomLeft: Radius.circular(5)),
    side: BorderSide(width: 1),
  );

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
      onError: isDark ? const Color(0xFF170507) : Colors.white,
      surface: t.surface,
      onSurface: t.ink,
      surfaceContainerHighest: t.surface2,
      onSurfaceVariant: t.ink2,
      outline: t.border,
      outlineVariant: t.border,
    ),
    textTheme: (isDark ? ThemeData.dark().textTheme : ThemeData.light().textTheme).apply(
      bodyColor: t.ink,
      displayColor: t.ink,
      fontFamily: 'Roboto',
      fontFamilyFallback: const ['Noto Sans CJK SC', 'Source Han Sans SC', 'sans-serif'],
    ),
    appBarTheme: AppBarTheme(
      elevation: 0,
      centerTitle: false,
      backgroundColor: t.surface,
      foregroundColor: t.ink,
      shape: Border(bottom: BorderSide(color: t.border)),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: t.surface,
      shape: cutShape.copyWith(side: BorderSide(color: t.border)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: const BeveledRectangleBorder(
          borderRadius: BorderRadius.only(topRight: Radius.circular(9), bottomLeft: Radius.circular(4)),
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: .2),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: t.ink,
        side: BorderSide(color: t.border),
        shape: const BeveledRectangleBorder(borderRadius: BorderRadius.only(topRight: Radius.circular(7))),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: t.ink)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.surface2,
      hintStyle: TextStyle(color: t.ink2),
      border: const OutlineInputBorder(borderRadius: BorderRadius.zero),
      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: t.border), borderRadius: BorderRadius.zero),
      focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: Color(0xFFFFE600), width: 2), borderRadius: BorderRadius.zero),
    ),
    listTileTheme: ListTileThemeData(
      textColor: t.ink,
      iconColor: t.ink2,
      selectedColor: t.ink,
      selectedTileColor: primary.withValues(alpha: .16),
      shape: const Border(left: BorderSide(color: Colors.transparent, width: 4)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: t.surface2,
      contentTextStyle: TextStyle(color: t.ink),
      shape: const BeveledRectangleBorder(borderRadius: BorderRadius.only(topRight: Radius.circular(8))),
    ),
  );
}
