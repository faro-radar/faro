import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../design_system/typography.dart';
import '../../motion/motion_scope.dart';
import '../../rust_bridge/api/types.dart';
import '../shared/item_actions.dart';

/// Full-screen proof viewer: photos and PDF pages, with fluid pinch-to-zoom
/// and a double tap that zooms to 2.5× around the tapped point (and back).
class AttachmentViewer extends ConsumerWidget {
  const AttachmentViewer({super.key, required this.file, required this.title});

  final File file;
  final String title;

  static Future<void> open(BuildContext context, {required File file, required String title}) => Navigator.of(context).push(
        PageRouteBuilder<void>(
          opaque: false,
          barrierColor: Colors.black,
          pageBuilder: (_, _, _) => AttachmentViewer(file: file, title: title),
          transitionsBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exists = file.existsSync();
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Colors.white)),
        leading: IconButton(
          tooltip: 'Chiudi',
          icon: const Icon(LucideIcons.x),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          if (exists)
            IconButton(
              tooltip: 'Condividi',
              icon: const Icon(LucideIcons.share2, size: 20),
              onPressed: () => ref.read(fileServiceProvider).shareFile(file.path, text: title),
            ),
        ],
      ),
      body: !exists
          ? const _Message('File non trovato sul dispositivo')
          : file.path.toLowerCase().endsWith('.pdf')
              ? _PdfPages(file: file, title: title)
              : _Zoomable(label: title, child: Image.file(file, fit: BoxFit.contain)),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
        ),
      );
}

/// Pages rendered one at a time by the Rust engine, swiped horizontally. While
/// a page is zoomed in, dragging moves around it instead of turning it.
class _PdfPages extends ConsumerStatefulWidget {
  const _PdfPages({required this.file, required this.title});

  final File file;
  final String title;

  @override
  ConsumerState<_PdfPages> createState() => _PdfPagesState();
}

class _PdfPagesState extends ConsumerState<_PdfPages> {
  /// Sharp up to 2.5× on a phone-wide page.
  static const int _pixels = 2600;

  final Map<int, Future<PdfPageDto>> _pages = {};
  int _current = 0;
  bool _zoomed = false;

  Future<PdfPageDto> _page(int index) =>
      _pages[index] ??= ref.read(gatewayProvider).pdfPage(widget.file.path, index, maxDimension: _pixels);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PdfPageDto>(
      future: _page(0),
      builder: (context, first) {
        if (first.hasError) return _Message(describeError(first.error!));
        final count = first.data?.pageCount;
        if (count == null) return const Center(child: CircularProgressIndicator(strokeWidth: 2));
        return Stack(
          children: [
            PageView.builder(
              itemCount: count,
              physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
              onPageChanged: (index) {
                Haptics.selection(context);
                setState(() {
                  _current = index;
                  _zoomed = false;
                  // Far pages are rendered again when needed.
                  _pages.removeWhere((page, _) => page != 0 && (page - index).abs() > 2);
                });
              },
              itemBuilder: (context, index) => FutureBuilder<PdfPageDto>(
                future: _page(index),
                builder: (context, snapshot) {
                  if (snapshot.hasError) return _Message(describeError(snapshot.error!));
                  final page = snapshot.data;
                  if (page == null) return const Center(child: CircularProgressIndicator(strokeWidth: 2));
                  return _Zoomable(
                    label: '${widget.title}, pagina ${index + 1} di $count',
                    onZoom: (zoomed) {
                      if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
                    },
                    child: Image.memory(page.bytes, fit: BoxFit.contain, gaplessPlayback: true),
                  );
                },
              ),
            ),
            if (count > 1)
              Positioned(
                left: 0,
                right: 0,
                bottom: MediaQuery.paddingOf(context).bottom + 20,
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: const Color(0xCC12161C), borderRadius: BorderRadius.circular(999)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Text('${_current + 1} / $count', style: FaroType.number(size: 13, color: Colors.white)),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Zoomable extends StatefulWidget {
  const _Zoomable({required this.label, required this.child, this.onZoom});

  final String label;
  final Widget child;
  final ValueChanged<bool>? onZoom;

  @override
  State<_Zoomable> createState() => _ZoomableState();
}

class _ZoomableState extends State<_Zoomable> with SingleTickerProviderStateMixin {
  static const double _doubleTapScale = 2.5;

  final TransformationController _transform = TransformationController();
  late final AnimationController _zoom = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  Animation<Matrix4>? _zoomAnimation;
  TapDownDetails? _doubleTap;

  bool get _zoomedIn => _transform.value.storage[0] > 1.01;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() {
      final animation = _zoomAnimation;
      if (animation != null) _transform.value = animation.value;
    });
    _zoom.addStatusListener((status) {
      if (status.isCompleted) widget.onZoom?.call(_zoomedIn);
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
    const shift = _doubleTapScale - 1;
    final target = _zoomedIn
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translateByDouble(-position.dx * shift, -position.dy * shift, 0, 1)
          ..scaleByDouble(_doubleTapScale, _doubleTapScale, 1, 1));
    Haptics.selection(context);
    if (MotionScope.reduceMotion(context)) {
      _transform.value = target;
      widget.onZoom?.call(_zoomedIn);
      return;
    }
    _zoomAnimation = Matrix4Tween(begin: _transform.value, end: target).animate(CurvedAnimation(parent: _zoom, curve: Curves.easeOutCubic));
    _zoom.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: (details) => _doubleTap = details,
      onDoubleTap: _toggleZoom,
      child: InteractiveViewer(
        transformationController: _transform,
        minScale: 1,
        maxScale: 6,
        onInteractionEnd: (_) => widget.onZoom?.call(_zoomedIn),
        child: Center(
          child: Semantics(image: true, label: widget.label, child: widget.child),
        ),
      ),
    );
  }
}
