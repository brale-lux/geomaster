import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/geomaster_theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import 'campaigns_screen.dart';
import 'common.dart';

// ───────────────────────────────────────────────────────────────── Home

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final g = context.geo;
    final player = ref.watch(playerProvider);
    final daily = ref.watch(dailyStatusProvider);
    final cards = ref.watch(campaignCardsProvider);
    final map = ref.watch(learningMapProvider);
    return GeoPage(title: 'GeoMaster', children: [
      AsyncBody(
        value: player,
        builder: (p) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (p.isPreview) const PreviewBanner('Preview mode: not signed in. Progress, XP and rankings come from the server.'),
          Semantics(
            header: true,
            child: Text('MASTER THE WORLD · ${p.countriesMastered}/195', style: t.headlineMedium?.copyWith(fontSize: 24)),
          ),
          const SizedBox(height: GeoSpace.s12),
          Wrap(spacing: GeoSpace.s8, runSpacing: GeoSpace.s8, children: [
            StatusPill(icon: Icons.workspace_premium_outlined, label: '${p.rankName} · ${p.verifiedXp} XP', color: g.accentText),
            StatusPill(icon: Icons.local_fire_department_outlined, label: '${p.streak}-day streak', color: GeoPalette.alertBright),
            StatusPill(icon: Icons.shield_outlined, label: p.leagueTier ?? 'League: not joined', color: g.textSecondary),
          ]),
        ]),
      ),
      const SectionTitle('Today'),
      AsyncBody(value: daily, builder: (d) => DailyEntryCard(status: d)),
      const SectionTitle('Continue learning'),
      AsyncBody(
        value: map,
        builder: (tiers) {
          final next = tiers.expand((t) => t.nodes).where((n) => n.status != NodeStatus.locked && n.status != NodeStatus.passed).firstOrNull;
          return GeoCard(
            onTap: () => context.go('/learn'),
            child: Row(children: [
              Icon(Icons.menu_book_outlined, color: g.accentText),
              const SizedBox(width: GeoSpace.s12),
              Expanded(child: Text(next?.title ?? 'All lessons passed', style: t.bodyLarge)),
              Icon(Icons.chevron_right_rounded, color: g.textSecondary),
            ]),
          );
        },
      ),
      const SectionTitle('Active campaign'),
      AsyncBody(
        value: cards,
        builder: (list) {
          final active = list.where((c) => !c.isLocked).first;
          final firstLevel = active.campaign.chapters.first.levels.firstOrNull;
          return GeoCard(
            onTap: () => context.go('/campaigns/${active.campaign.slug}'),
            child: Row(children: [
              const ExplorerEmblem(locked: false, size: 44),
              const SizedBox(width: GeoSpace.s12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(active.campaign.personName, style: t.bodyLarge),
                  if (firstLevel != null) Text('Next: ${firstLevel.node.label}', style: t.bodySmall),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: g.textSecondary),
            ]),
          );
        },
      ),
      const SectionTitle('Quick play'),
      const _ModeGrid(modes: [
        ('Map Challenge', Icons.map_outlined, '/learn/geography_nature'),
        ('Flags', Icons.flag_outlined, '/learn/geography_nature'),
        ('Capitals', Icons.location_city_outlined, '/learn/geography_nature'),
      ]),
    ]);
  }
}

class DailyEntryCard extends StatelessWidget {
  const DailyEntryCard({super.key, required this.status});
  final DailyStatus status;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final g = context.geo;
    final stateText = switch (status.state) {
      DailyState.unavailable => 'Not available yet: waiting for approved questions',
      DailyState.available => '10 questions · ready to play',
      DailyState.inProgress => 'In progress',
      DailyState.completed => 'Completed today',
      DailyState.missed => 'Missed: submitted after reset',
    };
    return GeoCard(
      highlighted: status.state == DailyState.available,
      onTap: () => context.go('/compete/daily'),
      semanticLabel: 'Daily World Challenge. $stateText. ${resetLabel(status.resetsAtUtc)}',
      child: Row(children: [
        Icon(Icons.today_outlined, color: g.accentText, size: 32),
        const SizedBox(width: GeoSpace.s12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('DAILY WORLD CHALLENGE', style: t.labelSmall?.copyWith(color: g.accentText)),
            Text(stateText, style: t.bodyLarge),
            Text(resetLabel(status.resetsAtUtc), style: t.bodySmall),
          ]),
        ),
      ]),
    );
  }
}

class _ModeGrid extends StatelessWidget {
  const _ModeGrid({required this.modes});
  final List<(String, IconData, String)> modes;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Wrap(spacing: GeoSpace.s10, runSpacing: GeoSpace.s10, children: [
      for (final m in modes)
        SizedBox(
          width: 150,
          child: GeoCard(
            onTap: () => context.go(m.$3),
            semanticLabel: m.$1,
            child: Column(children: [
              Icon(m.$2, color: GeoPalette.gold, size: 28),
              const SizedBox(height: GeoSpace.s6),
              Text(m.$1.toUpperCase(), style: t.labelSmall, textAlign: TextAlign.center),
            ]),
          ),
        ),
    ]);
  }
}

// ───────────────────────────────────────────────────────────────── Learn

class LearnScreen extends ConsumerStatefulWidget {
  const LearnScreen({super.key, this.category});
  final String? category;

  @override
  ConsumerState<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends ConsumerState<LearnScreen> {
  late GeoCategory? _filter = widget.category == null ? null : GeoCategory.fromSlug(widget.category!);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final g = context.geo;
    final map = ref.watch(learningMapProvider);
    return GeoPage(title: 'Learn', showBack: widget.category != null, children: [
      const PreviewBanner('Lessons use draft questions until editors approve them. Draft lessons are playable '
          'only in tester sandbox mode and never award XP.'),
      Wrap(spacing: GeoSpace.s8, runSpacing: GeoSpace.s8, children: [
        ChoiceChip(label: const Text('All'), selected: _filter == null, onSelected: (_) => setState(() => _filter = null)),
        for (final c in GeoCategory.values)
          ChoiceChip(label: Text(c.displayName), selected: _filter == c, onSelected: (_) => setState(() => _filter = c)),
      ]),
      AsyncBody(
        value: map,
        builder: (tiers) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final tier in tiers) ...[
            SectionTitle('${tier.displayName} tier'),
            Text(tier.description, style: t.bodySmall),
            const SizedBox(height: GeoSpace.s8),
            for (final n in tier.nodes.where((n) => _filter == null || n.primary == _filter || n.secondary.contains(_filter)))
              Padding(
                padding: const EdgeInsets.only(bottom: GeoSpace.s8),
                child: GeoCard(
                  muted: n.status == NodeStatus.locked,
                  semanticLabel: '${n.title}. ${_nodeLabel(n.status)}.'
                      '${n.prerequisiteTitle != null && n.status == NodeStatus.locked ? ' Requires ${n.prerequisiteTitle}.' : ''}',
                  onTap: () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(n.status == NodeStatus.locked
                          ? 'Pass ${n.prerequisiteTitle} first.'
                          : 'This lesson is in editorial review. ${n.questionCount} questions, pass at ${(n.passThreshold * 100).round()}%.'))),
                  child: Row(children: [
                    Icon(_nodeIcon(n.status), color: n.status == NodeStatus.locked ? g.textSecondary : g.accentText),
                    const SizedBox(width: GeoSpace.s12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(n.title, style: t.bodyLarge),
                        Text(
                            n.status == NodeStatus.locked && n.prerequisiteTitle != null
                                ? 'Requires ${n.prerequisiteTitle}'
                                : '${_nodeLabel(n.status)} · ${n.questionCount} questions${n.isMixed ? ' · mixed categories' : ''}',
                            style: t.bodySmall),
                      ]),
                    ),
                  ]),
                ),
              ),
          ],
        ]),
      ),
      const SectionTitle('Original geography modes'),
      const _ModeGrid(modes: [
        ('Map Challenge', Icons.map_outlined, '/learn/geography_nature'),
        ('Flags', Icons.flag_outlined, '/learn/geography_nature'),
        ('Capitals', Icons.location_city_outlined, '/learn/geography_nature'),
        ('Country mastery', Icons.public_outlined, '/profile/mastery'),
      ]),
    ]);
  }

  static String _nodeLabel(NodeStatus s) => switch (s) {
        NodeStatus.locked => 'Locked',
        NodeStatus.available => 'Available',
        NodeStatus.inProgress => 'In progress',
        NodeStatus.passed => 'Passed',
      };
  static IconData _nodeIcon(NodeStatus s) => switch (s) {
        NodeStatus.locked => Icons.lock_outline_rounded,
        NodeStatus.available => Icons.play_circle_outline_rounded,
        NodeStatus.inProgress => Icons.timelapse_rounded,
        NodeStatus.passed => Icons.check_circle_outline_rounded,
      };
}

// ───────────────────────────────────────────────────────────────── Compete

class CompeteScreen extends ConsumerWidget {
  const CompeteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final daily = ref.watch(dailyStatusProvider);
    return GeoPage(title: 'Compete', children: [
      AsyncBody(value: daily, builder: (d) => DailyEntryCard(status: d)),
      const SectionTitle('Battles'),
      const PreviewBanner('Ranked battles stay disabled until enough reviewed content exists (spec v1.3 A2).'),
      const _ModeGrid(modes: [
        ('Country Battle', Icons.sports_kabaddi_outlined, '/compete/battle/country'),
        ('Data Battle', Icons.bar_chart_rounded, '/compete/battle/data'),
        ('Leagues', Icons.shield_outlined, '/compete/leagues'),
      ]),
    ]);
  }
}

class DailyScreen extends ConsumerWidget {
  const DailyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final daily = ref.watch(dailyStatusProvider);
    return GeoPage(title: 'Daily Challenge', showBack: true, children: [
      AsyncBody(
        value: daily,
        builder: (d) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DailyEntryCard(status: d),
          if (d.state == DailyState.unavailable)
            const Padding(
              padding: EdgeInsets.only(top: GeoSpace.s12),
              child: PreviewBanner('No challenge today: the daily uses approved questions only, and none are approved yet.'),
            ),
          const SectionTitle('How it works'),
          Text('• One challenge for everyone per UTC day, 10 questions across categories.\n'
              '• One attempt. +30 XP for completing it and +20 XP for a perfect score, once per day.\n'
              '• Answers and explanations open after the reset.\n'
              '• Play every UTC day to keep your streak. Missing a day resets it.',
              style: t.bodyMedium),
          const SectionTitle('Streak'),
          Text('Current ${d.currentStreak} · Best ${d.longestStreak}', style: t.bodyLarge),
          const SectionTitle('Leaderboards'),
          Text('Weekly (Monday to Sunday UTC) and monthly rankings show public usernames only.', style: t.bodyMedium),
        ]),
      ),
    ]);
  }
}

// ───────────────────────────────────────────────────────────────── Profile

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final g = context.geo;
    final player = ref.watch(playerProvider);
    return GeoPage(title: 'Profile', children: [
      AsyncBody(
        value: player,
        builder: (p) => GeoCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.rankName.toUpperCase(), style: t.titleLarge?.copyWith(color: g.accentText)),
            Text('${p.verifiedXp} verified XP${p.nextRankXp != null ? ' · ${p.nextRankName} at ${p.nextRankXp}' : ''}', style: t.bodyMedium),
            Text('${p.geoPoints} GeoPoints · ${p.countriesMastered}/195 countries mastered', style: t.bodySmall),
          ]),
        ),
      ),
      const SectionTitle('Collections'),
      for (final (label, icon, path) in const [
        ('Explorer collection', Icons.explore_outlined, '/profile/collection'),
        ('Hall of Legends', Icons.account_balance_outlined, '/profile/hall'),
        ('Mastery', Icons.public_outlined, '/profile/mastery'),
        ('Settings', Icons.settings_outlined, '/settings'),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: GeoSpace.s8),
          child: GeoCard(
            onTap: () => context.go(path),
            semanticLabel: label,
            child: Row(children: [
              Icon(icon, color: g.accentText),
              const SizedBox(width: GeoSpace.s12),
              Expanded(child: Text(label, style: t.bodyLarge)),
              Icon(Icons.chevron_right_rounded, color: g.textSecondary),
            ]),
          ),
        ),
    ]);
  }
}

/// Explorer collection (v1.4 §4.2): campaign state, progress, badges and upcoming unlock requirements.
/// Campaign badges are listed separately from Hall of Legends trophies.
class CollectionScreen extends ConsumerWidget {
  const CollectionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final cards = ref.watch(campaignCardsProvider);
    return GeoPage(title: 'Explorer Collection', showBack: true, children: [
      const PreviewBanner('Campaign badges are separate from Hall of Legends trophies. Badge art is a placeholder.'),
      AsyncBody(
        value: cards,
        builder: (list) => Column(children: [
          for (final c in list)
            Padding(
              padding: const EdgeInsets.only(bottom: GeoSpace.s8),
              child: GeoCard(
                muted: c.isLocked,
                onTap: () => context.go('/campaigns/${c.campaign.slug}'),
                semanticLabel: '${c.campaign.personName}, ${campaignStateLabel(c.state)}, '
                    '${(c.progress * 100).round()} percent. Badge ${c.campaign.badgeName}.',
                child: Row(children: [
                  ExplorerEmblem(locked: c.isLocked, size: 40),
                  const SizedBox(width: GeoSpace.s12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.campaign.personName, style: t.bodyLarge),
                      Text('${campaignStateLabel(c.state)} · ${(c.progress * 100).round()}% · ${c.campaign.badgeName}',
                          style: t.bodySmall),
                      if (c.isLocked) Text(c.requirement, style: t.bodySmall),
                    ]),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }
}

/// Destinations from the v1.3 route list whose screens belong to other phases. Kept routable so
/// deep links never break; the page says plainly that it is not built yet.
class PendingScreen extends StatelessWidget {
  const PendingScreen({super.key, required this.title, required this.note});
  final String title;
  final String note;

  @override
  Widget build(BuildContext context) =>
      GeoPage(title: title, showBack: true, children: [PreviewBanner(note)]);
}
