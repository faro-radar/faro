import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:faro/motion/shader_programs.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders [shader] into a [width]×[height] RGBA buffer.
Future<Uint8List> render(ui.FragmentShader shader, int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..shader = shader,
  );
  final image = await recorder.endRecording().toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

int luminanceAt(Uint8List rgba, int width, int x, int y) {
  final i = (y * width + x) * 4;
  return (rgba[i] * 2126 + rgba[i + 1] * 7152 + rgba[i + 2] * 722) ~/ 10000;
}

int alphaAt(Uint8List rgba, int width, int x, int y) => rgba[(y * width + x) * 4 + 3];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const gold = ui.Color(0xFFE8B85F);
  const aqua = ui.Color(0xFF4FC3F7);
  const meadow = ui.Color(0xFF8BD46E);
  const emerald = ui.Color(0xFF2DD4A3);

  test('all four AOT shaders load as FragmentPrograms', () async {
    await FaroShaders.preloadAll();
    for (final asset in FaroShaderAssets.all) {
      expect(FaroShaders.cached(asset), isNotNull, reason: asset);
    }
  });

  test('horizon_radar: beacon glows over a transparent sky', () async {
    final program = await FaroShaders.load(FaroShaderAssets.horizonRadar);
    final shader = program.fragmentShader();
    const size = ui.Size(160, 96);
    HorizonRadarUniforms.apply(
      shader,
      size: size,
      timeSeconds: 1.3,
      collapse: 0,
      tone: const ui.Color(0xFFFF6B4A),
      beacon: aqua,
      background: meadow,
      fullMotion: true,
    );
    final rgba = await render(shader, 160, 96);
    // Beacon at the arc peak (x = 50%, y ≈ 59%); the corner lets the sky through.
    expect(alphaAt(rgba, 160, 80, 56), greaterThan(200), reason: 'pearly beacon core');
    expect(alphaAt(rgba, 160, 2, 2), lessThan(12), reason: 'sky shows through the header');
  });

  test('horizon_radar: haze above the arc, a hill below it that dissolves into the page', () async {
    final shader = (await FaroShaders.load(FaroShaderAssets.horizonRadar)).fragmentShader();
    HorizonRadarUniforms.apply(
      shader,
      size: const ui.Size(160, 96),
      timeSeconds: 0,
      collapse: 0,
      tone: emerald,
      beacon: aqua,
      background: meadow,
      fullMotion: false,
    );
    final rgba = await render(shader, 160, 96);
    // Away from the beacon: above the arc, below it, and the bottom edge.
    final sky = alphaAt(rgba, 160, 35, 55);
    final hill = alphaAt(rgba, 160, 35, 75);
    final edge = alphaAt(rgba, 160, 35, 95);
    expect(hill, greaterThan(60), reason: 'visible hill');
    expect(sky, greaterThan(edge), reason: 'tinted haze above the horizon');
    expect(edge, lessThanOrEqualTo(6), reason: 'no seam under the header');
  });

  test('horizon_radar: uniform layout matches the GLSL declarations', () async {
    final shader = (await FaroShaders.load(FaroShaderAssets.horizonRadar)).fragmentShader();
    expect(() => shader.setFloat(HorizonRadarUniforms.floatCount - 1, 0), returnsNormally);
    expect(() => shader.setFloat(HorizonRadarUniforms.floatCount, 0), throwsA(anything));
  });

  test('foil_sheen: translucent specular band capped by uMaxAlpha', () async {
    final shader = (await FaroShaders.load(FaroShaderAssets.foilSheen)).fragmentShader();
    FoilSheenUniforms.apply(
      shader,
      size: const ui.Size(120, 72),
      tilt: 0,
      maxAlpha: 0.18,
      tint: const ui.Color(0xFFFFFFFF),
    );
    final rgba = await render(shader, 120, 72);
    var maxAlpha = 0;
    for (var i = 3; i < rgba.length; i += 4) {
      if (rgba[i] > maxAlpha) maxAlpha = rgba[i];
    }
    expect(maxAlpha, greaterThan(10));
    expect(maxAlpha, lessThanOrEqualTo((0.18 * 255).ceil() + 1));
    expect(() => shader.setFloat(FoilSheenUniforms.floatCount, 0), throwsA(anything));
  });

  test('scanner_reticle: dims the surround, keeps the window clear', () async {
    final shader = (await FaroShaders.load(FaroShaderAssets.scannerReticle)).fragmentShader();
    ScannerReticleUniforms.apply(
      shader,
      size: const ui.Size(100, 160),
      timeSeconds: 0,
      gold: gold,
      frame: const ui.Color(0xFFF3F5F8),
      fullMotion: false,
    );
    final rgba = await render(shader, 100, 160);
    expect(alphaAt(rgba, 100, 2, 2), greaterThan(100), reason: 'surround is dimmed');
    expect(alphaAt(rgba, 100, 30, 40), lessThan(40), reason: 'reticle window stays clear');
    expect(() => shader.setFloat(ScannerReticleUniforms.floatCount, 0), throwsA(anything));
  });

  test('savings_ripple: rings expand from the origin and fade out', () async {
    final shader = (await FaroShaders.load(FaroShaderAssets.savingsRipple)).fragmentShader();
    Future<int> peakAlpha(double progress) async {
      SavingsRippleUniforms.apply(
        shader,
        size: const ui.Size(96, 96),
        progress: progress,
        origin: const ui.Offset(48, 48),
        gold: gold,
        emerald: emerald,
      );
      final rgba = await render(shader, 96, 96);
      var peak = 0;
      for (var i = 3; i < rgba.length; i += 4) {
        if (rgba[i] > peak) peak = rgba[i];
      }
      return peak;
    }

    final early = await peakAlpha(0.15);
    final late = await peakAlpha(0.98);
    expect(early, greaterThan(40));
    expect(late, lessThan(early));
    expect(() => shader.setFloat(SavingsRippleUniforms.floatCount, 0), throwsA(anything));
  });
}
