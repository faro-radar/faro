// Renders the real app (Rust engine, shaders and fonts included) to PNG:
//   flutter test tool/screenshots_test.dart
// Output: build/screenshots/<theme>-<screen>.png at 2x.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/engine_fixtures.dart';
import '../test/support/pump_app.dart';

void main() {
  late EngineFixtures fx;
  setUpAll(() async => fx = await EngineFixtures.load());

  Future<void> shoot(WidgetTester tester, String name) async {
    final view = tester.binding.renderViews.single;
    final layer = view.debugLayer! as OffsetLayer;
    await tester.runAsync(() async {
      final image = await layer.toImage(view.paintBounds, pixelRatio: 2 / tester.view.devicePixelRatio);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final file = File('build/screenshots/$name.png')..parent.createSync(recursive: true);
      file.writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  for (final theme in ['dark', 'light']) {
    testWidgets('$theme screens', (tester) async {
      // Real blurred shadows instead of the solid test placeholders.
      debugDisableShadows = false;
      final prefs = copyPreferences(fx.preferences, onboardingCompleted: true, theme: theme);
      for (final location in ['/radar', '/vault', '/pulse', '/settings']) {
        await pumpFaroApp(tester, fx, location: location, preferences: prefs);
        await pumpFrames(tester, const Duration(milliseconds: 1600));
        await shoot(tester, '$theme-${location.substring(1)}');
        if (location == '/radar') {
          await tester.drag(find.byType(Scrollable).first, const Offset(0, -420));
          await pumpFrames(tester, const Duration(milliseconds: 600));
          await shoot(tester, '$theme-radar-scrolled');
          final card = find.byKey(ValueKey('swipe-${fx.cardByTitle('Fibra Fastweb').id}'));
          await revealCentered(tester, card);
          final gesture = await tester.startGesture(tester.getCenter(card));
          for (var i = 0; i < 15; i++) {
            await gesture.moveBy(const Offset(-10, 0));
            await tester.pump(const Duration(milliseconds: 16));
          }
          await pumpFrames(tester, const Duration(milliseconds: 300));
          await shoot(tester, '$theme-radar-snooze');
          await gesture.moveBy(const Offset(300, 0));
          await pumpFrames(tester, const Duration(milliseconds: 300));
          await shoot(tester, '$theme-radar-commit');
          await gesture.moveBy(const Offset(-150, 0));
          await gesture.up();
          await pumpFrames(tester, const Duration(milliseconds: 600));
        }
        if (location == '/vault') {
          await tester.tap(find.text('Documenti'));
          await pumpFrames(tester, const Duration(milliseconds: 900));
          await shoot(tester, '$theme-vault-open');
        }
        if (location == '/pulse') {
          await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
          await pumpFrames(tester, const Duration(milliseconds: 600));
          await shoot(tester, '$theme-pulse-scrolled');
        }
        await tester.pumpWidget(const SizedBox());
      }

      await pumpFaroApp(tester, fx, location: '/item/${fx.cardByTitle('Fibra Fastweb').id}', preferences: prefs);
      await pumpFrames(tester, const Duration(milliseconds: 1600));
      await shoot(tester, '$theme-detail');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -520));
      await pumpFrames(tester, const Duration(milliseconds: 600));
      await shoot(tester, '$theme-detail-scrolled');
      await tester.pumpWidget(const SizedBox());

      await pumpFaroApp(tester, fx, location: '/item/${fx.cardByTitle('RCA Auto').id}', preferences: prefs);
      await pumpFrames(tester, const Duration(milliseconds: 1600));
      await tester.tap(find.text('Genera Testo Pronto'));
      await pumpFrames(tester, const Duration(milliseconds: 900));
      await shoot(tester, '$theme-action-kit');
      await tester.pumpWidget(const SizedBox());

      await pumpFaroApp(tester, fx, preferences: prefs);
      await tester.tap(find.bySemanticsLabel('Apri Magic Capture'));
      await pumpFrames(tester, const Duration(milliseconds: 900));
      await shoot(tester, '$theme-capture-empty');
      await tester.enterText(find.byType(TextField).first, 'Fibra Fastweb 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg');
      await pumpFrames(tester, const Duration(milliseconds: 900));
      await shoot(tester, '$theme-capture-write');
      for (final tab in ['Scansiona', 'Template']) {
        await tester.tap(find.text(tab));
        await pumpFrames(tester, const Duration(milliseconds: 900));
        await shoot(tester, '$theme-capture-${tab.toLowerCase()}');
      }
      await tester.pumpWidget(const SizedBox());

      await pumpFaroApp(tester, fx, location: '/onboarding', preferences: copyPreferences(fx.preferences, onboardingCompleted: false, theme: theme));
      await pumpFrames(tester, const Duration(milliseconds: 1200));
      await shoot(tester, '$theme-onboarding-1');
      for (final page in [2, 3]) {
        await tester.tap(find.text('Avanti'));
        await pumpFrames(tester, const Duration(milliseconds: 1200));
        await shoot(tester, '$theme-onboarding-$page');
      }
      debugDisableShadows = true;
    });
  }
}
