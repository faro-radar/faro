import 'dart:io';

import 'package:faro/core/vault_files.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('faro_vault_files'));
  tearDown(() => root.deleteSync(recursive: true));

  test('a stored name still opens after the app container moved', () async {
    final before = Directory('${root.path}/container-A')..createSync();
    final stored = await VaultFiles(before).store('scontrino.jpg', [1, 2, 3]);
    expect(stored, isNot(contains(RegExp(r'[\\/]'))), reason: 'the database must never hold a path');

    // What iOS does at every app update.
    final after = before.renameSync('${root.path}/container-B');
    expect(VaultFiles(after).resolve(stored).readAsBytesSync(), [1, 2, 3]);
  });

  test('an absolute path from an older version resolves by name', () {
    final files = VaultFiles(root);
    File('${root.path}/ricevuta.png').writeAsBytesSync([9]);
    for (final old in ['/var/mobile/Containers/Data/OLD/Documents/faro_vault/ricevuta.png', r'C:\vecchio\ricevuta.png']) {
      expect(files.resolve(old).existsSync(), isTrue, reason: old);
    }
  });

  test('names are made safe and never collide', () async {
    final files = VaultFiles(root);
    final names = {
      for (var i = 0; i < 20; i++) await files.store('../../Fattura n° 12/2026 (copia).pdf', [i]),
    };
    expect(names, hasLength(20));
    for (final name in names) {
      expect(name, endsWith('.pdf'));
      expect(name, matches(RegExp(r'^[A-Za-z0-9._-]+$')));
      expect(files.resolve(name).parent.path, root.path);
    }
  });
}
