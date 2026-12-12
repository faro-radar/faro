import 'dart:io';

import 'package:faro/rust_bridge/frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;

/// Location of the host build of `crates/faro-ffi` used by Dart tests.
///
/// `FARO_FFI_LIB` wins (the verification script and CI set it from
/// `cargo metadata`); otherwise the workspace default `target/debug`.
String faroFfiLibraryPath() {
  final fromEnv = Platform.environment['FARO_FFI_LIB'];
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
  final name = Platform.isWindows
      ? 'faro_ffi.dll'
      : Platform.isMacOS
          ? 'libfaro_ffi.dylib'
          : 'libfaro_ffi.so';
  return '../../target/debug/$name';
}

bool _rustReady = false;

/// Loads the real Rust engine through flutter_rust_bridge (once per isolate).
Future<void> initRustForTests() async {
  if (_rustReady) return;
  final path = faroFfiLibraryPath();
  if (!File(path).existsSync()) {
    throw StateError(
      'faro-ffi native library not found at "$path". '
      'Run `cargo build -p faro-ffi` and set FARO_FFI_LIB to the built library.',
    );
  }
  await RustLib.init(externalLibrary: ExternalLibrary.open(path));
  _rustReady = true;
}
