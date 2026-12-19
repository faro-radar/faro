import 'package:faro/features/radar/radar_card.dart';
import 'package:faro/features/radar/radar_screen.dart';
import 'package:faro/motion/horizon_radar.dart';
import 'package:faro/motion/swipeable_radar_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/engine_fixtures.dart';
import '../support/pump_app.dart';

void main() {
  late EngineFixtures fx;
  setUpAll(() async => fx = await EngineFixtures.load());

  testWidgets('leads with the most pressing deadline computed by Rust', (tester) async {
    await pumpFaroApp(tester, fx);
    expect(find.text('Radar'), findsWidgets);
    expect(find.text('1 Azione Urgente'), findsWidgets);
    // The next-deadline card shows the urgent trial, its days and what to do.
    final next = find.byType(NextUpCard);
    expect(find.descendant(of: next, matching: find.text('Prova Adobe Creative Cloud')), findsOneWidget);
    expect(find.descendant(of: next, matching: find.text('La prova termina domani')), findsOneWidget);
    expect(find.descendant(of: next, matching: find.text('Vedi cosa fare')), findsOneWidget);
    expect(find.descendant(of: next, matching: find.byType(HorizonRadarCanvas)), findsOneWidget);
    // Plain counts: 1 urgent + 5 open windows to do.
    expect(find.text('da fare'), findsOneWidget);
    expect(find.text('DA FARE ORA'), findsOneWidget);
    final firstRow = tester.widget<RadarRow>(find.byType(RadarRow).first);
    expect(firstRow.card.title, 'Prova Adobe Creative Cloud');
  });

  testWidgets('the card opens the detail of that deadline', (tester) async {
    await pumpFaroApp(tester, fx);
    await tester.tap(find.text('Vedi cosa fare'));
    await pumpFrames(tester, const Duration(milliseconds: 800));
    expect(find.text('Scrivi la lettera'), findsOneWidget);
  });

  testWidgets('scrolling turns the large title into a glass bar', (tester) async {
    await pumpFaroApp(tester, fx);
    Finder bar() => find.byWidgetPredicate((w) => w is Opacity && w.child is ClipRect);
    expect(bar(), findsNothing, reason: 'no bar over the large title');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -220));
    await pumpFrames(tester, const Duration(milliseconds: 200));
    expect(tester.widget<Opacity>(bar()).opacity, 1);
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
    final titles = tester.widgetList<RadarRow>(find.byType(RadarRow)).map((c) => c.card.spaceName).toSet();
    expect(titles, {'Auto & Moto'});
    expect(find.byType(SwipeableRadarCard).evaluate().length, lessThan(before));
  });

  testWidgets('tapping a card opens the detail with a Hero flight', (tester) async {
    await pumpFaroApp(tester, fx);
    await revealCentered(tester, find.text('Fibra Fastweb'));
    await tester.tap(find.text('Fibra Fastweb'));
    await pumpFrames(tester, const Duration(milliseconds: 800));
    expect(find.text('Aumento di prezzo: da € 24,90 a € 39,90 il ${fx.cardByTitle('Fibra Fastweb').dueLabel} · € 180,00 l\'anno se non agisci'), findsOneWidget);
    expect(find.text('Scrivi la lettera'), findsOneWidget);
  });
}
