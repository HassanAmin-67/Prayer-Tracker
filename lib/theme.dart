import 'package:flutter/material.dart';

// Every colour in the app and the widget, for light and dark mode
class AppColors {
  const AppColors({
    required this.background,
    required this.card,
    required this.text,
    required this.subtle,
    required this.accent,
    required this.onAccent,
    required this.soft,
    required this.missed,
    required this.faint,
    required this.line,
  });

  final Color background;
  final Color card;
  final Color text;
  final Color subtle; // quieter text
  final Color accent;
  final Color onAccent; // text on the accent colour
  final Color soft; // the selected day
  final Color missed;
  final Color faint; // empty dots and circles
  final Color line;

  static const light = AppColors(
    background: Color(0xFFF7F9FB),
    card: Color(0xFFFFFFFF),
    text: Color(0xFF22303D),
    subtle: Color(0xFF566878),
    accent: Color(0xFF456C8E),
    onAccent: Color(0xFFFFFFFF),
    soft: Color(0xFFE1EAF2),
    missed: Color(0xFFAD6722),
    faint: Color(0xFFBECAD5),
    line: Color(0xFFDCE4EB),
  );

  static const dark = AppColors(
    background: Color(0xFF17212B),
    card: Color(0xFF202D39),
    text: Color(0xFFEAF0F5),
    subtle: Color(0xFFA9B8C6),
    accent: Color(0xFF9CBEDB),
    onAccent: Color(0xFF14222F),
    soft: Color(0xFF2D3D4C),
    missed: Color(0xFFE3AE74),
    faint: Color(0xFF506272),
    line: Color(0xFF364756),
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

ThemeData appTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? AppColors.dark : AppColors.light;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.light.accent,
        brightness: brightness,
      ).copyWith(
        primary: c.accent,
        onPrimary: c.onAccent,
        surface: c.background,
        onSurface: c.text,
        onSurfaceVariant: c.subtle,
        outline: c.faint,
        outlineVariant: c.line,
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.background,
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.background,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(backgroundColor: c.card),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.accent,
        side: BorderSide(color: c.line, width: 1.5),
        minimumSize: const Size(48, 48),
      ),
    ),
    // The chosen option is filled, so it is easy to spot
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStatePropertyAll(BorderSide(color: c.line, width: 1.5)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.accent : c.card,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.onAccent : c.text,
        ),
      ),
    ),
  );
}
