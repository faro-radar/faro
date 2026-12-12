import 'dart:io';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../motion/motion_scope.dart';

/// Full-screen proof viewer: fluid pinch-to-zoom (InteractiveViewer) and a
/// double-tap that zooms to 2.5× around the tapped point (and back).
class AttachmentViewer extends StatefulWidget {
  const AttachmentViewer({super.key, required this.path, required this.title});

  final String path;
  final String title;

  static Future<void> open(BuildContext context, {required String path, required String title}) =>
      Navigator.of(context).push(
        PageRouteBuilder<void>(
          opaque: false,
          barrierColor: Colors.black,
          pageBuilder: (_, _, _) => AttachmentViewer(path: path, title: title),
          transitionsBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
        ),
      );

  @override
  State<AttachmentViewer> createState() => _AttachmentViewerState();
}

class _AttachmentViewerState extends State<AttachmentViewer> with SingleTickerProviderStateMixin {
  final TransformationController _transform = TransformationController();
  late final AnimationController _zoom = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  Animation<Matrix4>? _zoomAnimation;
  TapDownDetails? _doubleTap;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() {
      final a = _zoomAnimation;
      if (a != null) _transform.value = a.value;
    });
  }

  @override
  void dispose() {
    _transform.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    final position = _doubleTap?.localPosition ?? Offset.zero;
    final zoomedIn = _transform.value.getMaxScaleOnAxis() > 1.01;
    final target = zoomedIn
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translateByDouble(-position.dx * 1.5, -position.dy * 1.5, 0, 1)
          ..scaleByDouble(2.5, 2.5, 1, 1));
    Haptics.selection(context);
    if (MotionScope.reduceMotion(context)) {
      _transform.value = target;
      return;
    }
    _zoomAnimation = Matrix4Tween(begin: _transform.value, end: target)
        .animate(CurvedAnimation(parent: _zoom, curve: Curves.easeOutCubic));
    _zoom.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final file = File(widget.path);
    final isImage = !widget.path.toLowerCase().endsWith('.pdf');
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title),
        leading: IconButton(
          tooltip: 'Chiudi',
          icon: const Icon(LucideIcons.x),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: !file.existsSync()
          ? const Center(child: Text('File non trovato sul dispositivo', style: TextStyle(color: Colors.white70)))
          : isImage
              ? GestureDetector(
                  onDoubleTapDown: (d) => _doubleTap = d,
                  onDoubleTap: _toggleZoom,
                  child: InteractiveViewer(
                    transformationController: _transform,
                    minScale: 1,
                    maxScale: 6,
                    child: Center(
                      child: Semantics(
                        image: true,
                        label: widget.title,
                        child: Image.file(file, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                )
              : Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(LucideIcons.fileText, size: 56, color: Colors.white70),
                      const SizedBox(height: 12),
                      Text(widget.title, style: const TextStyle(color: Colors.white)),
                    ],
                  ),
                ),
    );
  }
}
