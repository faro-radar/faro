import 'dart:ui' as ui;

/// Asset paths of the four GLSL fragment shaders (compiled AOT by impellerc).
abstract final class FaroShaderAssets {
  static const horizonRadar = 'shaders/horizon_radar.frag';
  static const foilSheen = 'shaders/foil_sheen.frag';
  static const scannerReticle = 'shaders/scanner_reticle.frag';
  static const savingsRipple = 'shaders/savings_ripple.frag';

  static const all = [horizonRadar, foilSheen, scannerReticle, savingsRipple];
}

/// Loads each [ui.FragmentProgram] once and keeps it for the app lifetime,
/// so no frame ever waits on shader loading.
abstract final class FaroShaders {
  static final Map<String, ui.FragmentProgram> _programs = {};

  static Future<ui.FragmentProgram> load(String asset) async =>
      _programs[asset] ??= await ui.FragmentProgram.fromAsset(asset);

  static Future<void> preloadAll() =>
      Future.wait(FaroShaderAssets.all.map(load));

  static ui.FragmentProgram? cached(String asset) => _programs[asset];
}

void _setColor(ui.FragmentShader shader, int index, ui.Color color) {
  shader
    ..setFloat(index, color.r)
    ..setFloat(index + 1, color.g)
    ..setFloat(index + 2, color.b)
    ..setFloat(index + 3, color.a);
}

/// Uniform layouts. Indices mirror the declaration order in each `.frag`
/// (a vec2 takes 2 slots, a vec4 takes 4): a mismatch throws in tests.
abstract final class HorizonRadarUniforms {
  static const floatCount = 17;

  static void apply(
    ui.FragmentShader shader, {
    required ui.Size size,
    required double timeSeconds,
    required double collapse,
    required ui.Color tone,
    required ui.Color beacon,
    required ui.Color background,
    required bool fullMotion,
  }) {
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, timeSeconds)
      ..setFloat(3, collapse.clamp(0.0, 1.0));
    _setColor(shader, 4, tone);
    _setColor(shader, 8, beacon);
    _setColor(shader, 12, background);
    shader.setFloat(16, fullMotion ? 1 : 0);
  }
}

abstract final class FoilSheenUniforms {
  static const floatCount = 8;

  static void apply(
    ui.FragmentShader shader, {
    required ui.Size size,
    required double tilt,
    required double maxAlpha,
    required ui.Color tint,
  }) {
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, tilt.clamp(-1.0, 1.0))
      ..setFloat(3, maxAlpha);
    _setColor(shader, 4, tint);
  }
}

abstract final class ScannerReticleUniforms {
  static const floatCount = 12;

  static void apply(
    ui.FragmentShader shader, {
    required ui.Size size,
    required double timeSeconds,
    required ui.Color gold,
    required ui.Color frame,
    required bool fullMotion,
  }) {
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, timeSeconds);
    _setColor(shader, 3, gold);
    _setColor(shader, 7, frame);
    shader.setFloat(11, fullMotion ? 1 : 0);
  }
}

abstract final class SavingsRippleUniforms {
  static const floatCount = 13;

  static void apply(
    ui.FragmentShader shader, {
    required ui.Size size,
    required double progress,
    required ui.Offset origin,
    required ui.Color gold,
    required ui.Color emerald,
  }) {
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, progress.clamp(0.0, 1.0))
      ..setFloat(3, origin.dx)
      ..setFloat(4, origin.dy);
    _setColor(shader, 5, gold);
    _setColor(shader, 9, emerald);
  }
}
