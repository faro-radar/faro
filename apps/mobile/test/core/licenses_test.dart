import 'dart:io';

import 'package:faro/core/licenses.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fonts and every linked Rust crate ship their licence', () async {
    final entries = await bundledLicenses().toList();
    final packages = {for (final entry in entries) ...entry.packages};
    expect(packages, containsAll(['Plus Jakarta Sans', 'JetBrains Mono', 'rusqlite (Rust)', 'argon2 (Rust)', 'hayro (Rust)']));

    // Nothing in the list that Cargo does not know, versions aside.
    final locked = RegExp(r'^name = "(.+)"$', multiLine: true)
        .allMatches(File('../../Cargo.lock').readAsStringSync())
        .map((match) => '${match[1]} (Rust)')
        .toSet();
    expect(packages.where((name) => name.endsWith('(Rust)')).toSet().difference(locked), isEmpty);
  });

  test('the fonts and tables embedded by the PDF engine are credited', () async {
    final entries = await bundledLicenses().toList();
    for (final (package, holder) in const [('hayro-font (Rust)', 'PDFium Authors'), ('hayro-cmap (Rust)', 'Adobe')]) {
      final texts = [
        for (final entry in entries)
          if (entry.packages.contains(package)) entry.paragraphs.map((paragraph) => paragraph.text).join(' '),
      ];
      expect(texts, contains(allOf(contains(holder), contains('Redistributions in binary form'))), reason: package);
    }
  });
}
