/// Client-side models for the v1.4 modes. They mirror the JSON returned by the Supabase RPCs
/// (get_campaign_collection, get_campaign_detail, get_learning_map, get_daily_status) so the
/// preview repository and a future Supabase repository share one shape.
library;

/// The seven stable category slugs (v1.2 §2). `tokenKey` is the design_tokens.json key.
enum GeoCategory {
  geographyNature('geography_nature', 'Geography & Nature', 'geography_nature'),
  historyCivilizations('history_civilizations', 'History & Civilizations', 'history_civilizations'),
  economicsTrade('economics_trade', 'Economics & Trade', 'economics_trade'),
  politicsWorldAffairs('politics_world_affairs', 'Politics & World Affairs', 'politics_world'),
  spaceAstronomy('space_astronomy', 'Space & Astronomy', 'space_astronomy'),
  explorersPioneersDiscoverers('explorers_pioneers_discoverers', 'Explorers, Pioneers & Discoverers', 'travel_cultures'),
  connectedWorld('connected_world', 'Connected World', 'connected_world');

  const GeoCategory(this.slug, this.displayName, this.tokenKey);
  final String slug;
  final String displayName;
  final String tokenKey;

  static GeoCategory? fromSlug(String slug) {
    for (final c in values) {
      if (c.slug == slug) return c;
    }
    return null;
  }
}

enum CampaignState { locked, unlocked, inProgress, completed }

enum NarrativeBasis { documented, accountOnly, disputed, laterRetelling }

NarrativeBasis narrativeBasisFrom(String v) => switch (v) {
      'documented' => NarrativeBasis.documented,
      'account_only' => NarrativeBasis.accountOnly,
      'disputed' => NarrativeBasis.disputed,
      _ => NarrativeBasis.laterRetelling,
    };

extension NarrativeBasisLabel on NarrativeBasis {
  String get label => switch (this) {
        NarrativeBasis.documented => 'Documented',
        NarrativeBasis.accountOnly => 'Traveller\'s account only',
        NarrativeBasis.disputed => 'Disputed',
        NarrativeBasis.laterRetelling => 'Later retelling',
      };
}

class MapNode {
  const MapNode({required this.label, required this.region, required this.lat, required this.lon, required this.certainty});
  final String label;
  final String region;
  final double lat;
  final double lon;

  /// documented | approximate | disputed
  final String certainty;

  factory MapNode.fromJson(Map<String, dynamic> j) => MapNode(
        label: j['label'] as String,
        region: j['region'] as String,
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
        certainty: j['certainty'] as String,
      );
}

class CampaignLevel {
  const CampaignLevel({
    required this.number,
    required this.title,
    required this.timeframe,
    required this.node,
    required this.basis,
    required this.story,
  });
  final int number;
  final String title;
  final String timeframe;
  final MapNode node;
  final NarrativeBasis basis;
  final String story;

  factory CampaignLevel.fromJson(Map<String, dynamic> j) => CampaignLevel(
        number: j['number'] as int,
        title: j['title'] as String,
        timeframe: j['timeframe'] as String,
        node: MapNode.fromJson(j['node'] as Map<String, dynamic>),
        basis: narrativeBasisFrom(j['narrative_basis'] as String),
        story: j['story'] as String,
      );
}

class CampaignChapter {
  const CampaignChapter({required this.number, required this.title, required this.routeSegment, required this.plannedLevels, required this.levels});
  final int number;
  final String title;
  final String routeSegment;
  final int plannedLevels;
  final List<CampaignLevel> levels;

  factory CampaignChapter.fromJson(Map<String, dynamic> j) => CampaignChapter(
        number: j['number'] as int,
        title: j['title'] as String,
        routeSegment: j['route_segment'] as String,
        plannedLevels: j['planned_levels'] as int,
        levels: [for (final l in j['levels'] as List) CampaignLevel.fromJson(l as Map<String, dynamic>)],
      );
}

class Campaign {
  const Campaign({
    required this.slug,
    required this.title,
    required this.personName,
    required this.dateLabel,
    required this.isStarter,
    required this.overview,
    required this.routeSummary,
    required this.perspectiveNote,
    required this.plannedLevelCount,
    required this.contentStatus,
    required this.badgeName,
    required this.chapters,
  });
  final String slug;
  final String title;

  /// historical_people.display_name: the same person record used by the Hall of Legends.
  final String personName;
  final String dateLabel;
  final bool isStarter;
  final String overview;
  final String routeSummary;
  final String? perspectiveNote;
  final int plannedLevelCount;

  /// outline_only | level_slots_draft | content_in_review | ready
  final String contentStatus;
  final String badgeName;
  final List<CampaignChapter> chapters;

  int get levelSlotCount => chapters.fold(0, (n, c) => n + c.levels.length);

  factory Campaign.fromJson(Map<String, dynamic> j) => Campaign(
        slug: j['slug'] as String,
        title: j['title'] as String,
        personName: j['person_name'] as String,
        dateLabel: j['date_label'] as String,
        isStarter: j['is_starter'] as bool,
        overview: j['overview'] as String,
        routeSummary: j['route_summary'] as String,
        perspectiveNote: j['perspective_note'] as String?,
        plannedLevelCount: j['planned_level_count'] as int,
        contentStatus: j['content_status'] as String,
        badgeName: j['badge_name'] as String,
        chapters: [for (final c in j['chapters'] as List) CampaignChapter.fromJson(c as Map<String, dynamic>)],
      );
}

/// Versioned unlock rules (mirror of campaign_unlock_rules). Each inner list of [anyOf] is one rule
/// group: all campaigns in a group must be completed (AND); any satisfied group unlocks (OR).
class UnlockPolicy {
  const UnlockPolicy({required this.version, required this.starters, required this.rules});
  final int version;
  final List<String> starters;
  final Map<String, List<List<String>>> rules;

  factory UnlockPolicy.fromJson(Map<String, dynamic> j) => UnlockPolicy(
        version: j['version'] as int,
        starters: [for (final s in j['starters'] as List) s as String],
        rules: {
          for (final r in j['rules'] as List)
            (r as Map<String, dynamic>)['target'] as String: [
              for (final g in r['any_of'] as List) [for (final s in g as List) s as String]
            ]
        },
      );

  /// Same rule as the server's _evaluate_campaign_unlocks: starters plus every target with a
  /// satisfied rule group. The server stays authoritative; this only drives offline previews.
  Set<String> unlocked(Set<String> completed) => {
        ...starters,
        for (final e in rules.entries)
          if (e.value.any((group) => group.every(completed.contains))) e.key,
      };

  List<List<String>> requirementsFor(String slug) => rules[slug] ?? const [];
}

class CampaignCatalog {
  const CampaignCatalog({required this.planVersion, required this.notice, required this.policy, required this.campaigns, required this.campaignXp, required this.campaignGeoPoints});
  final String planVersion;
  final String notice;
  final UnlockPolicy policy;
  final List<Campaign> campaigns;
  final int campaignXp;
  final int campaignGeoPoints;

  Campaign? bySlug(String slug) {
    for (final c in campaigns) {
      if (c.slug == slug) return c;
    }
    return null;
  }

  factory CampaignCatalog.fromJson(Map<String, dynamic> j) => CampaignCatalog(
        planVersion: j['plan_version'] as String,
        notice: j['notice'] as String,
        policy: UnlockPolicy.fromJson(j['unlock_policy'] as Map<String, dynamic>),
        campaigns: [for (final c in j['campaigns'] as List) Campaign.fromJson(c as Map<String, dynamic>)],
        campaignXp: (j['reward_policy'] as Map<String, dynamic>)['campaign_xp'] as int,
        campaignGeoPoints: (j['reward_policy'] as Map<String, dynamic>)['campaign_geopoints'] as int,
      );
}

/// Per-player campaign view: state plus the human-readable requirement for locked cards.
class CampaignCard {
  const CampaignCard({required this.campaign, required this.state, required this.requirement, required this.progress});
  final Campaign campaign;
  final CampaignState state;
  final String requirement;
  final double progress;

  bool get isLocked => state == CampaignState.locked;
}

enum NodeStatus { locked, available, inProgress, passed }

class LearningNode {
  const LearningNode({required this.slug, required this.title, required this.tierSlug, required this.primary, required this.secondary, required this.isMixed, required this.status, required this.questionCount, required this.passThreshold, required this.prerequisiteTitle});
  final String slug;
  final String title;
  final String tierSlug;
  final GeoCategory primary;
  final List<GeoCategory> secondary;
  final bool isMixed;
  final NodeStatus status;
  final int questionCount;
  final double passThreshold;
  final String? prerequisiteTitle;
}

class LearningTier {
  const LearningTier({required this.slug, required this.displayName, required this.description, required this.nodes});
  final String slug;
  final String displayName;
  final String description;
  final List<LearningNode> nodes;
}

enum DailyState { unavailable, available, inProgress, completed, missed }

class DailyStatus {
  const DailyStatus({required this.challengeDate, required this.resetsAtUtc, required this.state, required this.unavailableReason, required this.currentStreak, required this.longestStreak});
  final DateTime challengeDate;
  final DateTime resetsAtUtc;
  final DailyState state;
  final String? unavailableReason;
  final int currentStreak;
  final int longestStreak;
}

/// Player summary for Home/Profile. Values come from the server (profiles, ledgers).
class PlayerSummary {
  const PlayerSummary({required this.rankName, required this.verifiedXp, required this.nextRankName, required this.nextRankXp, required this.geoPoints, required this.countriesMastered, required this.leagueTier, required this.streak, required this.isPreview});
  final String rankName;
  final int verifiedXp;
  final String? nextRankName;
  final int? nextRankXp;
  final int geoPoints;
  final int countriesMastered;
  final String? leagueTier;
  final int streak;
  final bool isPreview;
}
