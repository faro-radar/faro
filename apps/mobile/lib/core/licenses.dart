import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Licences that Flutter cannot find by itself, shown in
/// Impostazioni → Licenze open source.
void registerBundledLicenses() => LicenseRegistry.addLicense(bundledLicenses);

/// The bundled fonts (SIL Open Font License) and the Rust crates linked into
/// the engine, as collected by `scripts/rust-licenses.mjs`. Both ask to ship
/// their text with the app.
Stream<LicenseEntry> bundledLicenses() async* {
  for (final (font, file) in const [
    ('Plus Jakarta Sans', 'OFL-PlusJakartaSans.txt'),
    ('JetBrains Mono', 'OFL-JetBrainsMono.txt'),
  ]) {
    yield LicenseEntryWithLineBreaks([font], await rootBundle.loadString('assets/fonts/$file'));
  }
  final crates = jsonDecode(await rootBundle.loadString('assets/licenses/rust.json')) as List<dynamic>;
  for (final entry in crates.cast<Map<String, dynamic>>()) {
    yield LicenseEntryWithLineBreaks(
      [for (final name in (entry['packages'] as List<dynamic>).cast<String>()) '$name (Rust)'],
      entry['text'] as String,
    );
  }
}
