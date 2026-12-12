import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/providers.dart';
import '../../design_system/components.dart';
import '../../design_system/theme.dart';
import '../../design_system/tokens.dart';
import '../../design_system/typography.dart';
import '../../motion/foil_card_surface.dart';
import '../../motion/motion_scope.dart';
import '../../motion/tactile_pressable.dart';
import '../../motion/wallet_card_stack.dart';
import '../../rust_bridge/api/types.dart';
import '../radar/radar_card.dart';
import '../shared/item_actions.dart';

enum VaultView { stacks, list }

/// Tab 2 — Vault: instant Rust full-text search, offline Quick Access Packs
/// and Apple Wallet-style stacks per category.
class VaultScreen extends ConsumerStatefulWidget {
  const VaultScreen({super.key});

  @override
  ConsumerState<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends ConsumerState<VaultScreen> {
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _tilt = ValueNotifier(0);
  final ValueNotifier<double> _pull = ValueNotifier(0);
  final TextEditingController _search = TextEditingController();
  VaultView _view = VaultView.stacks;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final offset = _scroll.offset;
      _tilt.value = ((offset / 600) % 2.0) - 1.0;
      _pull.value = offset < 0 ? (-offset / 120).clamp(0.0, 1.0) : 0;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _tilt.dispose();
    _pull.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    final vault = ref.watch(vaultProvider);
    final query = ref.watch(searchQueryProvider);
    final results = ref.watch(searchResultsProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          controller: _scroll,
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(FaroSpace.x4, FaroSpace.x4, FaroSpace.x4, 0),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Expanded(child: Semantics(header: true, child: Text('Vault', style: Theme.of(context).textTheme.displayMedium))),
                    _ViewToggle(view: _view, onChanged: (v) => setState(() => _view = v)),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(FaroSpace.x4, FaroSpace.x4, FaroSpace.x4, 0),
              sliver: SliverToBoxAdapter(
                child: TextField(
                  controller: _search,
                  onChanged: (v) => ref.read(searchQueryProvider.notifier).set(v),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(LucideIcons.search, size: 18),
                    hintText: 'Cerca titolo, fornitore, seriale, codice cliente…',
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Cancella ricerca',
                            icon: const Icon(LucideIcons.x, size: 16),
                            onPressed: () {
                              _search.clear();
                              ref.read(searchQueryProvider.notifier).set('');
                            },
                          ),
                  ),
                ),
              ),
            ),
            if (query.trim().isNotEmpty)
              ..._searchResults(results, palette)
            else
              ...vault.when(
                loading: () => [const SliverFillRemaining(child: Center(child: CircularProgressIndicator(strokeWidth: 2)))],
                error: (e, _) => [SliverToBoxAdapter(child: EmptyState(icon: LucideIcons.triangleAlert, title: 'Vault non disponibile', message: describeError(e)))],
                data: (overview) => _content(overview),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 140)),
          ],
        ),
      ),
    );
  }

  List<Widget> _searchResults(AsyncValue<List<ItemCard>> results, FaroPalette palette) {
    return results.when(
      loading: () => [const SliverToBoxAdapter(child: LinearProgressIndicator(minHeight: 1))],
      error: (e, _) => [SliverToBoxAdapter(child: Text(describeError(e)))],
      data: (cards) => [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4),
          sliver: SliverToBoxAdapter(
            child: SectionHeader(
              label: 'Risultati',
              trailing: Text('${cards.length}', style: FaroType.number(size: 12, color: palette.textSecondary)),
            ),
          ),
        ),
        if (cards.isEmpty)
          const SliverToBoxAdapter(
            child: EmptyState(icon: LucideIcons.searchX, title: 'Nessun risultato', message: 'La ricerca avviene in Rust, sul dispositivo: nessuna query lascia il telefono.'),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4),
            sliver: SliverList.separated(
              itemCount: cards.length,
              separatorBuilder: (_, _) => const SizedBox(height: FaroSpace.x3),
              itemBuilder: (context, i) => RadarCard(card: cards[i], compact: true, onTap: () => context.push('/item/${cards[i].id}')),
            ),
          ),
      ],
    );
  }

  List<Widget> _content(VaultOverview overview) {
    final palette = FaroPalette.of(context);
    return [
      const SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: FaroSpace.x4),
        sliver: SliverToBoxAdapter(child: SectionHeader(label: 'Quick Access Packs')),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4),
        sliver: SliverToBoxAdapter(
          child: Row(
            children: [
              Expanded(
                child: _PackCard(
                  title: 'Travel Pack',
                  icon: LucideIcons.plane,
                  accent: FaroCategoryColors.identity,
                  cards: overview.travelPack,
                  tilt: _tilt,
                ),
              ),
              const SizedBox(width: FaroSpace.x3),
              Expanded(
                child: _PackCard(
                  title: 'Emergency Pack',
                  icon: LucideIcons.lifeBuoy,
                  accent: palette.statusUrgent,
                  cards: overview.emergencyPack,
                  tilt: _tilt,
                ),
              ),
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4),
        sliver: SliverToBoxAdapter(child: SectionHeader(label: _view == VaultView.stacks ? 'Wallet Stacks' : 'Tutte le schede')),
      ),
      if (_view == VaultView.stacks)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4),
          sliver: SliverList.separated(
            itemCount: overview.stacks.length,
            separatorBuilder: (_, _) => const SizedBox(height: FaroSpace.x4),
            itemBuilder: (context, i) {
              final stack = overview.stacks[i];
              final accent = colorFromHex(stack.accentHex);
              return WalletCardStack(
                key: ValueKey('stack-${stack.key}'),
                title: stack.title,
                accent: accent,
                icon: FaroIcons.named(stack.icon),
                pullDown: _pull,
                cards: [
                  for (final card in stack.cards) _WalletPass(card: card, accent: accent, tilt: _tilt),
                ],
              );
            },
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4),
          sliver: SliverList.separated(
            itemCount: overview.stacks.fold<int>(0, (n, s) => n + s.cards.length),
            separatorBuilder: (_, _) => const SizedBox(height: FaroSpace.x3),
            itemBuilder: (context, i) {
              final cards = [for (final s in overview.stacks) ...s.cards];
              return RadarCard(card: cards[i], compact: true, onTap: () => context.push('/item/${cards[i].id}'));
            },
          ),
        ),
    ];
  }
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.view, required this.onChanged});

  final VaultView view;
  final ValueChanged<VaultView> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    Widget button(VaultView v, IconData icon, String label) => Semantics(
          button: true,
          selected: view == v,
          label: label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              Haptics.selection(context);
              onChanged(v);
            },
            child: SizedBox.square(
              dimension: kFaroMinTouchTarget,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: view == v ? palette.bgElevated1 : Colors.transparent,
                    borderRadius: BorderRadius.circular(FaroRadius.pill),
                  ),
                  child: Icon(icon, size: 18, color: view == v ? palette.textPrimary : palette.textSecondary),
                ),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(color: palette.bgElevated2, borderRadius: BorderRadius.circular(FaroRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(VaultView.stacks, LucideIcons.layers, 'Vista Wallet Stacks'),
          button(VaultView.list, LucideIcons.list, 'Vista lista'),
        ],
      ),
    );
  }
}

/// Anodized Quick Access Pack card (offline, one tap).
class _PackCard extends StatelessWidget {
  const _PackCard({required this.title, required this.icon, required this.accent, required this.cards, required this.tilt});

  final String title;
  final IconData icon;
  final Color accent;
  final List<ItemCard> cards;
  final ValueListenable<double> tilt;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return TactilePressable(
      semanticLabel: '$title, ${cards.length} documenti',
      onTap: () => showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (context) => _PackSheet(title: title, icon: icon, accent: accent, cards: cards),
      ),
      child: FoilCardSurface(
        accent: accent,
        tilt: tilt,
        child: SizedBox(
          height: 96,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 22, color: accent),
              const Spacer(),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(
                cards.isEmpty ? 'Nessun documento' : '${cards.length} ${cards.length == 1 ? 'scheda' : 'schede'} · offline',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: palette.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PackSheet extends StatelessWidget {
  const _PackSheet({required this.title, required this.icon, required this.accent, required this.cards});

  final String title;
  final IconData icon;
  final Color accent;
  final List<ItemCard> cards;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.all(FaroSpace.x5),
        children: [
          Row(
            children: [
              Icon(icon, color: accent),
              const SizedBox(width: FaroSpace.x3),
              Text(title, style: Theme.of(context).textTheme.headlineMedium),
            ],
          ),
          const SizedBox(height: FaroSpace.x4),
          if (cards.isEmpty)
            const EmptyState(
              icon: LucideIcons.folderOpen,
              title: 'Pack vuoto',
              message: 'Attiva il pack dalla scheda di un documento per averlo qui, sempre offline.',
            ),
          for (final card in cards)
            Padding(
              padding: const EdgeInsets.only(bottom: FaroSpace.x3),
              child: RadarCard(
                card: card,
                compact: true,
                onTap: () {
                  Navigator.of(context).pop();
                  context.push('/item/${card.id}');
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// A pass in the wallet stack: foil sheen, title, due date, status.
class _WalletPass extends StatelessWidget {
  const _WalletPass({required this.card, required this.accent, required this.tilt});

  final ItemCard card;
  final Color accent;
  final ValueListenable<double> tilt;

  @override
  Widget build(BuildContext context) {
    final palette = FaroPalette.of(context);
    return TactilePressable(
      semanticLabel: '${card.title}, ${card.statusLabel}, scade il ${card.dueLabel}',
      onTap: () => context.push('/item/${card.id}'),
      child: FoilCardSurface(
        accent: accent,
        tilt: tilt,
        padding: const EdgeInsets.symmetric(horizontal: FaroSpace.x4, vertical: FaroSpace.x3),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(card.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    card.provider ?? card.spaceName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: FaroSpace.x2),
                  StatusPill(status: card.status, label: card.statusLabel),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('SCADENZA', style: FaroType.overline(palette.textSecondary)),
                const SizedBox(height: 4),
                Text(FaroFormat.shortDate(card.dueDate), style: FaroType.number(size: 14, color: palette.ink(palette.statusColor(card.status)))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
