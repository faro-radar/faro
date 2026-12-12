import 'dart:io';

import 'package:faro/design_system/tokens.dart';
import 'package:faro/motion/interactive_charts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/engine_fixtures.dart';
import '../support/pump_app.dart';

void main() {
  late EngineFixtures fx;
  setUpAll(() async => fx = await EngineFixtures.load());

  testWidgets('Pulse shows KPIs and starts on the heaviest month', (tester) async {
    await pumpFaroApp(tester, fx, location: '/pulse');
    await pumpFrames(tester, const Duration(milliseconds: 1200));
    expect(find.text('COSTO MENSILE'), findsOneWidget);
    expect(find.text('TOTALE 12 MESI'), findsOneWidget);
    expect(find.text('MESI PESANTI'), findsOneWidget);
    final chart = tester.widget<InteractiveHeavyMonthsChart>(find.byType(InteractiveHeavyMonthsChart));
    final heaviest = fx.pulse.months.indexWhere(
      (m) => m.totalCents == fx.pulse.months.map((e) => e.totalCents).reduce((a, b) => a > b ? a : b),
    );
    expect(chart.selected, heaviest);
    expect(find.text('Mese pesante'), findsOneWidget);
  });

  testWidgets('scrubbing the chart moves the crosshair with selection haptics', (tester) async {
    final harness = await pumpFaroApp(tester, fx, location: '/pulse');
    await pumpFrames(tester, const Duration(milliseconds: 1200));
    final chart = find.byType(InteractiveHeavyMonthsChart);
    final box = tester.getRect(chart);
    final gesture = await tester.startGesture(Offset(box.left + 4, box.center.dy));
    for (var i = 0; i < 24; i++) {
      await gesture.moveBy(Offset(box.width / 24, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await pumpFrames(tester, const Duration(milliseconds: 200));
    expect(harness.haptics.count('HapticFeedbackType.selectionClick'), greaterThanOrEqualTo(6));
  });

  testWidgets('theme switch to Warm Alabaster persists through Rust preferences', (tester) async {
    final harness = await pumpFaroApp(tester, fx, location: '/settings');
    expect(FaroPalette.of(tester.element(find.text('Impostazioni').first)).isDark, isTrue);
    await tester.tap(find.text('Warm Alabaster'));
    await pumpFrames(tester, const Duration(milliseconds: 600));
    expect(harness.gateway.preferenceWrites['theme'], 'light');
    expect(FaroPalette.of(tester.element(find.text('Impostazioni').first)).isDark, isFalse);
  });

  testWidgets('reduce motion and haptics toggles are stored', (tester) async {
    final harness = await pumpFaroApp(tester, fx, location: '/settings');
    await revealCentered(tester, find.text('Riduci Movimento'));
    await tester.tap(find.text('Riduci Movimento'));
    await pumpFrames(tester, const Duration(milliseconds: 300));
    expect(harness.gateway.preferenceWrites['reduceMotion'], isTrue);
    await tester.tap(find.text('Aptica'));
    await pumpFrames(tester, const Duration(milliseconds: 300));
    expect(harness.gateway.preferenceWrites['hapticsEnabled'], isFalse);
  });

  testWidgets('encrypted export asks for a confirmed passphrase and shares the file', (tester) async {
    final harness = await pumpFaroApp(tester, fx, location: '/settings');
    await revealCentered(tester, find.text('Esporta backup cifrato'));
    await tester.tap(find.text('Esporta backup cifrato'));
    await pumpFrames(tester, const Duration(milliseconds: 400));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'passphrase-lunga');
    await tester.enterText(fields.at(1), 'diversa-davvero');
    await tester.tap(find.text('OK'));
    await pumpFrames(tester, const Duration(milliseconds: 200));
    expect(find.text('Le passphrase non coincidono'), findsOneWidget);
    await tester.enterText(fields.at(1), 'passphrase-lunga');
    await tester.tap(find.text('OK'));
    await pumpRealIo(tester, () => harness.files.sharedFiles.isNotEmpty);
    expect(harness.gateway.calls, contains('exportBackup:sealed'));
    expect(harness.files.sharedFiles.single, endsWith('.faro.json'));
    expect(File(harness.files.sharedFiles.single).readAsStringSync(), contains('faro-backup-encrypted'));
    await pumpFrames(tester, const Duration(milliseconds: 300));
  });
}
