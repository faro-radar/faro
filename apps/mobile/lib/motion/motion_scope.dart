import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Motion & haptics policy for the subtree.
///
/// Reduced motion is ON when either the OS asks for it
/// (`MediaQuery.disableAnimationsOf`) or the in-app "Riduci Movimento" toggle
/// is set. Haptics follow the in-app "Aptica" toggle.
class MotionScope extends InheritedWidget {
  const MotionScope({
    super.key,
    required this.reduceMotionPreference,
    required this.hapticsEnabled,
    required super.child,
  });

  final bool reduceMotionPreference;
  final bool hapticsEnabled;

  static MotionScope? _maybe(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MotionScope>();

  /// True when large springs, shimmers and particle shaders must degrade to
  /// a 150 ms opacity fade.
  static bool reduceMotion(BuildContext context) {
    final os = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return os || (_maybe(context)?.reduceMotionPreference ?? false);
  }

  static bool haptics(BuildContext context) => _maybe(context)?.hapticsEnabled ?? true;

  @override
  bool updateShouldNotify(MotionScope oldWidget) =>
      reduceMotionPreference != oldWidget.reduceMotionPreference ||
      hapticsEnabled != oldWidget.hapticsEnabled;
}

/// Haptic vocabulary of FARO, gated by [MotionScope.haptics].
abstract final class Haptics {
  static void selection(BuildContext context) {
    if (MotionScope.haptics(context)) HapticFeedback.selectionClick();
  }

  static void light(BuildContext context) {
    if (MotionScope.haptics(context)) HapticFeedback.lightImpact();
  }

  static void medium(BuildContext context) {
    if (MotionScope.haptics(context)) HapticFeedback.mediumImpact();
  }

  static void heavy(BuildContext context) {
    if (MotionScope.haptics(context)) HapticFeedback.heavyImpact();
  }
}
