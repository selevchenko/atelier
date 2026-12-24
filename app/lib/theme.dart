/// Палитра, типографика и темы Material 3.
library;
import 'package:flutter/material.dart';

/// Палитра светлой и тёмной темы приложения.
class AppPalette extends ThemeExtension<AppPalette> {
  final Color paper;
  final Color surface;
  final Color ink;
  final Color muted;
  final Color line;
  final Color lineStrong;
  final Color blue;
  final Color blueWash;
  final Color red;
  final Color redWash;
  final Color green;
  final Color greenWash;
  final Color amber;
  final Color amberWash;
  final Color sand;

  const AppPalette({
    required this.paper,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.line,
    required this.lineStrong,
    required this.blue,
    required this.blueWash,
    required this.red,
    required this.redWash,
    required this.green,
    required this.greenWash,
    required this.amber,
    required this.amberWash,
    required this.sand,
  });

  static const light = AppPalette(
    paper: Color(0xFFEEF0EA),
    surface: Color(0xFFF7F8F4),
    ink: Color(0xFF1A1F1F),
    muted: Color(0xFF5F6967),
    line: Color(0x291A1F1F),
    lineStrong: Color(0x521A1F1F),
    blue: Color(0xFF2C5FA8),
    blueWash: Color(0xFFDDE6F2),
    red: Color(0xFFD9482F),
    redWash: Color(0xFFF7DED6),
    green: Color(0xFF2F6B4F),
    greenWash: Color(0xFFDCE8DF),
    amber: Color(0xFF9A621F),
    amberWash: Color(0xFFF3E5CF),
    sand: Color(0xFFD8CDB8),
  );

  static const dark = AppPalette(
    paper: Color(0xFF101413),
    surface: Color(0xFF1A211F),
    ink: Color(0xFFEDF1EE),
    muted: Color(0xFF9BA8A3),
    line: Color(0xFF2B3431),
    lineStrong: Color(0xFF46534E),
    blue: Color(0xFF8CB5F0),
    blueWash: Color(0xFF24364F),
    red: Color(0xFFF08A72),
    redWash: Color(0xFF3C221B),
    green: Color(0xFF8AC9A4),
    greenWash: Color(0xFF1D3527),
    amber: Color(0xFFE5BA73),
    amberWash: Color(0xFF392B17),
    sand: Color(0xFF6D6351),
  );

  static AppPalette of(BuildContext context) =>
      Theme.of(context).extension<AppPalette>() ?? light;

  @override
  AppPalette copyWith({
    Color? paper,
    Color? surface,
    Color? ink,
    Color? muted,
    Color? line,
    Color? lineStrong,
    Color? blue,
    Color? blueWash,
    Color? red,
    Color? redWash,
    Color? green,
    Color? greenWash,
    Color? amber,
    Color? amberWash,
    Color? sand,
  }) =>
      AppPalette(
        paper: paper ?? this.paper,
        surface: surface ?? this.surface,
        ink: ink ?? this.ink,
        muted: muted ?? this.muted,
        line: line ?? this.line,
        lineStrong: lineStrong ?? this.lineStrong,
        blue: blue ?? this.blue,
        blueWash: blueWash ?? this.blueWash,
        red: red ?? this.red,
        redWash: redWash ?? this.redWash,
        green: green ?? this.green,
        greenWash: greenWash ?? this.greenWash,
        amber: amber ?? this.amber,
        amberWash: amberWash ?? this.amberWash,
        sand: sand ?? this.sand,
      );

  @override
  AppPalette lerp(covariant ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      paper: Color.lerp(paper, other.paper, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      line: Color.lerp(line, other.line, t)!,
      lineStrong: Color.lerp(lineStrong, other.lineStrong, t)!,
      blue: Color.lerp(blue, other.blue, t)!,
      blueWash: Color.lerp(blueWash, other.blueWash, t)!,
      red: Color.lerp(red, other.red, t)!,
      redWash: Color.lerp(redWash, other.redWash, t)!,
      green: Color.lerp(green, other.green, t)!,
      greenWash: Color.lerp(greenWash, other.greenWash, t)!,
      amber: Color.lerp(amber, other.amber, t)!,
      amberWash: Color.lerp(amberWash, other.amberWash, t)!,
      sand: Color.lerp(sand, other.sand, t)!,
    );
  }
}

TextTheme _textTheme(Color ink, Color muted) {
  const family = 'GolosText';
  const headingFamily = 'Bitter';
  return TextTheme(
    displaySmall: TextStyle(
        fontFamily: headingFamily,
        fontSize: 30,
        fontWeight: FontWeight.w700,
        color: ink,
        height: 1.1),
    headlineSmall: TextStyle(
        fontFamily: headingFamily,
        fontSize: 23,
        fontWeight: FontWeight.w700,
        color: ink,
        height: 1.15),
    titleLarge: TextStyle(
        fontFamily: headingFamily,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: ink,
        height: 1.2),
    titleMedium: TextStyle(
        fontFamily: family,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: ink,
        height: 1.3),
    titleSmall: TextStyle(
        fontFamily: family,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: ink,
        height: 1.3),
    bodyLarge: TextStyle(
        fontFamily: family,
        fontSize: 15,
        fontWeight: FontWeight.w400,
        color: ink,
        height: 1.45),
    bodyMedium: TextStyle(
        fontFamily: family,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: ink,
        height: 1.4),
    bodySmall: TextStyle(
        fontFamily: family,
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: muted,
        height: 1.35),
    labelLarge: TextStyle(
        fontFamily: family,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: ink),
    labelMedium: TextStyle(
        fontFamily: family,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: muted),
  );
}

ThemeData _theme(AppPalette p, Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: p.blue,
    brightness: brightness,
  ).copyWith(
    primary: p.blue,
    onPrimary: brightness == Brightness.dark
        ? const Color(0xFF0D1A2B)
        : Colors.white,
    secondary: p.green,
    surface: p.paper,
    onSurface: p.ink,
    surfaceContainer: p.surface,
    surfaceContainerHighest: p.surface,
    outline: p.lineStrong,
    outlineVariant: p.line,
    error: p.red,
    onError: Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.paper,
    fontFamily: 'GolosText',
    textTheme: _textTheme(p.ink, p.muted),
    extensions: [p],
    dividerColor: p.line,
    appBarTheme: AppBarTheme(
      backgroundColor: p.paper,
      foregroundColor: p.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Bitter',
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: p.ink,
      ),
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: p.paper,
      surfaceTintColor: Colors.transparent,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.surface,
      indicatorColor: p.blueWash,
      surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final active = states.contains(WidgetState.selected);
        return TextStyle(
          fontFamily: 'GolosText',
          fontSize: 11,
          fontWeight: active ? FontWeight.w600 : FontWeight.w500,
          color: active ? p.ink : p.muted,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final active = states.contains(WidgetState.selected);
        return IconThemeData(size: 22, color: active ? p.blue : p.muted);
      }),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: p.lineStrong),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: p.blue, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: p.red),
      ),
      hintStyle: TextStyle(fontFamily: 'GolosText', fontSize: 14, color: p.muted),
      labelStyle: TextStyle(fontFamily: 'GolosText', fontSize: 14, color: p.muted),
      errorStyle: TextStyle(fontFamily: 'GolosText', fontSize: 12, color: p.red),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.blue,
        foregroundColor: brightness == Brightness.dark
            ? const Color(0xFF0D1A2B)
            : Colors.white,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        textStyle: const TextStyle(
            fontFamily: 'GolosText', fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.ink,
        side: BorderSide(color: p.lineStrong),
        minimumSize: const Size(0, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        textStyle: const TextStyle(
            fontFamily: 'GolosText', fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.blue,
        textStyle: const TextStyle(
            fontFamily: 'GolosText', fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: p.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.ink,
      contentTextStyle: TextStyle(fontFamily: 'GolosText', color: p.paper),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.surface,
      side: BorderSide(color: p.line),
      labelStyle: TextStyle(fontFamily: 'GolosText', fontSize: 12, color: p.ink),
    ),
  );
}

ThemeData buildLightTheme() => _theme(AppPalette.light, Brightness.light);
ThemeData buildDarkTheme() => _theme(AppPalette.dark, Brightness.dark);
