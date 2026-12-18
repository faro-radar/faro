import 'package:faro/design_system/theme.dart';
import 'package:faro/design_system/tokens.dart';
import 'package:faro/rust_bridge/api/types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Aero day and night keep their identity tokens', () {
    const day = FaroPalette.aeroDay;
    expect(day.isDark, isFalse);
    expect(day.beacon, const Color(0xFF08669F));
    expect(day.skyTop, const Color(0xFFA9DBF7));
    expect(day.statusCalm, const Color(0xFF1A6E28));
    const night = FaroPalette.aeroNight;
    expect(night.isDark, isTrue);
    expect(night.beacon, const Color(0xFF4FC3F7));
    expect(night.skyTop, const Color(0xFF051730));
    // The sky always gets lighter towards the horizon by day, and stays deep by night.
    expect(day.skyMid.computeLuminance(), greaterThan(day.skyTop.computeLuminance()));
    expect(night.skyMid.computeLuminance(), lessThan(0.05));
  });

  test('themes expose the palette as a ThemeExtension that lerps', () {
    final dark = FaroTheme.dark();
    final light = FaroTheme.light();
    expect(dark.extension<FaroPalette>(), FaroPalette.aeroNight);
    expect(light.extension<FaroPalette>(), FaroPalette.aeroDay);
    expect(dark.brightness, Brightness.dark);
    final mid = FaroPalette.aeroNight.lerp(FaroPalette.aeroDay, 0.5);
    expect(mid.skyTop, Color.lerp(FaroPalette.aeroNight.skyTop, FaroPalette.aeroDay.skyTop, 0.5));
  });

  test('status colors map every horizon status', () {
    const p = FaroPalette.aeroNight;
    expect(p.statusColor(HorizonStatusDto.urgent), p.statusUrgent);
    expect(p.statusColor(HorizonStatusDto.actionWindow), p.statusActionWindow);
    expect(p.statusColor(HorizonStatusDto.approaching), p.statusApproaching);
    expect(p.statusColor(HorizonStatusDto.calm), p.statusCalm);
    expect(p.statusColor(HorizonStatusDto.resolved), p.textMuted);
  });

  test('category accents and hex parsing', () {
    expect(colorFromHex('#60A5FA'), FaroCategoryColors.identity);
    expect(colorFromHex('#34D399'), FaroCategoryColors.warranty);
    expect(colorFromHex('nope'), FaroCategoryColors.custom);
    expect(FaroThemeChoice.fromCode('light'), FaroThemeChoice.light);
    expect(FaroThemeChoice.fromCode('???'), FaroThemeChoice.light);
  });

  test('concentric radii keep inner = outer - padding', () {
    expect(FaroRadius.concentric(24, 12), 12);
    expect(FaroRadius.concentric(8, 12), 4);
  });
}
