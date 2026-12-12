import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../design_system/components.dart';
import '../../design_system/tokens.dart';
import '../../design_system/typography.dart';
import '../../motion/motion_scope.dart';
import '../../rust_bridge/api/types.dart';
import '../shared/item_actions.dart';

const actionKitLabels = {
  ActionKitKindDto.cancellation: 'Disdetta',
  ActionKitKindDto.legalWarranty: 'Garanzia legale 24 mesi',
  ActionKitKindDto.withdrawal: 'Recesso · reso 14 giorni',
  ActionKitKindDto.renewalQuote: 'Preventivo rinnovo',
};

/// "Genera Testo Pronto": formal letters generated deterministically in Rust
/// from the item's real data, ready to copy or share via Mail / PEC / WhatsApp.
class ActionKitSheet extends ConsumerStatefulWidget {
  const ActionKitSheet({super.key, required this.itemId, required this.kinds});

  final int itemId;
  final List<ActionKitKindDto> kinds;

  static Future<void> show(BuildContext context, {required int itemId, required List<ActionKitKindDto> kinds}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => ActionKitSheet(itemId: itemId, kinds: kinds),
      );

  @override
  ConsumerState<ActionKitSheet> createState() => _ActionKitSheetState();
}

class _ActionKitSheetState extends ConsumerState<ActionKitSheet> {
  late ActionKitKindDto _kind = widget.kinds.isEmpty ? ActionKitKindDto.cancellation : widget.kinds.first;
  late Future<ActionKitDocDto> _doc = _load();

  Future<ActionKitDocDto> _load() => ref.read(gatewayProvider).actionKit(widget.itemId, _kind);

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final kinds = widget.kinds.isEmpty ? ActionKitKindDto.values : widget.kinds;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.96,
      builder: (context, scroll) => FutureBuilder<ActionKitDocDto>(
        future: _doc,
        builder: (context, snapshot) {
          final doc = snapshot.data;
          return Column(
            children: [
              Expanded(
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(FaroSpace.x5, FaroSpace.x4, FaroSpace.x5, FaroSpace.x5),
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.fileText, color: palette.beaconGold),
                        const SizedBox(width: FaroSpace.x3),
                        Text('Testo pronto', style: Theme.of(context).textTheme.headlineMedium),
                      ],
                    ),
                    const SizedBox(height: FaroSpace.x3),
                    Wrap(
                      spacing: FaroSpace.x2,
                      runSpacing: FaroSpace.x2,
                      children: [
                        for (final kind in kinds)
                          ChoiceChip(
                            label: Text(actionKitLabels[kind]!),
                            selected: kind == _kind,
                            onSelected: (_) => setState(() {
                              _kind = kind;
                              _doc = _load();
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: FaroSpace.x4),
                    if (snapshot.hasError)
                      Text(describeError(snapshot.error!), style: TextStyle(color: palette.ink(palette.statusUrgent)))
                    else if (doc == null)
                      const Padding(padding: EdgeInsets.all(FaroSpace.x8), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
                    else
                      ..._letter(context, palette, doc),
                  ],
                ),
              ),
              if (doc != null) _ActionBar(doc: doc),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _letter(BuildContext context, FaroPalette palette, ActionKitDocDto doc) => [
        if (doc.missingFields.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: FaroSpace.x3),
            padding: const EdgeInsets.all(FaroSpace.x3),
            decoration: BoxDecoration(
              color: palette.statusApproaching.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(FaroRadius.control),
            ),
            child: Text(
              'Da completare: ${doc.missingFields.join(', ')}. I tuoi dati restano sul dispositivo (Impostazioni › Profilo documenti).',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: palette.ink(palette.statusApproaching)),
            ),
          ),
        FaroSurface(
          color: palette.bgElevated2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('OGGETTO', style: FaroType.overline(palette.textSecondary)),
              const SizedBox(height: 4),
              SelectableText(doc.subject, style: Theme.of(context).textTheme.titleSmall),
              const Divider(height: FaroSpace.x6),
              SelectableText(doc.body, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: palette.textPrimary, height: 1.55)),
            ],
          ),
        ),
        if (doc.legalBasis != null) ...[
          const SizedBox(height: FaroSpace.x3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(LucideIcons.scale, size: 14, color: palette.textMuted),
              const SizedBox(width: FaroSpace.x2),
              Expanded(child: Text(doc.legalBasis!, style: Theme.of(context).textTheme.bodySmall)),
            ],
          ),
        ],
        const SizedBox(height: FaroSpace.x2),
        Text(
          'Generato localmente da FARO con i dati della scheda: verifica sempre le condizioni del tuo contratto.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ];
}

/// Copy / share actions, pinned so they never hide below a long letter.
class _ActionBar extends ConsumerWidget {
  const _ActionBar({required this.doc});

  final ActionKitDocDto doc;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = FaroPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: palette.borderHairline))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(FaroSpace.x5, FaroSpace.x3, FaroSpace.x5, FaroSpace.x3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FaroButton(
                      label: 'Copia',
                      kind: FaroButtonKind.secondary,
                      icon: LucideIcons.copy,
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: '${doc.subject}\n\n${doc.body}'));
                        if (!context.mounted) return;
                        Haptics.selection(context);
                        showFaroSnack(context, 'Testo copiato negli appunti');
                      },
                    ),
                  ),
                  const SizedBox(width: FaroSpace.x3),
                  Expanded(
                    child: FaroButton(
                      label: 'Condividi',
                      icon: LucideIcons.share2,
                      onPressed: () => ref.read(fileServiceProvider).shareText(doc.body, subject: doc.subject),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FaroSpace.x2),
              Text(
                'Canali: ${doc.channels.join(' · ')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
