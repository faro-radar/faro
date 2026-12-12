import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Obsidian Studio (dark, default) and Warm Alabaster (light) tokens.
/// Values are the exact design-system specification, shared with apps/landing.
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
    required this.beaconGold,
    required this.statusCalm,
    required this.statusApproaching,
    required this.statusActionWindow,
    required this.statusUrgent,
    required this.foilMaxAlpha,
  });

  final bool isDark;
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
  final Color beaconGold;
  final Color statusCalm;
  final Color statusApproaching;
  final Color statusActionWindow;
  final Color statusUrgent;
  final double foilMaxAlpha;

  static const obsidianStudio = FaroPalette(
    isDark: true,
    bgPrimary: Color(0xFF0A0C0F),
    bgElevated1: Color(0xFF12161C),
    bgElevated2: Color(0xFF1A2029),
    bgGlass: Color.fromRGBO(18, 22, 28, 0.78),
    borderHairline: Color.fromRGBO(255, 255, 255, 0.08),
    borderTopSpecular: Color.fromRGBO(255, 255, 255, 0.14),
    textPrimary: Color(0xFFF3F5F8),
    textSecondary: Color(0xFF94A0B2),
    textMuted: Color(0xFF5E6978),
    beaconGold: Color(0xFFE8B85F),
    statusCalm: Color(0xFF2DD4A3),
    statusApproaching: Color(0xFFF4B03E),
    statusActionWindow: Color(0xFFFF6B4A),
    statusUrgent: Color(0xFFF43F5E),
    foilMaxAlpha: 0.09,
  );

  static const warmAlabaster = FaroPalette(
    isDark: false,
    bgPrimary: Color(0xFFF5F4EF),
    bgElevated1: Color(0xFFFFFFFF),
    bgElevated2: Color(0xFFECEAE2),
    bgGlass: Color.fromRGBO(245, 244, 239, 0.84),
    borderHairline: Color.fromRGBO(15, 23, 42, 0.08),
    borderTopSpecular: Color.fromRGBO(255, 255, 255, 0.92),
    textPrimary: Color(0xFF11161F),
    textSecondary: Color(0xFF525E70),
    textMuted: Color(0xFF8A94A3),
    beaconGold: Color(0xFFC68B1C),
    statusCalm: Color(0xFF0F9D75),
    statusApproaching: Color(0xFFD9820B),
    statusActionWindow: Color(0xFFE04726),
    statusUrgent: Color(0xFFD61F42),
    foilMaxAlpha: 0.18,
  );

  static FaroPalette of(BuildContext context) =>
      Theme.of(context).extension<FaroPalette>() ?? obsidianStudio;

  @override
  FaroPalette copyWith({bool? isDark}) => isDark == null
      ? this
      : (isDark ? obsidianStudio : warmAlabaster);

  @override
  FaroPalette lerp(covariant ThemeExtension<FaroPalette>? other, double t) {
    if (other is! FaroPalette) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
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
      beaconGold: c(beaconGold, other.beaconGold),
      statusCalm: c(statusCalm, other.statusCalm),
      statusApproaching: c(statusApproaching, other.statusApproaching),
      statusActionWindow: c(statusActionWindow, other.statusActionWindow),
      statusUrgent: c(statusUrgent, other.statusUrgent),
      foilMaxAlpha: lerpDouble(foilMaxAlpha, other.foilMaxAlpha, t)!,
    );
  }
}

/// WCAG 2.x contrast ratio between two opaque colours (1..21).
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Text drawn on a solid gold or emerald fill (both themes).
const Color kInkOnGold = Color(0xFF1A1206);
const Color kInkOnEmerald = Color(0xFF04140E);

/// Text-safe accents.
///
/// The accent tokens are specified for graphics (bars, nodes, icons, fills).
/// Small text needs 4.5:1, so [ink] moves an accent towards the primary text
/// colour only as far as required to read on the least favourable surface of
/// the theme: `bgElevated2` under a 14% tint of the accent itself (pills).
extension FaroInk on FaroPalette {
  static final Map<(int, bool), Color> _cache = {};

  /// Surface used as the worst case when deriving [ink].
  Color tintedSurface(Color accent) => Color.alphaBlend(accent.withValues(alpha: 0.14), bgElevated2);

  Color ink(Color accent) => _cache.putIfAbsent((accent.toARGB32(), isDark), () {
        final surface = tintedSurface(accent);
        for (var step = 0; step <= 50; step++) {
          final candidate = Color.lerp(accent, textPrimary, step / 50)!;
          if (contrastRatio(candidate, surface) >= 4.8) return candidate;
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
