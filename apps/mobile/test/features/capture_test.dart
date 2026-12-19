import 'package:faro/features/capture/capture_sheet.dart';
import 'package:faro/features/capture/item_form.dart';
import 'package:faro/features/capture/templates_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/engine_fixtures.dart';
import '../support/pump_app.dart';

void main() {
  late EngineFixtures fx;
  setUpAll(() async => fx = await EngineFixtures.load());

  Future<void> openCapture(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Aggiungi una scadenza'));
    await pumpFrames(tester, const Duration(milliseconds: 900));
    expect(find.text('Aggiungi'), findsOneWidget);
  }

  testWidgets('the + FAB morphs into the Magic Capture sheet and back', (tester) async {
    final harness = await pumpFaroApp(tester, fx);
    await openCapture(tester);
    expect(harness.haptics.count('HapticFeedbackType.mediumImpact'), 1);
    await tester.tap(find.byTooltip('Chiudi'));
    await pumpFrames(tester, const Duration(milliseconds: 900));
    expect(find.text('Aggiungi'), findsNothing);
  });

  testWidgets('typing lights up chips from the real Rust parser and saves', (tester) async {
    final harness = await pumpFaroApp(tester, fx);
    await openCapture(tester);
    await tester.enterText(
      find.byType(TextField).first,
      'Fibra Fastweb 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg',
    );
    await pumpFrames(tester, const Duration(milliseconds: 700));
    for (final label in ['Fibra Fastweb', '€ 24,90', 'Poi € 39,90', 'Scadenza 15 nov 2027', 'Preavviso 30 gg', 'Fastweb']) {
      expect(find.text(label), findsWidgets, reason: 'chip "$label"');
    }
    expect(find.textContaining('Riconosciuto sul telefono · sicuro al'), findsOneWidget);
    final state = tester.state<WriteTabState>(find.byType(WriteTab));
    expect(state.parsed?.dueDate, '2027-11-15');
    expect(harness.haptics.count('HapticFeedbackType.selectionClick'), greaterThanOrEqualTo(1));

    await tester.tap(find.text('Salva'));
    await pumpFrames(tester, const Duration(milliseconds: 900));
    expect(harness.gateway.created, hasLength(1));
    final input = harness.gateway.created.single;
    expect(input.title, 'Fibra Fastweb');
    expect(input.dueDate, '2027-11-15');
    expect(input.amountCents, 2490);
    expect(input.postPromoAmountCents, 3990);
    expect(input.isPromoCliff, isTrue);
    expect(input.noticePeriodDays, 30);
    await pumpFrames(tester, const Duration(seconds: 5));
  });

  testWidgets('example phrases are one tap away', (tester) async {
    await pumpFaroApp(tester, fx);
    await openCapture(tester);
    await tester.tap(find.text(captureExamples[1]));
    await pumpFrames(tester, const Duration(milliseconds: 600));
    expect(find.text('Scadenza 18 ago 2027'), findsOneWidget);
    expect(find.textContaining('Preavviso 180 gg'), findsOneWidget);
  });

  testWidgets('28 blueprints are searchable and open a pre-filled form', (tester) async {
    await pumpFaroApp(tester, fx);
    await openCapture(tester);
    await tester.tap(find.text('Modelli'));
    await pumpFrames(tester, const Duration(milliseconds: 500));
    expect(find.text('28 MODELLI'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'rca');
    await pumpFrames(tester, const Duration(milliseconds: 300));
    expect(find.text('1 MODELLO'), findsOneWidget);
    // The Radar row of the same name stays built under the sheet.
    await tester.tap(find.descendant(of: find.byType(TemplatesTab), matching: find.text('RCA Auto')));
    await pumpFrames(tester, const Duration(milliseconds: 900));
    expect(find.text('Nuova scadenza'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(ItemFormSheet), matching: find.textContaining('art. 170-bis CAP')),
      findsOneWidget,
    );
  });
}
