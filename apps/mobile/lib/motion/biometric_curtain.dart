import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../design_system/tokens.dart';
import 'motion_scope.dart';
import 'motion_tokens.dart';

/// Authentication hook (local_auth in the app, fakes in tests).
typedef Authenticate = Future<bool> Function();

/// Privacy Blur Curtain + Biometric Lock.
///
/// The glass curtain covers the UI as soon as the app becomes `inactive` or
/// `paused` (so the app-switcher snapshot never shows personal data). On
/// resume it either fades away or, when the lock is enabled, asks for
/// biometrics: the padlock arc opens on success, shakes on failure.
class BiometricCurtain extends StatefulWidget {
  const BiometricCurtain({
    super.key,
    required this.child,
    required this.lockEnabled,
    required this.authenticate,
    this.lockOnStart = true,
  });

  final Widget child;
  final bool lockEnabled;
  final Authenticate authenticate;
  final bool lockOnStart;

  @override
  State<BiometricCurtain> createState() => BiometricCurtainState();
}

/// Where an unlock attempt stands. The system prompt itself sends the app
/// through `inactive` (Face ID) or even `paused` (device PIN screen), so
/// lifecycle events must be read differently in each phase.
enum _UnlockPhase { idle, prompting, opening }

@visibleForTesting
class BiometricCurtainState extends State<BiometricCurtain> with WidgetsBindingObserver, TickerProviderStateMixin {
  late bool _covered = widget.lockEnabled && widget.lockOnStart;
  late bool _locked = widget.lockEnabled && widget.lockOnStart;
  bool _foreground = true;
  bool _leftWhileOpening = false;
  _UnlockPhase _phase = _UnlockPhase.idle;
  late final AnimationController _unlock = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 460));

  bool get covered => _covered;
  bool get locked => _locked;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _tryUnlock());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _foreground = false;
        if (_phase == _UnlockPhase.opening && state != AppLifecycleState.inactive) _leftWhileOpening = true;
        setState(() {
          _covered = true;
          if (widget.lockEnabled && _phase == _UnlockPhase.idle) {
            _locked = true;
            _unlock.value = 0;
          }
        });
      case AppLifecycleState.resumed:
        _foreground = true;
        if (_locked) {
          _tryUnlock();
        } else {
          setState(() => _covered = false);
        }
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _tryUnlock() async {
    if (_phase != _UnlockPhase.idle) return;
    _phase = _UnlockPhase.prompting;
    _leftWhileOpening = false;
    var granted = false;
    try {
      granted = await widget.authenticate();
      if (!mounted) return;
      if (!granted) {
        Haptics.heavy(context);
        await _shake.forward(from: 0);
        return;
      }
      _phase = _UnlockPhase.opening;
      Haptics.medium(context);
      await _unlock.forward(from: 0);
      if (!mounted) return;
      setState(() {
        if (_leftWhileOpening) {
          // The user switched app while the padlock was opening: stay locked.
          _unlock.value = 0;
        } else {
          _locked = false;
          _covered = !_foreground;
        }
      });
    } finally {
      _phase = _UnlockPhase.idle;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _unlock.dispose();
    _shake.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final reduce = MotionScope.reduceMotion(context);
    return Stack(
      children: [
        widget.child,
        IgnorePointer(
          ignoring: !_covered,
          child: AnimatedOpacity(
            opacity: _covered ? 1 : 0,
            duration: reduce ? FaroMotion.reducedFade : FaroMotion.normal,
            child: _covered
                // Screen readers must not read through the curtain either.
                ? BlockSemantics(
                    child: ClipRect(
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                      child: ColoredBox(
                        color: palette.bgGlass,
                        child: Center(
                          child: _locked
                              ? _LockBadge(unlock: _unlock, shake: _shake, onTap: _tryUnlock)
                              : Semantics(
                                  label: 'Contenuto nascosto per la privacy',
                                  child: Text('FARO', style: TextStyle(fontSize: 20, letterSpacing: 6, fontWeight: FontWeight.w800, color: palette.textSecondary)),
                                ),
                        ),
                      ),
                    ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

class _LockBadge extends StatelessWidget {
  const _LockBadge({required this.unlock, required this.shake, required this.onTap});

  final Animation<double> unlock;
  final Animation<double> shake;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return Semantics(
      button: true,
      label: 'Sblocca FARO con la biometria',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedBuilder(
          animation: Listenable.merge([unlock, shake]),
          builder: (context, _) {
            // Damped micro-shake on failure.
            final s = shake.value;
            final dx = math.sin(s * math.pi * 6) * 10 * (1 - s);
            return Transform.translate(
              offset: Offset(dx, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CustomPaint(
                    size: const Size(64, 76),
                    painter: PadlockPainter(open: unlock.value, color: palette.beaconGold, body: palette.textPrimary),
                  ),
                  const SizedBox(height: FaroSpace.x4),
                  Text('Tocca per sbloccare', style: TextStyle(color: palette.textSecondary, fontWeight: FontWeight.w600)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Vector padlock whose shackle arc lifts and rotates open with [open] (0..1).
class PadlockPainter extends CustomPainter {
  PadlockPainter({required this.open, required this.color, required this.body});

  final double open;
  final Color color;
  final Color body;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bodyRect = RRect.fromRectAndRadius(Rect.fromLTWH(0, h * 0.42, w, h * 0.58), const Radius.circular(12));
    final shackle = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.save();
    // The shackle lifts and pivots around its right leg.
    canvas.translate(w * 0.76, h * 0.42 - open * h * 0.12);
    canvas.rotate(-open * 0.6);
    canvas.translate(-w * 0.76, -h * 0.42);
    final arc = Path()
      ..moveTo(w * 0.24, h * 0.44)
      ..lineTo(w * 0.24, h * 0.30)
      ..arcToPoint(Offset(w * 0.76, h * 0.30), radius: Radius.circular(w * 0.26))
      ..lineTo(w * 0.76, h * 0.44);
    canvas.drawPath(arc, shackle);
    canvas.restore();
    canvas.drawRRect(bodyRect, Paint()..color = body.withValues(alpha: 0.92));
    canvas.drawCircle(Offset(w / 2, h * 0.68), 5, Paint()..color = color);
    canvas.drawRect(Rect.fromCenter(center: Offset(w / 2, h * 0.78), width: 3, height: 10), Paint()..color = color);
  }

  @override
  bool shouldRepaint(PadlockPainter oldDelegate) =>
      oldDelegate.open != open || oldDelegate.color != color || oldDelegate.body != body;
}
