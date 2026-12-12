import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../rust_bridge/api/types.dart';
import 'tokens.dart';
import 'typography.dart';

/// Theme selection persisted in Rust preferences.
enum FaroThemeChoice {
  dark('dark', 'Obsidian Studio'),
  light('light', 'Warm Alabaster'),
  system('system', 'Sistema');

  const FaroThemeChoice(this.code, this.label);
  final String code;
  final String label;

  static FaroThemeChoice fromCode(String code) =>
      values.firstWhere((c) => c.code == code, orElse: () => FaroThemeChoice.dark);

  ThemeMode get mode => switch (this) {
        FaroThemeChoice.dark => ThemeMode.dark,
        FaroThemeChoice.light => ThemeMode.light,
        FaroThemeChoice.system => ThemeMode.system,
      };
}

abstract final class FaroTheme {
  static ThemeData dark() => _build(FaroPalette.obsidianStudio);
  static ThemeData light() => _build(FaroPalette.warmAlabaster);

  static ThemeData _build(FaroPalette p) {
    final brightness = p.isDark ? Brightness.dark : Brightness.light;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: p.beaconGold,
      onPrimary: kInkOnGold,
      secondary: p.statusCalm,
      onSecondary: kInkOnEmerald,
      error: p.statusUrgent,
      onError: p.isDark ? const Color(0xFF1A0509) : Colors.white,
      surface: p.bgPrimary,
      onSurface: p.textPrimary,
      surfaceContainerLowest: p.bgPrimary,
      surfaceContainerLow: p.bgElevated1,
      surfaceContainer: p.bgElevated1,
      surfaceContainerHigh: p.bgElevated2,
      surfaceContainerHighest: p.bgElevated2,
      onSurfaceVariant: p.textSecondary,
      outline: p.borderHairline,
      outlineVariant: p.borderHairline,
    );
    final text = FaroType.textTheme(p.textPrimary, p.textSecondary);
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bgPrimary,
      canvasColor: p.bgPrimary,
      fontFamily: FaroType.sans,
      textTheme: text,
      extensions: [p],
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: p.ink(p.beaconGold), minimumSize: const Size(kFaroMinTouchTarget, kFaroMinTouchTarget)),
      ),
      dividerTheme: DividerThemeData(color: p.borderHairline, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: p.textPrimary,
        titleTextStyle: text.titleMedium,
        systemOverlayStyle: p.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.bgElevated2,
        contentTextStyle: text.bodyMedium?.copyWith(color: p.textPrimary),
        actionTextColor: p.ink(p.beaconGold),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FaroRadius.control)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.bgElevated1,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(FaroRadius.sheet)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.bgElevated2,
        hintStyle: text.bodyMedium,
        errorStyle: text.bodySmall?.copyWith(color: p.ink(p.statusUrgent)),
        errorMaxLines: 2,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(FaroRadius.control),
          borderSide: BorderSide(color: p.borderHairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(FaroRadius.control),
          borderSide: BorderSide(color: p.borderHairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(FaroRadius.control),
          borderSide: BorderSide(color: p.beaconGold.withValues(alpha: 0.7), width: 1.2),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4, vertical: FaroSpace.x3),
      ),
      chipTheme: ChipThemeData(
        showCheckmark: false,
        shape: const StadiumBorder(),
        backgroundColor: p.bgElevated1,
        selectedColor: p.tintedSurface(p.beaconGold),
        side: WidgetStateBorderSide.resolveWith(
          (states) => BorderSide(color: states.contains(WidgetState.selected) ? p.beaconGold.withValues(alpha: 0.55) : p.borderHairline),
        ),
        labelStyle: text.labelLarge?.copyWith(
          fontSize: 13,
          color: WidgetStateColor.resolveWith((states) => states.contains(WidgetState.selected) ? p.ink(p.beaconGold) : p.textSecondary),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, kFaroMinTouchTarget)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: FaroSpace.x2)),
          side: WidgetStatePropertyAll(BorderSide(color: p.borderHairline)),
          backgroundColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? p.tintedSurface(p.beaconGold) : Colors.transparent),
          foregroundColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? p.ink(p.beaconGold) : p.textSecondary),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? p.bgPrimary : p.textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? p.beaconGold : p.bgElevated2,
        ),
        trackOutlineColor: WidgetStateProperty.all(p.borderHairline),
      ),
    );
  }
}

/// Status → color mapping shared by cards, radar nodes and bars.
extension FaroStatusColors on FaroPalette {
  Color statusColor(HorizonStatusDto status) => switch (status) {
        HorizonStatusDto.expired => statusUrgent,
        HorizonStatusDto.urgent => statusUrgent,
        HorizonStatusDto.actionWindow => statusActionWindow,
        HorizonStatusDto.approaching => statusApproaching,
        HorizonStatusDto.calm => statusCalm,
        HorizonStatusDto.resolved => textMuted,
      };
}
