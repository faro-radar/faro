import 'dart:convert';
import 'dart:io';

import 'package:faro/core/services.dart';
import 'package:faro/features/detail/attachment_viewer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/engine_fixtures.dart';
import '../support/pump_app.dart';
import '../support/sample_pdf.dart';

/// 1×1 opaque PNG.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

void main() {
  late EngineFixtures fx;
  setUpAll(() async => fx = await EngineFixtures.load());

  testWidgets('a proof is stored by name, next to its Rust-enhanced copy', (tester) async {
    final harness = await pumpFaroApp(tester, fx, location: '/item/${fx.cardByTitle('Fibra Fastweb').id}');
    await pumpFrames(tester, const Duration(milliseconds: 800));
    harness.files.nextImage = PickedFile(name: 'scontrino negozio.png', bytes: _png);
    await revealCentered(tester, find.text('Aggiungi'));
    await tester.tap(find.text('Aggiungi'));
    await pumpRealIo(tester, () => harness.gateway.attachments.isNotEmpty);

    final attachment = harness.gateway.attachments.single;
    for (final name in [attachment.localPath, attachment.enhancedPath!]) {
      expect(name, isNot(contains(RegExp(r'[\\/]'))), reason: 'no absolute path in the database');
      expect(harness.files.vault!.listSync().map((f) => f.uri.pathSegments.last), contains(name));
    }
    expect(attachment.localPath, endsWith('scontrino_negozio.png'));
    await pumpFrames(tester, const Duration(milliseconds: 300));
  });

  testWidgets('a PDF proof opens page by page and zooms', (tester) async {
    usePhoneSurface(tester);
    final harness = await pumpFaroApp(tester, fx);
    final file = File('${Directory.systemTemp.createTempSync('faro_pdf').path}/fattura.pdf')..writeAsBytesSync(sampleInvoicePdf());
    addTearDown(() => file.parent.deleteSync(recursive: true));

    AttachmentViewer.open(tester.element(find.byType(Scaffold).last), file: file, title: 'Fattura').ignore();
    await pumpFrames(tester, const Duration(milliseconds: 600));
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.bySemanticsLabel('Fattura, pagina 1 di 2'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-320, 0));
    await pumpFrames(tester, const Duration(milliseconds: 700));
    expect(find.text('2 / 2'), findsOneWidget);
    expect(harness.gateway.calls, containsAll(['pdfPage:0', 'pdfPage:1']));

    // Double tap zooms to 2.5×; then dragging pans instead of turning the page.
    final viewer = find.byType(InteractiveViewer).last;
    final centre = tester.getCenter(viewer);
    await tester.tapAt(centre);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(centre);
    await pumpFrames(tester, const Duration(milliseconds: 700));
    final controller = tester.widget<InteractiveViewer>(viewer).transformationController!;
    expect(controller.value.storage[0], closeTo(2.5, 0.01));
    await tester.drag(find.byType(PageView), const Offset(320, 0));
    await pumpFrames(tester, const Duration(milliseconds: 700));
    expect(find.text('2 / 2'), findsOneWidget, reason: 'the page does not turn while zoomed in');

    await tester.tap(find.byTooltip('Condividi'));
    expect(harness.files.sharedFiles.single, file.path);
  });

  testWidgets('a missing file says so instead of failing', (tester) async {
    await pumpFaroApp(tester, fx);
    AttachmentViewer.open(tester.element(find.byType(Scaffold).last), file: File('non-esiste.pdf'), title: 'Fattura').ignore();
    await pumpFrames(tester, const Duration(milliseconds: 500));
    expect(find.text('File non trovato sul dispositivo'), findsOneWidget);
    expect(find.byTooltip('Condividi'), findsNothing);
  });
}
