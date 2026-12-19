import 'dart:io';


import 'package:faro/rust_bridge/api/capture.dart';
import 'package:faro/rust_bridge/api/engine.dart';
import 'package:faro/rust_bridge/api/pulse.dart';
import 'package:faro/rust_bridge/api/settings.dart';
import 'package:faro/rust_bridge/api/types.dart';
import 'package:faro/rust_bridge/api/vault.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/native_library.dart';
import '../support/sample_pdf.dart';

/// These tests execute the generated Dart glue against the real native
/// `faro_ffi` library: the FFI boundary itself is under test here.
void main() {
  setUpAll(() async {
    await initRustForTests();
    final info = await initEngine(
      dbPath: ':memory:',
      todayIso: '2026-12-12',
      seedDemoIfEmpty: true,
    );
    expect(info.seededDemo, isTrue);
  });

  test('engine boots with the versioned schema and the 12 demo items', () async {
    expect(engineVersion(), isNotEmpty);
    final summary = await dataSummary();
    expect(summary.items, 12);
    expect(summary.spaces, 6);
  });

  test('horizon snapshot carries Rust-computed state and packed radar nodes', () async {
    final snapshot = await horizonSnapshot(horizonDays: 90);
    expect(snapshot.headline, '1 Azione Urgente');
    expect(snapshot.tone, HorizonStatusDto.urgent);
    expect(snapshot.radarNodes.length, snapshot.radarItemIds.length * 4);
    for (final card in snapshot.actNow) {
      expect(card.progressRatio, inInclusiveRange(0, 1));
      expect(card.actionZoneStartRatio, inInclusiveRange(0, 1));
    }
  });

  test('NLP parse is a synchronous FFI call returning UTF-16 spans', () {
    const text = 'Fibra Fastweb 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg';
    final parsed = parseSmartInput(text: text, todayIso: '2026-12-12');
    expect(parsed.dueDate, '2027-11-15');
    expect(parsed.amountCents, 2490);
    expect(parsed.postPromoAmountCents, 3990);
    final promo = parsed.spans.firstWhere((s) => s.kind == SpanKindDto.promoAmount);
    expect(text.substring(promo.start, promo.end), 'sale a 39,90€');
    expect(parsed.parseMicros.isFinite && parsed.parseMicros >= 0, isTrue);
  });

  test('watchHorizon pushes a fresh snapshot after a mutation', () async {
    final updates = <HorizonSnapshot>[];
    final subscription = watchHorizon(subscriptionId: 41, horizonDays: 90).listen(updates.add);
    addTearDown(() async {
      // Dropping the Rust-side sink closes the Dart stream, so cancel completes.
      await unwatch(subscriptionId: 41);
      await subscription.cancel();
    });
    // Rust pushes from its own thread: wait for the event, not for a fixed
    // number of microtask turns.
    Future<void> until(bool Function() ok) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!ok() && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    await until(() => updates.isNotEmpty);
    expect(updates, isNotEmpty);
    final before = updates.last.actNow.length + updates.last.upcoming.length;
    final seen = updates.length;

    final input = captureToInput(
      text: 'Prova gratuita Canva 14 giorni poi 11,99€',
      spaceId: updates.last.spaces.first.id,
      todayIso: '2026-12-12',
    );
    expect(input, isNotNull);
    await createItem(input: input!);
    await until(() => updates.length > seen);
    final after = updates.last.actNow.length + updates.last.upcoming.length;
    expect(after, before + 1);
  });

  test('pulse projects 12 months with heavy months and a Float32 series', () async {
    final pulse = await pulseOverview();
    expect(pulse.months, hasLength(12));
    expect(pulse.monthTotals, hasLength(12));
    expect(pulse.months.where((m) => m.isHeavy), isNotEmpty);
    expect(pulse.savedThisYearCents, greaterThan(0));
  });

  test('encrypted backup round-trips through Argon2id + AES-256-GCM', () async {
    final sealed = await exportBackup(passphrase: 'una passphrase lunga');
    final info = await inspectBackup(json: sealed);
    expect(info.encrypted, isTrue);
    expect(info.kdfMemoryKib, 19456);
    await expectLater(
      importBackup(json: sealed, passphrase: 'passphrase sbagliata'),
      throwsA(anything),
    );
    final restored = await importBackup(json: sealed, passphrase: 'una passphrase lunga');
    expect(restored.items, greaterThanOrEqualTo(12));
  });

  test('PDF pages are rasterized in Rust, errors included', () async {
    final folder = await Directory.systemTemp.createTemp('faro_bridge_pdf');
    addTearDown(() => folder.delete(recursive: true));
    final invoice = File('${folder.path}/fattura.pdf');
    await invoice.writeAsBytes(sampleInvoicePdf());

    final page = await renderPdfPage(path: invoice.path, page: 0, maxDimension: 842);
    expect((page.width, page.height, page.pageCount), (595, 842, 2));
    expect(page.bytes.take(4), [0x89, 0x50, 0x4E, 0x47], reason: 'PNG signature');

    await expectLater(renderPdfPage(path: invoice.path, page: 7, maxDimension: 842), throwsA(anything));
    await invoice.writeAsString('non è un PDF');
    await expectLater(renderPdfPage(path: invoice.path, page: 0, maxDimension: 842), throwsA(anything));
    await expectLater(renderPdfPage(path: '${folder.path}/manca.pdf', page: 0, maxDimension: 842), throwsA(anything));
  });
}
