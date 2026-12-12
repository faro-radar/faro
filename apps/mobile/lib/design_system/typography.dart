import 'package:material_ui/material_ui.dart';

/// Plus Jakarta Sans for UI and display, JetBrains Mono with tabular figures
/// for every number, price, countdown and serial.
abstract final class FaroType {
  static const sans = 'PlusJakartaSans';
  static const mono = 'JetBrainsMono';
  static const tabular = [FontFeature.tabularFigures()];

  static TextTheme textTheme(Color primary, Color secondary) => TextTheme(
        displayLarge: TextStyle(fontFamily: sans, fontSize: 40, height: 1.05, fontWeight: FontWeight.w800, letterSpacing: -1.2, color: primary),
        displayMedium: TextStyle(fontFamily: sans, fontSize: 32, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -0.9, color: primary),
        headlineMedium: TextStyle(fontFamily: sans, fontSize: 24, height: 1.15, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: primary),
        titleLarge: TextStyle(fontFamily: sans, fontSize: 20, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: primary),
        titleMedium: TextStyle(fontFamily: sans, fontSize: 16, height: 1.25, fontWeight: FontWeight.w600, letterSpacing: -0.1, color: primary),
        titleSmall: TextStyle(fontFamily: sans, fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, letterSpacing: 0, color: primary),
        bodyLarge: TextStyle(fontFamily: sans, fontSize: 16, height: 1.45, fontWeight: FontWeight.w500, letterSpacing: 0, color: primary),
        bodyMedium: TextStyle(fontFamily: sans, fontSize: 14, height: 1.45, fontWeight: FontWeight.w500, letterSpacing: 0, color: secondary),
        bodySmall: TextStyle(fontFamily: sans, fontSize: 12, height: 1.4, fontWeight: FontWeight.w500, letterSpacing: 0, color: secondary),
        labelLarge: TextStyle(fontFamily: sans, fontSize: 14, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: 0.1, color: primary),
        labelMedium: TextStyle(fontFamily: sans, fontSize: 12, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: secondary),
        labelSmall: TextStyle(fontFamily: sans, fontSize: 11, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: secondary),
      );

  /// Monospaced numerals with tabular figures.
  static TextStyle number({double size = 16, FontWeight weight = FontWeight.w600, Color? color, double letterSpacing = -0.2}) =>
      TextStyle(
        fontFamily: mono,
        fontSize: size,
        height: 1.1,
        fontWeight: weight,
        letterSpacing: letterSpacing,
        // The space after the euro sign is a full monospace cell: tighten it.
        wordSpacing: size * -0.33,
        color: color,
        fontFeatures: tabular,
      );

  /// Small uppercase overline used for section labels.
  static TextStyle overline(Color color) => TextStyle(
        fontFamily: sans,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.4,
        color: color,
      );
}
