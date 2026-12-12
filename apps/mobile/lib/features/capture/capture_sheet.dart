import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../design_system/components.dart';
import '../../design_system/theme.dart';
import '../../design_system/tokens.dart';
import '../../design_system/typography.dart';
import '../../motion/dual_zone_bar.dart';
import '../../motion/motion_scope.dart';
import '../../motion/motion_tokens.dart';
import '../../rust_bridge/api/types.dart';
import '../shared/item_actions.dart';
import 'item_form.dart';
import 'scan_tab.dart';
import 'span_highlight.dart';
import 'templates_tab.dart';

/// The 4 example sentences (shared with the landing-page playground).
const captureExamples = [
  'Fibra Fastweb 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg',
  'Passaporto scade 18 agosto 2027',
  'Cuffie Sony 299€ comprate oggi garanzia 24 mesi reso 14gg',
  'Prova gratuita Adobe 7 giorni poi 24€',
];

/// Picks the most natural space for a category (by the demo space names).
int defaultSpaceFor(CategoryDto? category, List<SpaceDto> spaces) {
  if (spaces.isEmpty) return 1;
  final wanted = switch (category) {
    CategoryDto.identityDocument => 'Personale',
    CategoryDto.warrantyReturn => 'Tech',
    CategoryDto.subscriptionTrial => 'Abbonamenti',
    CategoryDto.contractPromo || CategoryDto.homeMaintenance => 'Casa',
    CategoryDto.vehicleAsset => 'Auto',
    CategoryDto.healthRecurring => 'Famiglia',
    _ => 'Personale',
  };
  return spaces.firstWhere((s) => s.name.startsWith(wanted), orElse: () => spaces.first).id;
}

/// Magic Capture sheet: Scrivi (live Rust NLP) · Scansiona · Template.
class CaptureSheet extends StatefulWidget {
  const CaptureSheet({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  State<CaptureSheet> createState() => _CaptureSheetState();
}

class _CaptureSheetState extends State<CaptureSheet> {
  int _tab = 0;
  static const _tabs = ['Scrivi', 'Scansiona', 'Template'];

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final reduce = MotionScope.reduceMotion(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(FaroSpace.x5, FaroSpace.x4, FaroSpace.x3, FaroSpace.x2),
          child: Row(
            children: [
              Icon(LucideIcons.sparkles, size: 18, color: palette.beaconGold),
              const SizedBox(width: FaroSpace.x2),
              Text('Magic Capture', style: Theme.of(context).textTheme.titleLarge),
              const Spacer(),
              IconButton(
                tooltip: 'Chiudi',
                onPressed: widget.onClose,
                icon: Icon(LucideIcons.x, color: palette.textSecondary),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4),
          child: Container(
            height: kFaroMinTouchTarget,
            decoration: BoxDecoration(
              color: palette.bgElevated2,
              borderRadius: BorderRadius.circular(FaroRadius.pill),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth / _tabs.length;
                return Stack(
                  children: [
                    AnimatedPositioned(
                      duration: reduce ? Duration.zero : const Duration(milliseconds: 420),
                      curve: Curves.easeOutBack,
                      left: width * _tab,
                      top: 0,
                      bottom: 0,
                      width: width,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: palette.bgElevated1,
                            borderRadius: BorderRadius.circular(FaroRadius.pill),
                            border: Border.all(color: palette.borderHairline),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < _tabs.length; i++)
                          Expanded(
                            child: Semantics(
                              button: true,
                              selected: i == _tab,
                              label: 'Scheda ${_tabs[i]}',
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  if (i == _tab) return;
                                  Haptics.selection(context);
                                  setState(() => _tab = i);
                                },
                                child: Center(
                                  child: Text(
                                    _tabs[i],
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: i == _tab ? palette.textPrimary : palette.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: FaroSpace.x2),
        Expanded(
          child: AnimatedSwitcher(
            duration: reduce ? FaroMotion.reducedFade : FaroMotion.normal,
            child: switch (_tab) {
              0 => WriteTab(key: const ValueKey('write'), onSaved: widget.onClose),
              1 => ScanTab(key: const ValueKey('scan'), onSaved: widget.onClose),
              _ => TemplatesTab(key: const ValueKey('templates'), onSaved: widget.onClose),
            },
          ),
        ),
      ],
    );
  }
}

/// Tab 1 — natural language with live chips from the Rust parser.
class WriteTab extends ConsumerStatefulWidget {
  const WriteTab({super.key, required this.onSaved});

  final VoidCallback onSaved;

  @override
  ConsumerState<WriteTab> createState() => WriteTabState();
}

@visibleForTesting
class WriteTabState extends ConsumerState<WriteTab> {
  final SpanHighlightController _controller = SpanHighlightController();
  ParsedCaptureDto? _parsed;
  int _lastChipCount = 0;
  bool _saving = false;

  ParsedCaptureDto? get parsed => _parsed;

  void _onChanged(String text) {
    final gateway = ref.read(gatewayProvider);
    final today = ref.read(todayProvider);
    final parsed = text.trim().isEmpty ? null : gateway.parse(text, today);
    final palette = FaroPalette.of(context);
    _controller.applySpans(parsed?.spans ?? const [], palette);
    final chips = (parsed?.spans.length ?? 0) + (parsed?.inferences.length ?? 0);
    if (chips > _lastChipCount) Haptics.selection(context);
    _lastChipCount = chips;
    setState(() => _parsed = parsed);
  }

  ItemInput? _input() {
    final parsed = _parsed;
    if (parsed == null) return null;
    final spaces = ref.read(horizonProvider).value?.spaces ?? const <SpaceDto>[];
    final spaceId = defaultSpaceFor(parsed.category, spaces);
    return ref.read(gatewayProvider).captureToInput(_controller.text, spaceId, ref.read(todayProvider));
  }

  Future<void> _save() async {
    final input = _input();
    if (input == null) return;
    setState(() => _saving = true);
    try {
      final card = await ref.read(gatewayProvider).createItem(input);
      if (!mounted) return;
      Haptics.medium(context);
      showFaroSnack(context, '${card.title} è sul Radar · ${card.headline}');
      widget.onSaved();
    } on Object catch (e) {
      if (mounted) showFaroSnack(context, describeError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _refine() async {
    final input = _input();
    if (input == null) return;
    final card = await ItemFormSheet.show(context, initial: input);
    if (card != null && mounted) widget.onSaved();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final parsed = _parsed;
    final input = parsed == null ? null : _input();
    ItemCard? preview;
    if (input != null) {
      try {
        preview = ref.read(gatewayProvider).previewCard(input, ref.read(todayProvider));
      } on Object {
        preview = null;
      }
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(FaroSpace.x4, FaroSpace.x2, FaroSpace.x4, FaroSpace.x6),
      children: [
        TextField(
          controller: _controller,
          autofocus: false,
          minLines: 2,
          maxLines: 4,
          onChanged: _onChanged,
          textCapitalization: TextCapitalization.sentences,
          style: Theme.of(context).textTheme.bodyLarge,
          decoration: const InputDecoration(
            hintText: 'Scrivi come parli: "Fibra 24,90€ sale a 39,90€ il 15 novembre preavviso 30gg"',
          ),
        ),
        const SizedBox(height: FaroSpace.x2),
        Row(
          children: [
            Icon(LucideIcons.cpu, size: 13, color: palette.textMuted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                parsed == null
                    ? 'Parser Rust locale · nessun dato lascia il dispositivo'
                    : 'Parser Rust · ${parsed.parseMicros.toStringAsFixed(1).replaceAll('.', ',')} µs · confidenza ${(parsed.confidence * 100).round()}%',
                style: FaroType.number(size: 11, color: palette.textSecondary, weight: FontWeight.w500),
              ),
            ),
          ],
        ),
        const SizedBox(height: FaroSpace.x4),
        if (parsed == null) ...[
          const SectionHeader(label: 'Prova con'),
          for (final example in captureExamples)
            Padding(
              padding: const EdgeInsets.only(bottom: FaroSpace.x2),
              child: InkWell(
                borderRadius: BorderRadius.circular(FaroRadius.control),
                onTap: () {
                  _controller.text = example;
                  _onChanged(example);
                },
                child: Container(
                  padding: const EdgeInsets.all(FaroSpace.x3),
                  decoration: BoxDecoration(
                    color: palette.bgElevated1,
                    borderRadius: BorderRadius.circular(FaroRadius.control),
                    border: Border.all(color: palette.borderHairline),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.cornerDownRight, size: 14, color: palette.beaconGold),
                      const SizedBox(width: FaroSpace.x2),
                      Expanded(child: Text(example, style: Theme.of(context).textTheme.bodyMedium)),
                    ],
                  ),
                ),
              ),
            ),
        ] else ...[
          Wrap(
            spacing: FaroSpace.x2,
            children: [
              if (parsed.title != null)
                _PopChip(key: ValueKey('title-${parsed.title}'), label: parsed.title!, color: palette.textPrimary, icon: LucideIcons.type),
              for (final span in parsed.spans)
                _PopChip(
                  key: ValueKey('${span.kind}-${span.label}'),
                  label: span.label,
                  color: spanColor(palette, span.kind),
                  onTap: _refine,
                ),
              for (final inference in parsed.inferences)
                _PopChip(
                  key: ValueKey('inf-${inference.label}'),
                  label: inference.label,
                  color: palette.textSecondary,
                  icon: LucideIcons.sparkles,
                  inferred: true,
                  onTap: _refine,
                ),
            ],
          ),
          if (preview != null) ...[
            const SizedBox(height: FaroSpace.x5),
            FaroSurface(
              color: palette.bgElevated2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      StatusPill(status: preview.status, label: preview.statusLabel),
                      const Spacer(),
                      Text(FaroFormat.shortDate(preview.dueDate), style: FaroType.number(size: 13, color: palette.textSecondary)),
                    ],
                  ),
                  const SizedBox(height: FaroSpace.x3),
                  Text(preview.headline, style: TextStyle(fontWeight: FontWeight.w700, color: palette.ink(palette.statusColor(preview.status)))),
                  const SizedBox(height: FaroSpace.x3),
                  DualZoneProgressBar(
                    progress: preview.progressRatio,
                    actionZoneStart: preview.actionZoneStartRatio,
                    statusColor: palette.statusColor(preview.status),
                    showTodayLabel: true,
                  ),
                ],
              ),
            ),
          ] else ...[
            const SizedBox(height: FaroSpace.x4),
            Text('Aggiungi una data ("15 novembre", "tra 7 giorni", "12/03/2028") per vedere la Finestra d\'Azione.',
                style: Theme.of(context).textTheme.bodySmall),
          ],
          const SizedBox(height: FaroSpace.x5),
          Row(
            children: [
              Expanded(
                child: FaroButton(
                  label: 'Rifinisci',
                  kind: FaroButtonKind.secondary,
                  icon: LucideIcons.slidersHorizontal,
                  onPressed: input == null ? null : _refine,
                ),
              ),
              const SizedBox(width: FaroSpace.x3),
              Expanded(
                child: FaroButton(
                  label: _saving ? 'Salvo…' : 'Salva',
                  icon: LucideIcons.check,
                  onPressed: input == null || _saving ? null : _save,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Live token chip popping in with FaroMotion.pop (scale 0.8 → 1.0 + fade).
class _PopChip extends StatefulWidget {
  const _PopChip({super.key, required this.label, required this.color, this.icon, this.inferred = false, this.onTap});

  final String label;
  final Color color;
  final IconData? icon;
  final bool inferred;
  final VoidCallback? onTap;

  @override
  State<_PopChip> createState() => _PopChipState();
}

class _PopChipState extends State<_PopChip> with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController.unbounded(vsync: this, value: 0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pop.value != 0) return;
    if (MotionScope.reduceMotion(context)) {
      _pop.value = 1;
    } else {
      _pop.animateWith(FaroMotion.spring(FaroMotion.pop, 0, 1, 0));
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return AnimatedBuilder(
      animation: _pop,
      builder: (context, child) {
        final v = _pop.value;
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.scale(scale: 0.8 + 0.2 * v, child: child),
        );
      },
      child: Semantics(
        button: widget.onTap != null,
        label: widget.label,
        excludeSemantics: true,
        onTap: widget.onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          // 32 px chip inside a 44 px touch row.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kFaroMinTouchTarget, minWidth: kFaroMinTouchTarget),
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              child: Container(
                constraints: const BoxConstraints(minHeight: 32),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: widget.inferred ? palette.bgElevated1 : widget.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(FaroRadius.pill),
                  border: Border.all(color: widget.color.withValues(alpha: widget.inferred ? 0.25 : 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.icon != null) ...[Icon(widget.icon, size: 13, color: widget.color), const SizedBox(width: 6)],
                    Flexible(
                      child: Text(
                        widget.label,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: widget.inferred ? palette.textSecondary : palette.ink(widget.color),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
