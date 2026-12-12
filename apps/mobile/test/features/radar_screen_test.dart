import 'package:faro/features/radar/radar_card.dart';
import 'package:faro/motion/horizon_radar.dart';
import 'package:faro/motion/swipeable_radar_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/engine_fixtures.dart';
import '../support/pump_app.dart';

void main() {
  late EngineFixtures fx;
  setUpAll(() async => fx = await EngineFixtures.load());

  testWidgets('renders the Living Horizon computed by Rust', (tester) async {
    await pumpFaroApp(tester, fx);
    expect(find.text('1 Azione Urgente'), findsWidgets);
    expect(find.textContaining('5 finestre aperte'), findsOneWidget);
    expect(find.text('FINESTRA APERTA — AGISCI ORA'), findsOneWidget);
    expect(find.byType(HorizonRadarCanvas), findsOneWidget);
    // The urgent trial is the first card of the Act-Now section.
    final firstCard = tester.widget<RadarCard>(find.byType(RadarCard).first);
    expect(firstCard.card.title, 'Prova Adobe Creative Cloud');
    expect(find.text('La prova termina domani'), findsOneWidget);
  });

  testWidgets('scrolling collapses the header without rebuilding the list', (tester) async {
    await pumpFaroApp(tester, fx);
    final canvas = find.byType(HorizonRadarCanvas);
    final expanded = tester.getSize(canvas).height;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -220));
    await pumpFrames(tester, const Duration(milliseconds: 200));
    final collapsed = tester.getSize(canvas).height;
    expect(expanded - collapsed, closeTo(300 - 132, 2), reason: 'uCollapse drives the header from 300 to 132 px');
  });

  testWidgets('horizon range selector re-subscribes to the Rust stream', (tester) async {
    final harness = await pumpFaroApp(tester, fx);
    expect(harness.gateway.calls, contains('watchHorizon:90'));
    await tester.tap(find.text('1 Anno'));
    await pumpFrames(tester, const Duration(milliseconds: 200));
    expect(harness.gateway.calls, contains('watchHorizon:365'));
  });

  testWidgets('swipe right renews a recurring item, swipe left snoozes +3g', (tester) async {
    final harness = await pumpFaroApp(tester, fx);
    final adobe = fx.cardByTitle('Prova Adobe Creative Cloud');
    final card = find.byKey(ValueKey('swipe-${adobe.id}'));
    expect(card, findsOneWidget);

    var gesture = await tester.startGesture(tester.getCenter(card));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(14, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await gesture.up();
    await pumpFrames(tester, const Duration(milliseconds: 600));
    expect(harness.gateway.calls, contains('renew:${adobe.id}:null'));

    gesture = await tester.startGesture(tester.getCenter(card));
    for (var i = 0; i < 16; i++) {
      await gesture.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await gesture.up();
    await pumpFrames(tester, const Duration(milliseconds: 600));
    expect(harness.gateway.calls, contains('snooze:${adobe.id}:3'));
    expect(find.textContaining('posticipato di 3 giorni'), findsOneWidget);
    expect(harness.haptics.count('HapticFeedbackType.mediumImpact'), greaterThanOrEqualTo(1));
    await pumpFrames(tester, const Duration(seconds: 5));
  });

  testWidgets('space filter keeps only the selected space', (tester) async {
    await pumpFaroApp(tester, fx);
    final before = find.byType(SwipeableRadarCard).evaluate().length;
    await tester.tap(find.text('Auto & Moto'));
    await pumpFrames(tester, const Duration(milliseconds: 300));
    final titles = tester.widgetList<RadarCard>(find.byType(RadarCard)).map((c) => c.card.spaceName).toSet();
    expect(titles, {'Auto & Moto'});
    expect(find.byType(SwipeableRadarCard).evaluate().length, lessThan(before));
  });

  testWidgets('tapping a card opens the detail with a Hero flight', (tester) async {
    await pumpFaroApp(tester, fx);
    await tester.scrollUntilVisible(find.text('Fibra Fastweb'), 200, scrollable: find.byType(Scrollable).first);
    await pumpFrames(tester, const Duration(milliseconds: 200));
    await tester.tap(find.text('Fibra Fastweb'));
    await pumpFrames(tester, const Duration(milliseconds: 800));
    expect(find.text('Promo Cliff: da € 24,90 a € 39,90 il ${fx.cardByTitle('Fibra Fastweb').dueLabel} · € 180,00 l\'anno se non agisci'), findsOneWidget);
    expect(find.text('Genera Testo Pronto'), findsOneWidget);
  });
}
