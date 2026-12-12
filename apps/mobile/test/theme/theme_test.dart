import 'package:faro/design_system/theme.dart';
import 'package:faro/design_system/tokens.dart';
import 'package:faro/rust_bridge/api/types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Obsidian Studio tokens match the specification', () {
    const p = FaroPalette.obsidianStudio;
    expect(p.bgPrimary, const Color(0xFF0A0C0F));
    expect(p.bgElevated1, const Color(0xFF12161C));
    expect(p.bgElevated2, const Color(0xFF1A2029));
    expect(p.bgGlass, const Color.fromRGBO(18, 22, 28, 0.78));
    expect(p.textPrimary, const Color(0xFFF3F5F8));
    expect(p.textSecondary, const Color(0xFF94A0B2));
    expect(p.textMuted, const Color(0xFF5E6978));
    expect(p.beaconGold, const Color(0xFFE8B85F));
    expect(p.statusCalm, const Color(0xFF2DD4A3));
    expect(p.statusApproaching, const Color(0xFFF4B03E));
    expect(p.statusActionWindow, const Color(0xFFFF6B4A));
    expect(p.statusUrgent, const Color(0xFFF43F5E));
    expect(p.foilMaxAlpha, 0.09);
  });

  test('Warm Alabaster tokens match the specification', () {
    const p = FaroPalette.warmAlabaster;
    expect(p.bgPrimary, const Color(0xFFF5F4EF));
    expect(p.bgElevated1, const Color(0xFFFFFFFF));
    expect(p.bgElevated2, const Color(0xFFECEAE2));
    expect(p.textPrimary, const Color(0xFF11161F));
    expect(p.textSecondary, const Color(0xFF525E70));
    expect(p.beaconGold, const Color(0xFFC68B1C));
    expect(p.statusUrgent, const Color(0xFFD61F42));
    expect(p.foilMaxAlpha, 0.18);
  });

  test('themes expose the palette as a ThemeExtension that lerps', () {
    final dark = FaroTheme.dark();
    final light = FaroTheme.light();
    expect(dark.extension<FaroPalette>(), FaroPalette.obsidianStudio);
    expect(light.extension<FaroPalette>(), FaroPalette.warmAlabaster);
    expect(dark.brightness, Brightness.dark);
    final mid = FaroPalette.obsidianStudio.lerp(FaroPalette.warmAlabaster, 0.5);
    expect(mid.bgPrimary, Color.lerp(const Color(0xFF0A0C0F), const Color(0xFFF5F4EF), 0.5));
  });

  test('status colors map every horizon status', () {
    const p = FaroPalette.obsidianStudio;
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
    expect(FaroThemeChoice.fromCode('???'), FaroThemeChoice.dark);
  });

  test('concentric radii keep inner = outer - padding', () {
    expect(FaroRadius.concentric(24, 12), 12);
    expect(FaroRadius.concentric(8, 12), 4);
  });
}
