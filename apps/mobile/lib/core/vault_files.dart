import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// Photos and PDFs attached to the vault.
///
/// The database keeps only the **file name**: on iOS the absolute path of the
/// app container changes at every update, so a stored path would lead nowhere
/// after the first one.
class VaultFiles {
  const VaultFiles(this.directory);

  final Directory directory;

  static final RegExp _separators = RegExp(r'[\\/]');
  static final RegExp _unsafe = RegExp(r'[^A-Za-z0-9._-]+');

  /// Writes [bytes] under a unique name derived from [name] and returns that
  /// name, ready to be stored.
  Future<String> store(String name, List<int> bytes) async {
    final clean = name.split(_separators).last.replaceAll(_unsafe, '_');
    var stored = '${DateTime.now().microsecondsSinceEpoch}_$clean';
    for (var copy = 1; _file(stored).existsSync(); copy++) {
      stored = '${DateTime.now().microsecondsSinceEpoch}-${copy}_$clean';
    }
    await _file(stored).writeAsBytes(bytes, flush: true);
    return stored;
  }

  /// The file behind a stored name, wherever the container lives today.
  File resolve(String stored) => _file(stored.split(_separators).last);

  File _file(String name) => File('${directory.path}${Platform.pathSeparator}$name');
}

final vaultFilesProvider = FutureProvider<VaultFiles>(
  (ref) async => VaultFiles(await ref.watch(fileServiceProvider).vaultDirectory()),
);
