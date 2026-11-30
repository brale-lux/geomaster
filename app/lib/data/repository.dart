import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';

/// Data access for the five destinations. The production implementation calls the Supabase RPCs
/// listed in docs/V14_INTEGRATION.md; it needs project credentials that do not exist yet.
abstract interface class GeoRepository {
  Future<CampaignCatalog> catalog();
  Future<List<CampaignCard>> campaignCards();
  Future<List<LearningTier>> learningMap();
  Future<DailyStatus> dailyStatus();
  Future<PlayerSummary> player();
  bool get isPreview;
}

/// Offline preview: bundled draft content plan + a brand-new player with no server progress.
/// Everything it shows is labelled as preview; it never fabricates scores or rewards.
class PreviewRepository implements GeoRepository {
  PreviewRepository(
      {AssetBundle? bundle, DateTime Function()? clock, Set<String> completedCampaigns = const {}, CampaignCatalog? preloadedCatalog})
      : _bundle = bundle ?? rootBundle,
        _clock = clock ?? DateTime.now,
        _completed = completedCampaigns,
        _catalog = preloadedCatalog;

  final AssetBundle _bundle;
  final DateTime Function() _clock;
  final Set<String> _completed;
  CampaignCatalog? _catalog;

  @override
  bool get isPreview => true;

  @override
  Future<CampaignCatalog> catalog() async =>
      _catalog ??= CampaignCatalog.fromJson(
          jsonDecode(await _bundle.loadString('assets/data/campaigns_preview.json')) as Map<String, dynamic>);

  @override
  Future<List<CampaignCard>> campaignCards() async {
    final cat = await catalog();
    final unlocked = cat.policy.unlocked(_completed);
    return [
      for (final c in cat.campaigns)
        CampaignCard(
          campaign: c,
          state: _completed.contains(c.slug)
              ? CampaignState.completed
              : unlocked.contains(c.slug)
                  ? CampaignState.unlocked
                  : CampaignState.locked,
          requirement: requirementText(cat, c.slug),
          progress: _completed.contains(c.slug) ? 1 : 0,
        )
    ];
  }

  /// Same wording as the server's _unlock_requirement_text.
  static String requirementText(CampaignCatalog cat, String slug) {
    if (cat.policy.starters.contains(slug)) return 'Unlocked from the start';
    final groups = cat.policy.requirementsFor(slug);
    if (groups.isEmpty) return 'Not yet available';
    String names(List<String> g) => (g.map((s) => cat.bySlug(s)?.personName ?? s).toList()..sort()).join(' and ');
    if (groups.length == 1) return 'Complete the ${names(groups.single)} campaign';
    return 'Complete any one of these campaigns: ${groups.map(names).join(', ')}';
  }

  static const _tiers = [
    ('beginner', 'Beginner', 'First steps: well-known places, flags and facts.'),
    ('foundation', 'Foundation', 'Core knowledge in every category.'),
    ('intermediate', 'Intermediate', 'Broader coverage and trickier distractors.'),
    ('advanced', 'Advanced', 'Detailed knowledge and connections between topics.'),
    ('expert', 'Expert', 'The hardest questions in the bank.'),
  ];

  /// Mirrors migration 0700: 5 tiers x (7 category lessons + 1 world mix); beginner open,
  /// each later lesson requires the same lesson of the previous tier.
  @override
  Future<List<LearningTier>> learningMap() async => [
        for (var i = 0; i < _tiers.length; i++)
          LearningTier(
            slug: _tiers[i].$1,
            displayName: _tiers[i].$2,
            description: _tiers[i].$3,
            nodes: [
              for (final c in GeoCategory.values)
                LearningNode(
                  slug: '${_tiers[i].$1}_${c.slug}',
                  title: '${c.displayName}: ${_tiers[i].$2}',
                  tierSlug: _tiers[i].$1,
                  primary: c,
                  secondary: const [],
                  isMixed: false,
                  status: i == 0 ? NodeStatus.available : NodeStatus.locked,
                  questionCount: 10,
                  passThreshold: 0.7,
                  prerequisiteTitle: i == 0 ? null : '${c.displayName}: ${_tiers[i - 1].$2}',
                ),
              LearningNode(
                slug: '${_tiers[i].$1}_world_mix',
                title: 'World Mix: ${_tiers[i].$2}',
                tierSlug: _tiers[i].$1,
                primary: GeoCategory.connectedWorld,
                secondary: [for (final c in GeoCategory.values) if (c != GeoCategory.connectedWorld) c],
                isMixed: true,
                status: i == 0 ? NodeStatus.available : NodeStatus.locked,
                questionCount: 10,
                passThreshold: 0.7,
                prerequisiteTitle: i == 0 ? null : 'World Mix: ${_tiers[i - 1].$2}',
              ),
            ],
          )
      ];

  /// No approved content exists yet, so the honest state is "unavailable" (server: not_enough_approved_content).
  @override
  Future<DailyStatus> dailyStatus() async {
    final now = _clock().toUtc();
    final date = DateTime.utc(now.year, now.month, now.day);
    return DailyStatus(
      challengeDate: date,
      resetsAtUtc: date.add(const Duration(days: 1)),
      state: DailyState.unavailable,
      unavailableReason: 'not_enough_approved_content',
      currentStreak: 0,
      longestStreak: 0,
    );
  }

  @override
  Future<PlayerSummary> player() async => const PlayerSummary(
        rankName: 'Tourist',
        verifiedXp: 0,
        nextRankName: 'Traveler',
        nextRankXp: 500,
        geoPoints: 0,
        countriesMastered: 0,
        leagueTier: null,
        streak: 0,
        isPreview: true,
      );
}

final repositoryProvider = Provider<GeoRepository>((ref) => PreviewRepository());
final campaignCardsProvider = FutureProvider((ref) => ref.watch(repositoryProvider).campaignCards());
final catalogProvider = FutureProvider((ref) => ref.watch(repositoryProvider).catalog());
final learningMapProvider = FutureProvider((ref) => ref.watch(repositoryProvider).learningMap());
final dailyStatusProvider = FutureProvider((ref) => ref.watch(repositoryProvider).dailyStatus());
final playerProvider = FutureProvider((ref) => ref.watch(repositoryProvider).player());
