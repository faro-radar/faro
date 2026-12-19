import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../design_system/components.dart';
import '../../design_system/tokens.dart';
import '../../design_system/typography.dart';
import '../../motion/tactile_pressable.dart';
import '../../rust_bridge/api/types.dart';
import 'capture_sheet.dart';
import 'item_form.dart';

/// Tab 3 — 28 real-world Blueprints with pre-configured rules.
class TemplatesTab extends ConsumerStatefulWidget {
  const TemplatesTab({super.key, required this.onSaved});

  final VoidCallback onSaved;

  @override
  ConsumerState<TemplatesTab> createState() => _TemplatesTabState();
}

class _TemplatesTabState extends ConsumerState<TemplatesTab> {
  String _query = '';
  String? _group;

  Future<void> _open(BlueprintDto bp) async {
    final spaces = ref.read(horizonProvider).value?.spaces ?? const <SpaceDto>[];
    final input = ref.read(gatewayProvider).blueprintInput(bp.id, defaultSpaceFor(bp.category, spaces), ref.read(todayProvider));
    final card = await ItemFormSheet.show(context, initial: input, ruleNote: bp.rule);
    if (card != null && mounted) {
      showFaroSnack(context, '${card.title} aggiunto · ${card.headline}');
      widget.onSaved();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final all = ref.watch(gatewayProvider).blueprints();
    final groups = <String>{for (final b in all) b.group}.toList();
    final q = _query.toLowerCase();
    final visible = all
        .where((b) => _group == null || b.group == _group)
        .where((b) => q.isEmpty || b.name.toLowerCase().contains(q) || b.keywords.any((k) => k.contains(q)))
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(FaroSpace.x4, FaroSpace.x2, FaroSpace.x4, FaroSpace.x6),
      children: [
        TextField(
          onChanged: (v) => setState(() => _query = v),
          decoration: InputDecoration(prefixIcon: const Icon(LucideIcons.search, size: 18), hintText: 'Cerca tra ${all.length} modelli'),
        ),
        const SizedBox(height: FaroSpace.x3),
        SizedBox(
          height: kFaroMinTouchTarget,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: FaroSpace.x2),
                child: ChoiceChip(label: const Text('Tutti'), selected: _group == null, onSelected: (_) => setState(() => _group = null)),
              ),
              for (final g in groups)
                Padding(
                  padding: const EdgeInsets.only(right: FaroSpace.x2),
                  child: ChoiceChip(label: Text(g), selected: _group == g, onSelected: (_) => setState(() => _group = g)),
                ),
            ],
          ),
        ),
        const SizedBox(height: FaroSpace.x3),
        Text(visible.length == 1 ? '1 MODELLO' : '${visible.length} MODELLI', style: FaroType.overline(palette.textSecondary)),
        const SizedBox(height: FaroSpace.x2),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: FaroSpace.x3,
            crossAxisSpacing: FaroSpace.x3,
            mainAxisExtent: 188,
          ),
          itemCount: visible.length,
          itemBuilder: (context, index) {
            final bp = visible[index];
            final accent = switch (bp.category) {
              CategoryDto.identityDocument => FaroCategoryColors.identity,
              CategoryDto.warrantyReturn => FaroCategoryColors.warranty,
              CategoryDto.subscriptionTrial => FaroCategoryColors.subscription,
              CategoryDto.contractPromo => FaroCategoryColors.contract,
              CategoryDto.vehicleAsset => FaroCategoryColors.vehicle,
              CategoryDto.homeMaintenance => FaroCategoryColors.home,
              CategoryDto.healthRecurring => FaroCategoryColors.health,
              CategoryDto.custom => FaroCategoryColors.custom,
            };
            return TactilePressable(
              onTap: () => _open(bp),
              semanticLabel: 'Modello ${bp.name}: ${bp.rule}',
              child: Container(
                padding: const EdgeInsets.all(FaroSpace.x3),
                decoration: BoxDecoration(
                  color: palette.bgElevated1,
                  borderRadius: BorderRadius.circular(FaroRadius.card - 6),
                  border: Border.all(color: palette.borderHairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(color: accent.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
                          child: Icon(FaroIcons.named(bp.icon), size: 16, color: accent),
                        ),
                        const Spacer(),
                        Text('${bp.noticePeriodDays} gg', style: FaroType.number(size: 11, color: palette.textSecondary)),
                      ],
                    ),
                    const SizedBox(height: FaroSpace.x2),
                    Text(bp.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 4),
                    Expanded(
                      child: Text(
                        bp.rule,
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
