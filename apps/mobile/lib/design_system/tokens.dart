import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Frutiger Aero, modern take: "Cielo" (day, default) and "Notte" (night).
/// Sky gradients, glossy glass and aqua/green accents; every text pairing is
/// checked against WCAG AA in test/a11y. Shared with apps/landing.
@immutable
class FaroPalette extends ThemeExtension<FaroPalette> {
  const FaroPalette({
    required this.isDark,
    required this.bgPrimary,
    required this.bgElevated1,
    required this.bgElevated2,
    required this.bgGlass,
    required this.borderHairline,
    required this.borderTopSpecular,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.beacon,
    required this.onBeacon,
    required this.onCalm,
    required this.statusCalm,
    required this.statusApproaching,
    required this.statusActionWindow,
    required this.statusUrgent,
    required this.foilMaxAlpha,
    required this.skyTop,
    required this.skyMid,
    required this.skyBottom,
    required this.glossAlpha,
    required this.shadow,
  });

  final bool isDark;

  /// Solid stand-in for the sky (fades, painters that need an opaque colour).
  final Color bgPrimary;
  final Color bgElevated1;
  final Color bgElevated2;
  final Color bgGlass;
  final Color borderHairline;
  final Color borderTopSpecular;
  final Color textPrimary;
  final Color textSecondary;
  /// Decorative marks only (ornaments, resolved dots): below 4.5:1 on purpose,
  /// so readable copy always uses [textSecondary] or stronger.
  final Color textMuted;

  /// Brand accent: Aero aqua.
  final Color beacon;
  /// Text and icons on a solid [beacon] fill.
  final Color onBeacon;
  /// Text and icons on a solid [statusCalm] fill.
  final Color onCalm;
  final Color statusCalm;
  final Color statusApproaching;
  final Color statusActionWindow;
  final Color statusUrgent;
  final double foilMaxAlpha;

  /// Background sky, top to horizon.
  final Color skyTop;
  final Color skyMid;
  final Color skyBottom;

  /// Strength of the white gloss band on glass and gel buttons.
  final double glossAlpha;
  final Color shadow;

  static const aeroDay = FaroPalette(
    isDark: false,
    bgPrimary: Color(0xFFE4F3FC),
    bgElevated1: Color(0xFFF8FCFF),
    bgElevated2: Color(0xFFE2EFF8),
    bgGlass: Color.fromRGBO(255, 255, 255, 0.66),
    borderHairline: Color.fromRGBO(16, 92, 140, 0.16),
    borderTopSpecular: Color.fromRGBO(255, 255, 255, 0.96),
    textPrimary: Color(0xFF0A2840),
    textSecondary: Color(0xFF2C4A60),
    textMuted: Color(0xFF7C95A8),
    beacon: Color(0xFF08669F),
    onBeacon: Color(0xFFFFFFFF),
    onCalm: Color(0xFFFFFFFF),
    statusCalm: Color(0xFF1A6E28),
    statusApproaching: Color(0xFFC77A06),
    statusActionWindow: Color(0xFFD9531C),
    statusUrgent: Color(0xFFCC1F46),
    foilMaxAlpha: 0.24,
    skyTop: Color(0xFFA9DBF7),
    skyMid: Color(0xFFDDF1FC),
    skyBottom: Color(0xFFEEF8EA),
    glossAlpha: 0.14,
    shadow: Color.fromRGBO(12, 74, 120, 0.16),
  );

  static const aeroNight = FaroPalette(
    isDark: true,
    bgPrimary: Color(0xFF0A2440),
    bgElevated1: Color(0xFF0F304F),
    bgElevated2: Color(0xFF15405F),
    bgGlass: Color.fromRGBO(14, 46, 76, 0.66),
    borderHairline: Color.fromRGBO(150, 214, 255, 0.18),
    borderTopSpecular: Color.fromRGBO(255, 255, 255, 0.32),
    textPrimary: Color(0xFFEEF7FF),
    textSecondary: Color(0xFFA6C4DA),
    textMuted: Color(0xFF6C8BA3),
    beacon: Color(0xFF4FC3F7),
    onBeacon: Color(0xFF032337),
    onCalm: Color(0xFF062A0A),
    statusCalm: Color(0xFF6FDB5A),
    statusApproaching: Color(0xFFFFC04A),
    statusActionWindow: Color(0xFFFF8A5B),
    statusUrgent: Color(0xFFFF5C7A),
    foilMaxAlpha: 0.12,
    skyTop: Color(0xFF051730),
    skyMid: Color(0xFF0B2C50),
    skyBottom: Color(0xFF0B3D4C),
    glossAlpha: 0.12,
    shadow: Color.fromRGBO(0, 8, 20, 0.45),
  );

  static FaroPalette of(BuildContext context) =>
      Theme.of(context).extension<FaroPalette>() ?? aeroDay;

  @override
  FaroPalette copyWith({bool? isDark}) => isDark == null
      ? this
      : (isDark ? aeroNight : aeroDay);

  @override
  FaroPalette lerp(covariant ThemeExtension<FaroPalette>? other, double t) {
    if (other is! FaroPalette) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    double d(double a, double b) => lerpDouble(a, b, t)!;
    return FaroPalette(
      isDark: t < 0.5 ? isDark : other.isDark,
      bgPrimary: c(bgPrimary, other.bgPrimary),
      bgElevated1: c(bgElevated1, other.bgElevated1),
      bgElevated2: c(bgElevated2, other.bgElevated2),
      bgGlass: c(bgGlass, other.bgGlass),
      borderHairline: c(borderHairline, other.borderHairline),
      borderTopSpecular: c(borderTopSpecular, other.borderTopSpecular),
      textPrimary: c(textPrimary, other.textPrimary),
      textSecondary: c(textSecondary, other.textSecondary),
      textMuted: c(textMuted, other.textMuted),
      beacon: c(beacon, other.beacon),
      onBeacon: c(onBeacon, other.onBeacon),
      onCalm: c(onCalm, other.onCalm),
      statusCalm: c(statusCalm, other.statusCalm),
      statusApproaching: c(statusApproaching, other.statusApproaching),
      statusActionWindow: c(statusActionWindow, other.statusActionWindow),
      statusUrgent: c(statusUrgent, other.statusUrgent),
      foilMaxAlpha: d(foilMaxAlpha, other.foilMaxAlpha),
      skyTop: c(skyTop, other.skyTop),
      skyMid: c(skyMid, other.skyMid),
      skyBottom: c(skyBottom, other.skyBottom),
      glossAlpha: d(glossAlpha, other.glossAlpha),
      shadow: c(shadow, other.shadow),
    );
  }
}

/// WCAG 2.x contrast ratio between two opaque colours (1..21).
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Text-safe accents.
///
/// The accent tokens are specified for graphics (bars, nodes, icons, fills).
/// Small text needs 4.5:1, so [ink] moves an accent towards black (day) or white (night)
/// colour only as far as required to read on the least favourable surface of
/// the theme: `bgElevated2` under a 14% tint of the accent itself (pills),
/// and the sky under the radar haze ([hazedSky]).
extension FaroInk on FaroPalette {
  static final Map<(int, bool), Color> _cache = {};

  /// Surface used as the worst case when deriving [ink].
  Color tintedSurface(Color accent) => Color.alphaBlend(accent.withValues(alpha: 0.14), bgElevated2);

  /// The sky behind headers, with an allowance for the radar haze over it.
  Color get hazedSky => Color.lerp(isDark ? skyBottom : skyTop, textPrimary, 0.12)!;

  Color ink(Color accent) => _cache.putIfAbsent((accent.toARGB32(), isDark), () {
        final surfaces = [tintedSurface(accent), hazedSky];
        for (var step = 0; step <= 50; step++) {
          // Towards black by day and white by night: the hue survives (no
          // brown oranges from mixing with navy).
          final candidate = Color.lerp(accent, isDark ? const Color(0xFFFFFFFF) : const Color(0xFF000000), step / 50)!;
          if (surfaces.every((surface) => contrastRatio(candidate, surface) >= 4.8)) return candidate;
        }
        return textPrimary;
      });
}

/// Category accents (identical in both themes).
abstract final class FaroCategoryColors {
  static const identity = Color(0xFF60A5FA);
  static const warranty = Color(0xFF34D399);
  static const subscription = Color(0xFFF59E0B);
  static const contract = Color(0xFFFB7185);
  static const vehicle = Color(0xFF38BDF8);
  static const home = Color(0xFFA78BFA);
  static const health = Color(0xFF2DD4BF);
  static const custom = Color(0xFF94A0B2);
}

/// Strict 4 px grid.
abstract final class FaroSpace {
  static const double x1 = 4;
  static const double x2 = 8;
  static const double x3 = 12;
  static const double x4 = 16;
  static const double x5 = 20;
  static const double x6 = 24;
  static const double x8 = 32;
  static const double x10 = 40;
  static const double x12 = 48;
  static const double x16 = 64;
}

/// Concentric radii: `inner = outer - padding`.
abstract final class FaroRadius {
  static const double sheet = 32;
  static const double card = 24;
  static const double cardPadding = 16;
  static const double inner = card - cardPadding + 4; // 12 (rounded to the grid)
  static const double pill = 999;
  static const double control = 14;

  static double concentric(double outer, double padding) =>
      (outer - padding).clamp(4, outer);
}

/// Minimum touch target (Apple HIG 44 pt).
const double kFaroMinTouchTarget = 44;

/// Parses `#RRGGBB` (from Rust) into a [Color].
Color colorFromHex(String hex, {Color fallback = FaroCategoryColors.custom}) {
  final cleaned = hex.replaceFirst('#', '');
  if (cleaned.length != 6) return fallback;
  final value = int.tryParse(cleaned, radix: 16);
  return value == null ? fallback : Color(0xFF000000 | value);
}
