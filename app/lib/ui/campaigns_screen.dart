import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/geomaster_theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import 'common.dart';
import 'route_map.dart';

/// Explorer collection: every campaign is visible from the start. Locked cards are greyed but
/// readable, tappable, and state the exact unlock requirement (v1.4 §4).
class CampaignsScreen extends ConsumerWidget {
  const CampaignsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref.watch(campaignCardsProvider);
    final preview = ref.watch(repositoryProvider).isPreview;
    return GeoPage(title: 'Campaigns', children: [
      if (preview)
        const PreviewBanner('Preview: campaign structure from the draft content plan. Levels become playable '
            'with rewards only after editorial review.'),
      AsyncBody(
        value: cards,
        builder: (list) => LayoutBuilder(builder: (context, c) {
          final columns = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 560 ? 2 : 1);
          return Wrap(spacing: GeoSpace.s12, runSpacing: GeoSpace.s12, children: [
            for (final card in list)
              SizedBox(
                width: (c.maxWidth - GeoSpace.s12 * (columns - 1)) / columns,
                child: CampaignCardView(card: card),
              ),
          ]);
        }),
      ),
    ]);
  }
}

String campaignStateLabel(CampaignState s) => switch (s) {
      CampaignState.locked => 'Locked',
      CampaignState.unlocked => 'Unlocked',
      CampaignState.inProgress => 'In progress',
      CampaignState.completed => 'Completed',
    };

class CampaignCardView extends StatelessWidget {
  const CampaignCardView({super.key, required this.card});
  final CampaignCard card;

  @override
  Widget build(BuildContext context) {
    final g = context.geo;
    final t = Theme.of(context).textTheme;
    final c = card.campaign;
    final locked = card.isLocked;
    final pill = switch (card.state) {
      CampaignState.locked => StatusPill(icon: Icons.lock_outline_rounded, label: 'Locked', color: g.textSecondary),
      CampaignState.completed => StatusPill(icon: Icons.check_circle_outline_rounded, label: 'Completed', color: g.correct),
      CampaignState.inProgress => StatusPill(icon: Icons.play_circle_outline_rounded, label: 'In progress', color: g.accentText),
      CampaignState.unlocked => StatusPill(icon: Icons.lock_open_rounded, label: 'Unlocked', color: g.correct),
    };
    final levels = c.levelSlotCount > 0 ? '${c.levelSlotCount} levels' : '${c.plannedLevelCount} levels planned';
    return GeoCard(
      muted: locked,
      highlighted: card.state == CampaignState.inProgress,
      onTap: () => context.go('/campaigns/${c.slug}'),
      semanticLabel: '${c.personName} campaign, ${campaignStateLabel(card.state)}. ${c.dateLabel}. '
          '${c.chapters.length} chapters, $levels.${locked ? ' ${card.requirement}. Double tap to preview.' : ''}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ExplorerEmblem(locked: locked),
          const SizedBox(width: GeoSpace.s12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.personName, style: t.titleLarge?.copyWith(color: locked ? g.textSecondary : g.textPrimary)),
              Text(c.dateLabel, style: t.bodySmall),
            ]),
          ),
        ]),
        const SizedBox(height: GeoSpace.s10),
        Wrap(spacing: GeoSpace.s8, runSpacing: GeoSpace.s6, children: [
          pill,
          if (c.isStarter) StatusPill(icon: Icons.flag_outlined, label: 'Starter', color: g.accentText),
        ]),
        const SizedBox(height: GeoSpace.s10),
        Text('${c.chapters.length} chapters · $levels', style: t.bodySmall),
        if (locked) ...[
          const SizedBox(height: GeoSpace.s6),
          Text(card.requirement, style: t.bodyMedium?.copyWith(color: g.textPrimary)),
        ] else ...[
          const SizedBox(height: GeoSpace.s8),
          ClipRRect(
            borderRadius: BorderRadius.circular(GeoRadii.pill),
            child: LinearProgressIndicator(
              value: card.progress,
              minHeight: 8,
              backgroundColor: g.line,
              color: g.correct,
              semanticsLabel: 'Campaign progress',
              semanticsValue: '${(card.progress * 100).round()} percent',
            ),
          ),
        ],
      ]),
    );
  }
}

/// Placeholder emblem: real explorer art is not yet approved, so a labelled generic route icon is shown.
class ExplorerEmblem extends StatelessWidget {
  const ExplorerEmblem({super.key, required this.locked, this.size = 54});
  final bool locked;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: GeoPalette.navyDeep,
          border: Border.all(color: locked ? GeoPalette.navyLine : GeoPalette.gold, width: 3),
        ),
        child: Icon(locked ? Icons.lock_outline_rounded : Icons.route_outlined,
            color: locked ? GeoPalette.textOnDark3 : GeoPalette.gold, size: size * 0.45),
      );
}

/// Campaign detail and preview. Works identically for locked campaigns, except that play is refused
/// with the exact requirement (the server refuses too).
class CampaignDetailScreen extends ConsumerWidget {
  const CampaignDetailScreen({super.key, required this.slug});
  final String slug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref.watch(campaignCardsProvider);
    return AsyncBody(
      value: cards,
      builder: (list) {
        final card = list.where((c) => c.campaign.slug == slug).firstOrNull;
        if (card == null) {
          return const GeoPage(title: 'Campaign', showBack: true, children: [PreviewBanner('Campaign not found.')]);
        }
        return _CampaignDetail(card: card);
      },
    );
  }
}

class _CampaignDetail extends ConsumerWidget {
  const _CampaignDetail({required this.card});
  final CampaignCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = context.geo;
    final t = Theme.of(context).textTheme;
    final c = card.campaign;
    final catalog = ref.watch(catalogProvider).value;
    final allLevels = [for (final ch in c.chapters) ...ch.levels];
    return GeoPage(title: c.personName, showBack: true, children: [
      Text(c.title, style: t.titleLarge),
      Text(c.dateLabel, style: t.bodySmall),
      const SizedBox(height: GeoSpace.s12),
      if (card.isLocked)
        GeoCard(
          muted: true,
          semanticLabel: 'Locked. ${card.requirement}',
          child: Row(children: [
            Icon(Icons.lock_outline_rounded, color: g.accentText),
            const SizedBox(width: GeoSpace.s10),
            Expanded(child: Text('LOCKED · ${card.requirement}', style: t.bodyMedium)),
          ]),
        ),
      if (c.contentStatus != 'ready')
        Padding(
          padding: const EdgeInsets.only(top: GeoSpace.s12),
          child: PreviewBanner(c.contentStatus == 'outline_only'
              ? 'Chapter outline only. Levels, questions and maps will be designed with sources and editorial approval.'
              : 'Draft level slots. Stories, dates and map points await editorial review; questions are still being written.'),
        ),
      const SectionTitle('Overview'),
      Text(c.overview, style: t.bodyMedium),
      if (c.perspectiveNote != null) ...[
        const SizedBox(height: GeoSpace.s10),
        GeoCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('HISTORICAL PERSPECTIVE', style: t.labelSmall),
            const SizedBox(height: GeoSpace.s6),
            Text(c.perspectiveNote!, style: t.bodyMedium),
          ]),
        ),
      ],
      const SectionTitle('Route'),
      Text(c.routeSummary, style: t.bodyMedium),
      if (allLevels.isNotEmpty) ...[
        const SizedBox(height: GeoSpace.s12),
        RouteMap(levels: allLevels),
      ],
      const SectionTitle('Rewards'),
      Wrap(spacing: GeoSpace.s8, runSpacing: GeoSpace.s8, children: [
        StatusPill(icon: Icons.military_tech_outlined, label: c.badgeName, color: g.reward),
        StatusPill(icon: Icons.collections_bookmark_outlined, label: '${c.chapters.length} chapter badges', color: g.reward),
        if (catalog != null) ...[
          StatusPill(icon: Icons.bolt_outlined, label: '+${catalog.campaignXp} XP once', color: g.reward),
          StatusPill(icon: Icons.toll_outlined, label: '+${catalog.campaignGeoPoints} GeoPoints once', color: g.reward),
        ],
      ]),
      const SectionTitle('Chapters'),
      for (final ch in c.chapters) _ChapterTile(chapter: ch, locked: card.isLocked),
      const SizedBox(height: GeoSpace.s16),
      GoldButton(
        label: card.isLocked ? 'LOCKED' : 'START LEVEL 1',
        icon: card.isLocked ? Icons.lock_outline_rounded : Icons.play_arrow_rounded,
        onPressed: () {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(card.isLocked
                ? card.requirement
                : 'Level 1 is in editorial review. It becomes playable once its questions are approved.'),
          ));
        },
      ),
    ]);
  }
}

class _ChapterTile extends StatelessWidget {
  const _ChapterTile({required this.chapter, required this.locked});
  final CampaignChapter chapter;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final g = context.geo;
    return Padding(
      padding: const EdgeInsets.only(bottom: GeoSpace.s10),
      child: GeoCard(
        muted: locked,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            iconColor: g.accentText,
            collapsedIconColor: g.textSecondary,
            title: Text('Chapter ${chapter.number}: ${chapter.title}', style: t.bodyLarge),
            subtitle: Text(
                '${chapter.routeSegment}\n${chapter.levels.isEmpty ? '${chapter.plannedLevels} levels planned (outline)' : '${chapter.levels.length} levels'}',
                style: t.bodySmall),
            children: [
              for (final l in chapter.levels)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: GeoSpace.minTouch,
                  leading: CircleAvatar(
                    backgroundColor: GeoPalette.navyDeep,
                    child: Text('${l.number}', style: t.labelSmall?.copyWith(color: g.accentText)),
                  ),
                  title: Text(l.title, style: t.bodyMedium),
                  subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${l.node.label} · ${l.timeframe}', style: t.bodySmall),
                    const SizedBox(height: GeoSpace.s4),
                    Wrap(spacing: GeoSpace.s6, runSpacing: GeoSpace.s4, children: [
                      _BasisPill(basis: l.basis),
                      if (l.node.certainty != 'documented')
                        StatusPill(
                            icon: Icons.location_searching_rounded,
                            label: 'Location ${l.node.certainty}',
                            color: g.textSecondary),
                    ]),
                  ]),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BasisPill extends StatelessWidget {
  const _BasisPill({required this.basis});
  final NarrativeBasis basis;

  @override
  Widget build(BuildContext context) {
    final g = context.geo;
    return switch (basis) {
      NarrativeBasis.documented => StatusPill(icon: Icons.verified_outlined, label: basis.label, color: g.correct),
      NarrativeBasis.disputed => StatusPill(icon: Icons.help_outline_rounded, label: basis.label, color: GeoPalette.alertBright),
      _ => StatusPill(icon: Icons.menu_book_outlined, label: basis.label, color: g.accentText),
    };
  }
}
