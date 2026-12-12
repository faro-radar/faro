import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/gateway.dart';
import 'core/licenses.dart';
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
  registerBundledLicenses();

  runApp(
    ProviderScope(
      overrides: [gatewayProvider.overrideWithValue(gateway)],
      child: const FaroApp(),
    ),
  );
}
