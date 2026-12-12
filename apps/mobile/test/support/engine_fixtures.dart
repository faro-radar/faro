import 'dart:convert';
import 'dart:io';

import 'package:faro/motion/shader_programs.dart';
import 'package:flutter/services.dart';
import 'package:faro/rust_bridge/api/engine.dart';
import 'package:faro/rust_bridge/api/pulse.dart';
import 'package:faro/rust_bridge/api/settings.dart';
import 'package:faro/rust_bridge/api/types.dart';
import 'package:faro/rust_bridge/api/vault.dart';

import 'native_library.dart';
import 'sample_pdf.dart';

/// The fixed day every widget test lives in.
final DateTime kTestToday = DateTime(2026, 12, 12);
const String kTestTodayIso = '2026-12-12';

/// Snapshots computed by the REAL Rust engine (through flutter_rust_bridge)
/// on an in-memory vault seeded with the 12 Italian demo items.
///
/// Loaded once per test file in `setUpAll` (outside FakeAsync, where FFI
/// futures complete normally), then served synchronously to widget tests.
class EngineFixtures {
  EngineFixtures._({
    required this.horizons,
    required this.pulse,
    required this.vault,
    required this.preferences,
    required this.details,
    required this.kits,
    required this.pdfPages,
  });

  final Map<int, HorizonSnapshot> horizons;
  final PulseSnapshot pulse;
  final VaultOverview vault;
  final PreferencesDto preferences;
  final Map<int, ItemDetail> details;
  final Map<(int, ActionKitKindDto), ActionKitDocDto> kits;

  /// The two pages of [sampleInvoicePdf], rasterized by the real engine.
  final List<PdfPageDto> pdfPages;

  static EngineFixtures? _cached;

  static Future<EngineFixtures> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    await initRustForTests();
    await FaroShaders.preloadAll();
    await loadFaroFonts();
    await initEngine(dbPath: ':memory:', todayIso: kTestTodayIso, seedDemoIfEmpty: true);
    final horizons = {
      for (final days in const [30, 90, 365]) days: await horizonSnapshot(horizonDays: days),
    };
    final vault = await vaultOverview();
    final ids = <int>{
      for (final stack in vault.stacks)
        for (final card in stack.cards) card.id,
    };
    final details = <int, ItemDetail>{for (final id in ids) id: await getItemDetail(itemId: id)};
    final kits = <(int, ActionKitKindDto), ActionKitDocDto>{};
    for (final detail in details.values) {
      for (final kind in detail.actionKits) {
        kits[(detail.card.id, kind)] = await generateActionKit(itemId: detail.card.id, kind: kind);
      }
    }
    final folder = await Directory.systemTemp.createTemp('faro_fixture_pdf');
    final invoice = File('${folder.path}/fattura.pdf');
    await invoice.writeAsBytes(sampleInvoicePdf());
    final pdfPages = [
      for (final page in const [0, 1]) await renderPdfPage(path: invoice.path, page: page, maxDimension: 800),
    ];
    await folder.delete(recursive: true);
    return _cached = EngineFixtures._(
      horizons: horizons,
      pulse: await pulseOverview(),
      vault: vault,
      preferences: await getPreferences(),
      details: details,
      kits: kits,
      pdfPages: pdfPages,
    );
  }

  HorizonSnapshot horizon([int days = 90]) => horizons[days] ?? horizons[90]!;

  ItemCard card(int id) => details[id]!.card;

  ItemCard cardByTitle(String title) => details.values.firstWhere((d) => d.card.title == title).card;
}

/// Copy of [p] with selected fields replaced (generated DTOs are immutable).
PreferencesDto copyPreferences(
  PreferencesDto p, {
  String? theme,
  String? currency,
  bool? biometricEnabled,
  bool? reduceMotion,
  bool? hapticsEnabled,
  bool? onboardingCompleted,
  bool? notificationsEnabled,
  bool? quietHoursEnabled,
  int? quietStartMinute,
  int? quietEndMinute,
  HolderDto? holder,
}) =>
    PreferencesDto(
      theme: theme ?? p.theme,
      currency: currency ?? p.currency,
      biometricEnabled: biometricEnabled ?? p.biometricEnabled,
      quietHoursEnabled: quietHoursEnabled ?? p.quietHoursEnabled,
      quietStartMinute: quietStartMinute ?? p.quietStartMinute,
      quietEndMinute: quietEndMinute ?? p.quietEndMinute,
      reduceMotion: reduceMotion ?? p.reduceMotion,
      hapticsEnabled: hapticsEnabled ?? p.hapticsEnabled,
      onboardingCompleted: onboardingCompleted ?? p.onboardingCompleted,
      notificationsEnabled: notificationsEnabled ?? p.notificationsEnabled,
      holder: holder ?? p.holder,
    );

/// Loads every bundled font (Plus Jakarta Sans, JetBrains Mono, Lucide icons)
/// so widget tests lay text out with the real metrics instead of the square
/// test glyphs.
Future<void> loadFaroFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List<Object?>;
  for (final family in manifest.cast<Map<String, Object?>>()) {
    final loader = FontLoader(family['family']! as String);
    for (final font in (family['fonts']! as List<Object?>).cast<Map<String, Object?>>()) {
      loader.addFont(rootBundle.load(font['asset']! as String));
    }
    await loader.load();
  }
}
