import 'package:faro/features/pulse/pulse_screen.dart';
import 'package:faro/features/radar/radar_screen.dart';
import 'package:faro/features/settings/settings_screen.dart';
import 'package:faro/features/vault/vault_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/engine_fixtures.dart';
import '../support/pump_app.dart';

void main() {
  late EngineFixtures fx;
  setUpAll(() async => fx = await EngineFixtures.load());

  testWidgets('onboarding: 3 slides, "Parti da zero" clears the demo', (tester) async {
    final harness = await pumpFaroApp(
      tester,
      fx,
      location: '/onboarding',
      preferences: copyPreferences(fx.preferences, onboardingCompleted: false),
    );
    expect(find.text('Illumina ciò che conta,\nprima che scada.'), findsOneWidget);
    await tester.tap(find.text('Avanti'));
    await pumpFrames(tester, const Duration(milliseconds: 600));
    expect(find.text('Finestre d\'Azione,\nnon promemoria.'), findsOneWidget);
    await tester.tap(find.text('Avanti'));
    await pumpFrames(tester, const Duration(milliseconds: 600));
    expect(find.text('100% tuo.\n100% locale.'), findsOneWidget);
    await tester.tap(find.text('Consenti').first);
    await pumpFrames(tester, const Duration(milliseconds: 200));
    expect(harness.gateway.preferenceWrites['notificationsEnabled'], isTrue);
    await tester.tap(find.text('Parti da zero'));
    await pumpFrames(tester, const Duration(milliseconds: 800));
    expect(harness.gateway.calls, contains('clearAll'));
    expect(harness.gateway.preferenceWrites['onboardingCompleted'], isTrue);
    expect(find.byType(RadarScreen), findsOneWidget);
  });

  testWidgets('onboarding can be skipped keeping the 12 demo items', (tester) async {
    final harness = await pumpFaroApp(
      tester,
      fx,
      location: '/onboarding',
      preferences: copyPreferences(fx.preferences, onboardingCompleted: false),
    );
    await tester.tap(find.text('Salta'));
    await pumpFrames(tester, const Duration(milliseconds: 800));
    expect(harness.gateway.calls, isNot(contains('clearAll')));
    expect(find.byType(RadarScreen), findsOneWidget);
  });

  testWidgets('the floating dock switches between the four tabs', (tester) async {
    final harness = await pumpFaroApp(tester, fx);
    await tester.tap(find.bySemanticsLabel('Archivio'));
    await pumpFrames(tester, const Duration(milliseconds: 500));
    expect(find.byType(VaultScreen), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Spese'));
    await pumpFrames(tester, const Duration(milliseconds: 500));
    expect(find.byType(PulseScreen), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Impostazioni'));
    await pumpFrames(tester, const Duration(milliseconds: 500));
    expect(find.byType(SettingsScreen), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Radar'));
    await pumpFrames(tester, const Duration(milliseconds: 500));
    expect(find.byType(RadarScreen), findsOneWidget);
    expect(harness.haptics.count('HapticFeedbackType.selectionClick'), greaterThanOrEqualTo(4));
  });
}
