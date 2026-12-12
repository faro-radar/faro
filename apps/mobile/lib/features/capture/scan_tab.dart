import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../design_system/components.dart';
import '../../design_system/tokens.dart';
import '../../design_system/typography.dart';
import '../../motion/motion_scope.dart';
import '../../motion/motion_tokens.dart';
import '../../motion/shader_programs.dart';
import '../../rust_bridge/api/types.dart';
import '../shared/item_actions.dart';
import 'capture_sheet.dart';
import 'item_form.dart';

/// Tab 2 — Scan / Attach: live camera with the GLSL reticle, optional thermal
/// receipt enhancement in Rust (before/after), gallery & PDF import, and the
/// automatic 24-month warranty + 14-day return math.
class ScanTab extends ConsumerStatefulWidget {
  const ScanTab({super.key, required this.onSaved});

  final VoidCallback onSaved;

  @override
  ConsumerState<ScanTab> createState() => _ScanTabState();
}

class _ScanTabState extends ConsumerState<ScanTab> {
  CameraController? _camera;
  bool _cameraFailed = false;
  bool _thermal = true;
  bool _busy = false;
  Uint8List? _original;
  EnhancedReceiptDto? _enhanced;
  String _originalName = 'scontrino.jpg';
  double _split = 0.5;

  @override
  void initState() {
    super.initState();
    if (ref.read(cameraEnabledProvider)) _startCamera();
  }

  Future<void> _startCamera() async {
    try {
      final cameras = await availableCameras();
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(back, ResolutionPreset.high, enableAudio: false);
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _camera = controller);
    } on Object {
      if (mounted) setState(() => _cameraFailed = true);
    }
  }

  @override
  void dispose() {
    _camera?.dispose();
    super.dispose();
  }

  Future<void> _process(Uint8List bytes, String name) async {
    setState(() {
      _busy = true;
      _original = bytes;
      _originalName = name;
      _enhanced = null;
    });
    if (_thermal) {
      try {
        final enhanced = await ref.read(gatewayProvider).enhanceReceipt(bytes);
        if (mounted) setState(() => _enhanced = enhanced);
      } on Object catch (e) {
        if (mounted) showFaroSnack(context, describeError(e));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _shoot() async {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized || _busy) return;
    Haptics.medium(context);
    final file = await camera.takePicture();
    await _process(await file.readAsBytes(), file.name);
  }

  Future<void> _fromGallery() async {
    final picked = await ref.read(fileServiceProvider).pickImage(fromCamera: false);
    if (picked != null) await _process(picked.bytes, picked.name);
  }

  Future<String> _store(String name, Uint8List bytes) async {
    final dir = await ref.read(fileServiceProvider).vaultDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}${DateTime.now().millisecondsSinceEpoch}_$name');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Future<void> _saveReceipt() async {
    final original = _original;
    if (original == null) return;
    final spaces = ref.read(horizonProvider).value?.spaces ?? const <SpaceDto>[];
    final input = ref.read(gatewayProvider).blueprintInput(
          'electronics',
          defaultSpaceFor(CategoryDto.warrantyReturn, spaces),
          ref.read(todayProvider),
        );
    final card = await ItemFormSheet.show(
      context,
      initial: input,
      ruleNote: 'Scontrino acquisito: garanzia legale 24 mesi e reso 14 giorni calcolati da oggi.',
    );
    if (card == null) return;
    final originalPath = await _store(_originalName, original);
    final enhanced = _enhanced;
    final enhancedPath = enhanced == null ? null : await _store('${_originalName.split('.').first}_rust.png', Uint8List.fromList(enhanced.bytes));
    await ref.read(gatewayProvider).addAttachment(
          itemId: card.id,
          kind: AttachmentKindDto.receiptScan,
          localPath: originalPath,
          enhancedPath: enhancedPath,
          label: 'Scontrino',
          fileSizeBytes: original.length,
        );
    if (!mounted) return;
    showFaroSnack(context, 'Scontrino salvato con ${card.title}');
    widget.onSaved();
  }

  Future<void> _importPdf() async {
    final pdf = await ref.read(fileServiceProvider).pickPdf();
    if (pdf == null || !mounted) return;
    final spaces = ref.read(horizonProvider).value?.spaces ?? const <SpaceDto>[];
    final input = ref.read(gatewayProvider).blueprintInput('electronics', defaultSpaceFor(CategoryDto.warrantyReturn, spaces), ref.read(todayProvider));
    final card = await ItemFormSheet.show(context, initial: input, ruleNote: 'Documento PDF allegato come prova.');
    if (card == null) return;
    final path = await _store(pdf.name, pdf.bytes);
    await ref.read(gatewayProvider).addAttachment(
          itemId: card.id,
          kind: AttachmentKindDto.documentPdf,
          localPath: path,
          label: pdf.name,
          fileSizeBytes: pdf.bytes.length,
        );
    if (mounted) widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final today = ref.watch(todayProvider);
    final warrantyEnd = DateTime(today.year + 2, today.month, today.day);
    final returnEnd = today.add(const Duration(days: 14));
    return ListView(
      padding: const EdgeInsets.fromLTRB(FaroSpace.x4, FaroSpace.x2, FaroSpace.x4, FaroSpace.x6),
      children: [
        AspectRatio(
          aspectRatio: 3 / 4,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(FaroRadius.card),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_original != null)
                  _BeforeAfter(
                    original: _original!,
                    enhanced: _enhanced == null ? null : Uint8List.fromList(_enhanced!.bytes),
                    split: _split,
                    onSplit: (v) => setState(() => _split = v),
                  )
                else if (_camera != null && _camera!.value.isInitialized)
                  FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: _camera!.value.previewSize?.height ?? 300,
                      height: _camera!.value.previewSize?.width ?? 400,
                      child: CameraPreview(_camera!),
                    ),
                  )
                else
                  ColoredBox(
                    color: const Color(0xFF07090B),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(FaroSpace.x8),
                        child: Text(
                          _cameraFailed
                              ? 'Fotocamera non disponibile: importa lo scontrino dalla galleria.'
                              : 'Inquadra lo scontrino nella mira',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFF94A0B2), fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                if (_original == null) const ScannerReticleOverlay(),
                if (_busy)
                  const ColoredBox(
                    color: Color(0x66000000),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: FaroSpace.x3),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: Icon(LucideIcons.scanLine, color: palette.beaconGold),
          title: const Text('Contrasto Scontrino Termico (Rust)'),
          subtitle: Text(
            _enhanced == null
                ? 'Appiattisce la luce, ravviva l\'inchiostro sbiadito'
                : 'Contrasto ${(_enhanced!.contrastBefore * 100).round()} → ${(_enhanced!.contrastAfter * 100).round()} · ${_enhanced!.elapsedMillis.toStringAsFixed(0)} ms in Rust',
          ),
          value: _thermal,
          onChanged: (v) => setState(() => _thermal = v),
        ),
        const SizedBox(height: FaroSpace.x2),
        if (_original == null)
          Row(
            children: [
              Expanded(
                child: FaroButton(
                  label: 'Scatta',
                  dense: true,
                  icon: LucideIcons.camera,
                  onPressed: _camera == null ? null : _shoot,
                ),
              ),
              const SizedBox(width: FaroSpace.x3),
              Expanded(
                child: FaroButton(label: 'Galleria', dense: true, kind: FaroButtonKind.secondary, icon: LucideIcons.image, onPressed: _fromGallery),
              ),
              const SizedBox(width: FaroSpace.x3),
              Expanded(
                child: FaroButton(label: 'PDF', dense: true, kind: FaroButtonKind.secondary, icon: LucideIcons.fileText, onPressed: _importPdf),
              ),
            ],
          )
        else ...[
          const SectionHeader(label: 'Calcolato automaticamente'),
          _StaggeredChips(
            chips: [
              ('Acquisto ${FaroFormat.shortDate(FaroFormat.isoDate(today))}', LucideIcons.shoppingBag),
              ('Garanzia 24 mesi → ${FaroFormat.shortDate(FaroFormat.isoDate(warrantyEnd))}', LucideIcons.shieldCheck),
              ('Reso 14 gg → ${FaroFormat.shortDate(FaroFormat.isoDate(returnEnd))}', LucideIcons.undo2),
            ],
          ),
          const SizedBox(height: FaroSpace.x5),
          Row(
            children: [
              Expanded(
                child: FaroButton(
                  label: 'Rifai',
                  kind: FaroButtonKind.secondary,
                  icon: LucideIcons.rotateCcw,
                  onPressed: () => setState(() {
                    _original = null;
                    _enhanced = null;
                  }),
                ),
              ),
              const SizedBox(width: FaroSpace.x3),
              Expanded(child: FaroButton(label: 'Continua', icon: LucideIcons.arrowRight, onPressed: _saveReceipt)),
            ],
          ),
        ],
      ],
    );
  }
}

/// The `scanner_reticle.frag` overlay (breathing corners + gold laser).
class ScannerReticleOverlay extends StatefulWidget {
  const ScannerReticleOverlay({super.key});

  @override
  State<ScannerReticleOverlay> createState() => _ScannerReticleOverlayState();
}

class _ScannerReticleOverlayState extends State<ScannerReticleOverlay> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((elapsed) => _time.value = elapsed.inMicroseconds / 1e6);
  final ValueNotifier<double> _time = ValueNotifier(0);
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    FaroShaders.load(FaroShaderAssets.scannerReticle).then((p) {
      if (mounted) setState(() => _shader = p.fragmentShader());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MotionScope.reduceMotion(context);
    if (!reduce && !_ticker.isActive) _ticker.start();
    if (reduce && _ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    if (shader == null) return const SizedBox.shrink();
    final palette = FaroPalette.of(context);
    final full = !MotionScope.reduceMotion(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _ReticlePainter(shader: shader, time: _time, gold: palette.beaconGold, full: full),
        ),
      ),
    );
  }
}

class _ReticlePainter extends CustomPainter {
  _ReticlePainter({required this.shader, required this.time, required this.gold, required this.full}) : super(repaint: time);

  final ui.FragmentShader shader;
  final ValueListenable<double> time;
  final Color gold;
  final bool full;

  @override
  void paint(Canvas canvas, Size size) {
    ScannerReticleUniforms.apply(
      shader,
      size: size,
      timeSeconds: time.value,
      gold: gold,
      frame: const Color(0xFFF3F5F8),
      fullMotion: full,
    );
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_ReticlePainter oldDelegate) => oldDelegate.gold != gold || oldDelegate.full != full;
}

/// Before/after comparison with a draggable divider.
class _BeforeAfter extends StatelessWidget {
  const _BeforeAfter({required this.original, required this.enhanced, required this.split, required this.onSplit});

  final Uint8List original;
  final Uint8List? enhanced;
  final double split;
  final ValueChanged<double> onSplit;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final after = enhanced;
    return LayoutBuilder(
      builder: (context, constraints) => GestureDetector(
        onHorizontalDragUpdate: (d) => onSplit((d.localPosition.dx / constraints.maxWidth).clamp(0.05, 0.95)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(original, fit: BoxFit.cover, gaplessPlayback: true),
            if (after != null)
              ClipRect(
                clipper: _LeftClipper(split),
                child: Image.memory(after, fit: BoxFit.cover, gaplessPlayback: true),
              ),
            if (after != null)
              Positioned(
                left: constraints.maxWidth * split - 1,
                top: 0,
                bottom: 0,
                child: Container(width: 2, color: palette.beaconGold),
              ),
            if (after != null)
              Positioned(
                left: FaroSpace.x3,
                top: FaroSpace.x3,
                child: _Tag(label: 'Dopo · Rust', color: FaroPalette.obsidianStudio.beaconGold),
              ),
            Positioned(
              right: FaroSpace.x3,
              top: FaroSpace.x3,
              child: _Tag(label: 'Prima', color: FaroPalette.obsidianStudio.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

class _LeftClipper extends CustomClipper<Rect> {
  _LeftClipper(this.split);

  final double split;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * split, size.height);

  @override
  bool shouldReclip(_LeftClipper oldClipper) => oldClipper.split != split;
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: const Color(0xAA000000), borderRadius: BorderRadius.circular(FaroRadius.pill)),
        child: Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
      );
}

/// Chips entering in cascade (55 ms stagger) from a single controller.
class _StaggeredChips extends StatefulWidget {
  const _StaggeredChips({required this.chips});

  final List<(String, IconData)> chips;

  @override
  State<_StaggeredChips> createState() => _StaggeredChipsState();
}

class _StaggeredChipsState extends State<_StaggeredChips> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 360 + FaroMotion.chipStagger.inMilliseconds * widget.chips.length),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.value > 0) return;
    if (MotionScope.reduceMotion(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final totalMs = _c.duration!.inMilliseconds;
    return Wrap(
      spacing: FaroSpace.x2,
      runSpacing: FaroSpace.x2,
      children: [
        for (var i = 0; i < widget.chips.length; i++)
          AnimatedBuilder(
            animation: _c,
            builder: (context, child) {
              final start = i * FaroMotion.chipStagger.inMilliseconds / totalMs;
              final end = (start + 360 / totalMs).clamp(0.0, 1.0);
              final t = Interval(start, end, curve: Curves.easeOutBack).transform(_c.value);
              return Opacity(
                opacity: t.clamp(0.0, 1.0),
                child: Transform.translate(offset: Offset(0, (1 - t) * 12), child: child),
              );
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: palette.statusCalm.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(FaroRadius.pill),
                border: Border.all(color: palette.statusCalm.withValues(alpha: 0.35)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.chips[i].$2, size: 14, color: palette.statusCalm),
                  const SizedBox(width: 6),
                  Text(widget.chips[i].$1, style: FaroType.number(size: 12, color: palette.textPrimary)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
