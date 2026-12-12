import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/gateway.dart';
import 'core/providers.dart';
import 'motion/shader_programs.dart';
import 'rust_bridge/frb_generated.dart';

/// Bootstrap: load the Rust engine (flutter_rust_bridge), open the SQLite
/// vault (seeding the 12 demo items on first launch), warm up the four
/// Impeller shaders, then hand over to Riverpod.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();

  final gateway = RustFaroGateway();
  final support = await getApplicationSupportDirectory();
  final now = DateTime.now();
  await gateway.initEngine(
    dbPath: '${support.path}${Platform.pathSeparator}faro_vault.sqlite',
    today: DateTime(now.year, now.month, now.day),
    seedDemo: true,
  );
  await FaroShaders.preloadAll();
  LicenseRegistry.addLicense(_fontLicenses);

  runApp(
    ProviderScope(
      overrides: [gatewayProvider.overrideWithValue(gateway)],
      child: const FaroApp(),
    ),
  );
}

/// The bundled fonts are under the SIL Open Font License, which asks to ship
/// its text with them: shown in Impostazioni → Licenze open source.
Stream<LicenseEntry> _fontLicenses() async* {
  for (final (font, file) in const [
    ('Plus Jakarta Sans', 'OFL-PlusJakartaSans.txt'),
    ('JetBrains Mono', 'OFL-JetBrainsMono.txt'),
  ]) {
    yield LicenseEntryWithLineBreaks([font], await rootBundle.loadString('assets/fonts/$file'));
  }
}
