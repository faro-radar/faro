import 'package:faro/motion/wallet_card_stack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/engine_fixtures.dart';
import '../support/pump_app.dart';

void main() {
  late EngineFixtures fx;
  setUpAll(() async => fx = await EngineFixtures.load());

  testWidgets('Vault shows offline packs and wallet stacks per category', (tester) async {
    await pumpFaroApp(tester, fx, location: '/vault');
    expect(find.text('Travel Pack'), findsOneWidget);
    expect(find.text('2 schede · offline'), findsOneWidget);
    expect(find.text('Emergency Pack'), findsOneWidget);
    expect(find.byType(WalletCardStack), findsWidgets);
    expect(find.text('Documenti'), findsOneWidget);
  });

  testWidgets('search runs through the gateway and lists matches', (tester) async {
    final harness = await pumpFaroApp(tester, fx, location: '/vault');
    await tester.enterText(find.byType(TextField).first, 'sony');
    await pumpFrames(tester, const Duration(milliseconds: 400));
    expect(harness.gateway.calls, contains('search:sony'));
    expect(find.text('Cuffie Sony WH-1000XM6'), findsOneWidget);
  });

  testWidgets('detail shows the asset timeline with year-over-year deltas', (tester) async {
    final rca = fx.cardByTitle('RCA Auto');
    await pumpFaroApp(tester, fx, location: '/item/${rca.id}');
    await pumpFrames(tester, const Duration(milliseconds: 800));
    expect(find.text('RCA Auto'), findsWidgets);
    expect(find.text('RCA-2026-55821'), findsOneWidget, reason: 'copyable policy number');
    await tester.scrollUntilVisible(find.text('TIMELINE STORICA'), 200, scrollable: find.byType(Scrollable).first);
    await pumpFrames(tester, const Duration(milliseconds: 600));
    expect(find.textContaining('-€ 64,00'), findsOneWidget, reason: 'premium renegotiated from € 612 to € 548');
    expect(find.textContaining('attuale'), findsOneWidget);
  });

  testWidgets('Genera Testo Pronto shows the Rust-generated letter', (tester) async {
    final harness = await pumpFaroApp(tester, fx, location: '/item/${fx.cardByTitle('RCA Auto').id}');
    await pumpFrames(tester, const Duration(milliseconds: 800));
    await tester.tap(find.text('Genera Testo Pronto'));
    await pumpFrames(tester, const Duration(milliseconds: 900));
    expect(harness.gateway.calls.any((c) => c.startsWith('actionKit:')), isTrue);
    expect(find.textContaining('170-bis'), findsWidgets);
    await tester.tap(find.text('Condividi'));
    await pumpFrames(tester, const Duration(milliseconds: 300));
    expect(harness.files.sharedTexts.single, contains('Spett.le Prima Assicurazioni'));
  });

  testWidgets('Completa & Registra records the suggested saving', (tester) async {
    final adobe = fx.cardByTitle('Prova Adobe Creative Cloud');
    final harness = await pumpFaroApp(tester, fx, location: '/item/${adobe.id}');
    await pumpFrames(tester, const Duration(milliseconds: 800));
    await tester.tap(find.text('Disdici & Registra'));
    await pumpFrames(tester, const Duration(milliseconds: 700));
    expect(find.textContaining('Prova disdetta prima dell\'addebito'), findsOneWidget);
    await tester.tap(find.text('Completa'));
    await pumpFrames(tester, const Duration(milliseconds: 600));
    expect(harness.gateway.calls, contains('resolve:${adobe.id}:29508'));
    expect(harness.haptics.count('HapticFeedbackType.heavyImpact'), 1);
    await pumpFrames(tester, const Duration(milliseconds: 1600));
    expect(find.text('Risparmio registrato'), findsOneWidget);
    await tester.tap(find.text('Perfetto'));
    await pumpFrames(tester, const Duration(milliseconds: 400));
  });
}
