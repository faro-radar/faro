import 'package:faro/motion/rolling_number.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/engine_fixtures.dart';
import '../support/pump_app.dart';

void main() {
  late EngineFixtures fx;
  setUpAll(() async => fx = await EngineFixtures.load());

  for (final location in ['/radar', '/vault', '/pulse', '/settings']) {
    testWidgets('$location meets tap-target and labelling guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpFaroApp(tester, fx, location: location);
      await pumpFrames(tester, const Duration(milliseconds: 900));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  }

  testWidgets('radar text meets WCAG contrast in Obsidian Studio', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpFaroApp(tester, fx);
    await pumpFrames(tester, const Duration(milliseconds: 900));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('radar text meets WCAG contrast in Warm Alabaster', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpFaroApp(tester, fx, preferences: copyPreferences(fx.preferences, onboardingCompleted: true, theme: 'light'));
    await pumpFrames(tester, const Duration(milliseconds: 900));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('OS reduced motion turns odometers into instant updates', (tester) async {
    var text = '12';
    late StateSetter set;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: StatefulBuilder(
            builder: (context, setState) {
              set = setState;
              return RollingNumber(text: text, style: const TextStyle(fontSize: 20));
            },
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
