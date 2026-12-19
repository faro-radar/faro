import 'dart:io';
import 'dart:ui' as ui;

import 'package:faro/features/shell/home_shell.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show SizedBox;

import '../support/engine_fixtures.dart';
import '../support/pump_app.dart';

/// Every screen on the smallest supported phone and on a large tablet: an
/// overflowing row or text is reported by Flutter as an error and fails here.
void main() {
  late EngineFixtures fx;
  setUpAll(() async => fx = await EngineFixtures.load());

  const sizes = {
    'iPhone SE': Size(320, 568),
    'iPad Pro 12,9': Size(1024, 1366),
  };

  for (final MapEntry(key: device, value: size) in sizes.entries) {
    for (final theme in ['light', 'dark']) {
      testWidgets('$device, $theme: every tab and the detail fit without overflow', (tester) async {
        final prefs = copyPreferences(fx.preferences, onboardingCompleted: true, theme: theme);
        final locations = ['/radar', '/vault', '/pulse', '/settings', '/item/${fx.cardByTitle('Fibra Fastweb').id}'];
        for (final location in locations) {
          // A fresh app per screen: the router keeps its location otherwise.
          await tester.pumpWidget(const SizedBox.shrink());
          await pumpFaroApp(tester, fx, location: location, preferences: prefs, logicalSize: size);
          await pumpFrames(tester, const Duration(milliseconds: 1200));
          expect(tester.takeException(), isNull, reason: '$location on $device');
          if (location != locations.last) {
            // The four tab labels stay whole and inside the screen.
            for (final label in ['Radar', 'Archivio', 'Spese', 'Impostazioni']) {
              final rect = tester.getRect(find.descendant(of: find.byType(GlassTabBar), matching: find.text(label)));
              expect(rect.left >= 0 && rect.right <= size.width, isTrue, reason: '$label on $device');
            }
          }
          if (Platform.environment['FARO_RESPONSIVE_SHOTS'] == '1') {
            final view = tester.binding.renderViews.single;
            await tester.runAsync(() async {
              final image = await (view.debugLayer! as OffsetLayer).toImage(view.paintBounds, pixelRatio: 1 / 3);
              final data = await image.toByteData(format: ui.ImageByteFormat.png);
              File('build/responsive/$device-$theme-${location.split('/')[1]}.png'.replaceAll(' ', '_'))
                ..parent.createSync(recursive: true)
                ..writeAsBytesSync(data!.buffer.asUint8List());
            });
          }
        }
      });
    }
  }
}
