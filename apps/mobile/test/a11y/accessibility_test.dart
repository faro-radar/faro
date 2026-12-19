import 'package:faro/design_system/aero.dart';
import 'package:faro/design_system/tokens.dart';
import 'package:faro/features/capture/capture_sheet.dart';
import 'package:faro/motion/rolling_number.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/engine_fixtures.dart';
import '../support/pump_app.dart';

void main() {
  late EngineFixtures fx;
  setUpAll(() async => fx = await EngineFixtures.load());
  setUp(() => AeroSkyPainter.debugWorstCaseFlat = true);
  tearDown(() => AeroSkyPainter.debugWorstCaseFlat = false);

  /// Apple HIG 44 pt targets, labelled controls and WCAG AA text contrast.
  Future<void> expectAccessible(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }

  for (final (theme, name) in [('dark', 'Notte'), ('light', 'Cielo')]) {
    group(name, () {
      for (final location in ['/radar', '/vault', '/pulse', '/settings', '/item', '/onboarding']) {
        testWidgets('$location: 44 pt targets, labels and WCAG AA contrast', (tester) async {
          final handle = tester.ensureSemantics();
          await pumpFaroApp(
            tester,
            fx,
            location: location == '/item' ? '/item/${fx.cardByTitle('Fibra Fastweb').id}' : location,
            preferences: copyPreferences(fx.preferences, onboardingCompleted: location != '/onboarding', theme: theme),
          );
          await pumpFrames(tester, const Duration(milliseconds: 1200));
          if (location == '/pulse') {
            // Copy sliding under the dock is faded on purpose: bring the next
            // section clear of it before measuring.
            await revealCentered(tester, find.text('PER CATEGORIA'));
          }
          await expectAccessible(tester);
          handle.dispose();
        });
      }

      testWidgets('Magic Capture: 44 pt targets, labels and WCAG AA contrast on every tab', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpFaroApp(tester, fx, preferences: copyPreferences(fx.preferences, onboardingCompleted: true, theme: theme));
        await tester.tap(find.bySemanticsLabel('Aggiungi una scadenza'));
        await pumpFrames(tester, const Duration(milliseconds: 900));
        await expectAccessible(tester);
        await tester.enterText(find.byType(TextField).first, 'Fibra Fastweb 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg');
        await pumpFrames(tester, const Duration(milliseconds: 900));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        // Chips, preview and buttons. The input itself mixes several highlight
        // tints, which the histogram heuristic cannot separate: its colours are
        // covered by the ink table below.
        final results = find.descendant(of: find.byType(WriteTab), matching: find.byType(Text)).hitTestable();
        expect(results.evaluate().length, greaterThan(10));
        await expectLater(tester, meetsGuideline(CustomMinimumContrastGuideline(finder: results)));
        for (final tab in ['Scansiona', 'Modelli']) {
          await tester.tap(find.text(tab));
          await pumpFrames(tester, const Duration(milliseconds: 900));
          await expectAccessible(tester);
        }
        handle.dispose();
      });
    });
  }

  test('every accent has a text-safe ink on every surface of both themes', () {
    for (final palette in [FaroPalette.aeroNight, FaroPalette.aeroDay]) {
      final accents = {
        'beacon': palette.beacon,
        'statusCalm': palette.statusCalm,
        'statusApproaching': palette.statusApproaching,
        'statusActionWindow': palette.statusActionWindow,
        'statusUrgent': palette.statusUrgent,
        'identity': FaroCategoryColors.identity,
        'warranty': FaroCategoryColors.warranty,
        'subscription': FaroCategoryColors.subscription,
        'contract': FaroCategoryColors.contract,
        'vehicle': FaroCategoryColors.vehicle,
        'home': FaroCategoryColors.home,
        'health': FaroCategoryColors.health,
      };
      for (final MapEntry(key: name, value: accent) in accents.entries) {
        for (final surface in [palette.bgPrimary, palette.bgElevated1, palette.bgElevated2, palette.tintedSurface(accent), palette.hazedSky]) {
          expect(contrastRatio(palette.ink(accent), surface), greaterThanOrEqualTo(4.5), reason: '$name on $surface (dark: ${palette.isDark})');
        }
      }
      for (final surface in [palette.bgPrimary, palette.bgElevated1, palette.bgElevated2]) {
        expect(contrastRatio(palette.textPrimary, surface), greaterThanOrEqualTo(7), reason: 'primary text is AAA');
        expect(contrastRatio(palette.textSecondary, surface), greaterThanOrEqualTo(4.5));
      }
      // Headers and captions also sit straight on the sky: every stop, and the
      // stop the widget tests paint flat, must hold AA.
      final glass = Color.alphaBlend(palette.bgGlass, AeroSkyPainter.worstStop(palette));
      for (final sky in [palette.skyTop, palette.skyMid, palette.skyBottom, glass]) {
        expect(contrastRatio(palette.textSecondary, sky), greaterThanOrEqualTo(4.5), reason: 'secondary text on sky $sky');
        expect(contrastRatio(palette.textPrimary, sky), greaterThanOrEqualTo(7), reason: 'primary text on sky $sky');
        expect(contrastRatio(palette.textSecondary, sky), greaterThanOrEqualTo(contrastRatio(palette.textSecondary, AeroSkyPainter.worstStop(palette)) - 0.001));
      }
      expect(contrastRatio(palette.onBeacon, palette.beacon), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(palette.onCalm, palette.statusCalm), greaterThanOrEqualTo(4.5));
    }
  });

  testWidgets('OS reduced motion turns odometers into instant updates', (tester) async {
    var text = '12';
    late StateSetter set;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: StatefulBuilder(
              builder: (context, setState) {
                set = setState;
                return RollingNumber(text: text, style: const TextStyle(fontSize: 20));
              },
            ),
          ),
        ),
      ),
    );
    set(() => text = '47');
    await tester.pump();
    final transforms = tester.widgetList<Transform>(find.byType(Transform)).toList();
    // With reduced motion each column is already at its final digit.
    final offsets = transforms.map((t) => t.transform.getTranslation().y).toList();
    final lineHeight = tester.getSize(find.byType(RollingNumber)).height;
    expect(offsets[0], closeTo(-4 * lineHeight, 0.5));
    expect(offsets[1], closeTo(-7 * lineHeight, 0.5));
  });

  testWidgets('in-app "Riduci Movimento" disables the radar beam ticker', (tester) async {
    await pumpFaroApp(tester, fx, preferences: copyPreferences(fx.preferences, onboardingCompleted: true, reduceMotion: true));
    await pumpFrames(tester, const Duration(milliseconds: 300));
    expect(tester.binding.transientCallbackCount, lessThanOrEqualTo(1), reason: 'no repeating radar animation when motion is reduced');
  });
}
