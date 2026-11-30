# GeoMaster — Master Integration & Implementation Prompt v1.4
**Date:** 30 November 2026  
**Status:** COMPLETE CONSOLIDATED CODING-AGENT CONTRACT. This v1.4 adds structured Learning, Daily Challenge, and Explorer Campaign modes to the full v1.3 baseline reproduced below. **New v1.4 provisions take precedence over conflicting v1.3 provisions; otherwise preserve v1.3 exactly.** Do not treat this as a new project or delete existing data.

## 0. Mandatory integration and preservation
Act as senior Flutter/Dart, Supabase/Postgres, learning-game architecture, content, historical research and QA engineer. Read this entire file, the repository, `GEOMASTER_STYLE_GUIDE.md` (authoritative visual source), the existing 520-question bank/assets, and existing artwork/badges. Audit implemented functionality before editing. Do not invent missing style-guide tokens, artwork, question bank files, historical sources or test results. If style guide is absent, complete nonvisual audit and backend work but request it before implementing visual changes.

**Preserve:** Android+iOS simultaneous release; Flutter/Supabase/Drift; all 7 subject categories and stable slugs; original geography gameplay (Map Challenge, Flags, Capitals, Country Battle, Data Battle); 195-country mastery; 9 lifetime XP ranks and their v1.3 thresholds; 6 weekly league tiers and rules; category mastery; GeoPoints, trophies, streaks, badges, Hall of Legends (9 rank legends + 7 category guides); editorial validation; offline practice and server-authoritative awards; existing user records and question IDs GM-0001–GM-0520. Do not reset balances, XP, mastery or league histories. Do not replace the user's existing visual design.

## 1. Revised information architecture
Adopt five primary destinations: **Home / Learn / Campaigns / Compete / Profile**. Daily Challenge is prominently accessible from Home and Compete; do not add a sixth permanent tab. Adapt tab layout responsively with accessibility and safe-area support.

- **Home:** continue learning, today's Daily World Challenge, active campaign with next location, XP/rank, league summary, country mastery X/195, streak and quick play.
- **Learn:** progressive curriculum, category filters, difficulty, completed/locked lessons, original geography modes, country/category mastery.
- **Campaigns:** explorer collection, campaign previews, world/route map, chapters, levels, rewards and campaign progress.
- **Compete:** existing Country Battle/Data Battle, leagues and leaderboards, Daily World Challenge access.
- **Profile:** ranks, GeoPoints, badges, explorer collection, Hall of Legends, mastery, settings.

Keep existing deep links working via redirects where needed. Do not conflate rank, league, learning tier, or campaign level.

## 2. Learning Mode: structured curriculum
Implement beginner-to-expert **learning tiers** (suggested labels Beginner, Foundation, Intermediate, Advanced, Expert; admin configurable), with sequenced lesson nodes and clear prerequisites. Each quiz has exactly **one primary category and zero or more secondary categories**, using the existing seven categories; a mixed quiz may draw from several categories while retaining an explicit curriculum primary category for reporting. Tag every question by existing stable category, difficulty 1–5, country/region, era, topic and learning objectives.

Each lesson: configurable 5–15 questions (default 10), explanation after answer where appropriate, end-of-lesson summary, mastery updates, review/retry, and clear next step. Suggested pass threshold 70%, configurable. Failed lessons remain replayable; completion is idempotent and repeat XP follows v1.3 limits. Allow some open introductory lessons; progressively unlock later ones based on prerequisites, not paid access. Use spaced review if existing infrastructure supports it. Never expose active ranked answer keys. Keep practice available offline with safe sync.

## 3. Daily World Challenge
Create **one globally consistent daily challenge per UTC calendar date**, default 10 questions mixing categories and difficulty; display local reset time clearly. Existing v1.3 daily XP rules are authoritative: first completed daily +30 XP, perfect +20 XP, with max daily bonus 50 XP, no duplicate awards. Do not create a second daily award mechanism.

Include completed/available state, result breakdown, streak tracking, week/month leaderboards (with privacy-safe public names), previous-day history, and optional push reminders only with permission. Store server-selected, versioned question set and schedule; prevent repeated attempts from boosting competitive scores. Daily challenges must use approved content in production, server-authoritative validation and anti-cheat. Offline preview/practice may be allowed but must not be misrepresented as a verified competitive result. Define missed-day and timezone behavior clearly and test UTC boundaries.

## 4. Explorer Campaign Mode — signature experience
Campaigns are **historical journeys** rather than disconnected question playlists. Show **all explorer campaigns immediately** in a collection/grid. At onboarding, **three starter campaigns are unlocked**: Marco Polo, Christopher Columbus, Ibn Battuta. Other campaigns (initial candidate catalog: Zheng He, Ferdinand Magellan, Vasco da Gama, James Cook) are visible, greyed out, with lock and accessible contrast/labels. Locked cards remain tappable to a preview containing historical dates, route, overview, chapters/level count, badges/rewards, and the exact requirement to unlock. Do not mislead by making them look unavailable without explanation.

Unlock rule (versioned/configurable initial default): **completing any one of the three starter campaigns unlocks Zheng He and Magellan**; further completions unlock other explorers by explicit dependency definitions. Unlocks are persistent, server-authoritative and idempotent; a campaign may have multiple prerequisite paths. Do not require completing all starters. No pay-to-win explorer locks. Players can switch among unlocked campaigns at any time; maintain independent checkpoints and progress. Within each campaign, chapters and levels unlock sequentially unless configured otherwise.

### 4.1 Initial content plan
- **Marco Polo:** target **25 levels in 5 chapters**, roughly five levels each: Venice & origins; the journey east/Silk Road; Mongol Empire and Kublai Khan; Asia and commerce; return and legacy. Levels follow plausible route chronology with map nodes and historical dates. Ask about geography, trade goods, historical currencies, cultural encounters, routes, politics, and events. Separate documented events from debated narratives in *The Travels of Marco Polo*.
- **Christopher Columbus:** route-based Atlantic voyages, Iberian sponsorship, navigation, Caribbean geography, trade, encounters and consequences; historically accurate treatment of Indigenous societies, colonization and harms. Do not describe inhabited lands as previously unknown or simply “discovered.”
- **Ibn Battuta:** North Africa, pilgrimage, Middle East, East Africa, South/Central Asia, later journeys and return, using historically defensible sequence and source uncertainty.
- **Zheng He, Magellan, Vasco da Gama, James Cook:** design chapter/route outlines with evidence and editorial approval; do not invent precise level questions or maps without review.
- Target 20–30 levels per substantial explorer campaign, configurable by explorer; don't force an artificial length if evidence/content is insufficient.

Each level has: `campaign_id`, `chapter_id`, order, map node/location (lat/lon or curated historical region), historical timeframe, short story passage, learning objectives, 5–10 questions by default, mixed category tags, explanation/source links, passing score, and next-node unlock. Each chapter has an introduction, illustrated route segment, completion reward and recap. Support portrait/landscape mobile map readability, zoom, screen-reader alternatives and low-bandwidth fallbacks. Existing artwork/icons have precedence; missing assets use clearly marked placeholders, not fake historical images.

### 4.2 Rewards and collection
- Chapter completion: collectible chapter badge or trophy, one-time award.
- Full campaign: unique named explorer badge + one-time **bonus XP and GeoPoints**, using versioned, budgeted, server-side reward policies. Suggested initial campaign bonus: **100 XP and 50 GeoPoints**, subject to balancing and v1.3 XP caps; treat as *campaign awards*, not a loophole to bypass existing daily caps. Document exact policy and resolve caps before enabling.
- Collection page: locked/unlocked/in-progress/completed status, explorer progress %, chapter badges, full-campaign badges, route completion, upcoming unlock requirements.
- Historical explorers who already appear in Hall of Legends remain **the same historical_person record**, but rank legend trophy, category guide and campaign completion badge are **separate roles/rewards**. Do not unlock rank trophies through campaigns or vice versa.
- Idempotent award keys per `(user_id,campaign_id,chapter_id,award_type)` or `(user_id,campaign_id,award_type)`; no double rewards after retries, offline sync or reinstall.

## 5. Content integrity and editorial workflow
Reuse the 520-question draft test bank without modifying IDs or silently promoting drafts. **520 draft questions are not enough to guarantee 25 distinct historically sequenced Marco Polo levels or all campaigns.** Build a campaign-specific content plan and gap report: required questions per node, existing approved/reusable questions, new questions needed, map assets, and sources. Add new questions with new stable IDs, never overwrite originals. Support question reuse across modes but track exposure, scoring eligibility and freshness; avoid immediate repeats. Each question can link to several campaign nodes without changing its primary category.

All historical route narratives, economic facts and period currencies require provenance, timeframe, editorial approval and uncertainty notes. Separate documented history, later retellings, and disputed claims. Verify geographic coordinates against historical routes; show approximate segments when evidence is limited. Draft/unverified content is playable **only in clearly labeled development/sandbox mode**, not live ranked or reward-bearing campaign launches.

## 6. Data model and backend additions
Extend existing v1.3 schema with migrations, foreign keys, indexes, RLS and rollback notes:
- `learning_tracks`, `learning_tiers`, `learning_nodes`, `learning_node_questions`, `learning_prerequisites`, `user_learning_progress`.
- Reuse `daily_challenges` where possible; add `daily_challenge_questions`, `daily_challenge_attempts`, `daily_streaks` or equivalent nonduplicative tables, plus leaderboard materialization as needed.
- `explorer_campaigns` (references `historical_people`), `campaign_chapters`, `campaign_levels`, `campaign_level_questions`, `campaign_map_nodes`, `campaign_unlock_rules`, `user_campaign_unlocks`, `user_campaign_progress`, `user_campaign_level_attempts`, `campaign_reward_definitions`.
- Link to existing `xp_ledger`, `geopoints_ledger`, `badge_definitions`, `user_badges`, `question_sources`, `question_reviews`, `content_versions`, and `award_idempotency_keys`. Avoid duplicate currencies/XP tables.
- Use server-side transactions for completions/unlocks/awards. RLS: user owns private progress; approved content is public; admin edits; never leak active answer keys. Enforce unlock prerequisites and chronological progression server-side, not just greyed-out UI.
- Migration existing learning and daily records without reset; add seed configs for three starters, preview-locked candidates, five learning tiers and daily challenge policies. Make seeding repeatable.

## 7. Implementation order
**Phase 0: Audit & change-impact map.** Inventory screens, navigation, v1.3 policy/config, question bank, current artwork, badge IDs, user data and dependencies. Produce a preserve/change/add matrix and migration risk plan.
**Phase 1: Schema and policies.** Add curriculum, campaigns, unlock rules, challenge scheduling, secure scoring and idempotent rewards; migrations + tests.
**Phase 2: UX restructuring.** Five-tab navigation, Home dashboard, Learn tier map, Campaign collection/preview, route map, Daily challenge entry, Profile collection, accessibility; conform to user's style guide.
**Phase 3: Content.** Import/preserve 520 drafts, map existing assets, seed starter campaign structures and editorial gap reports, produce historically sourced Marco Polo level outlines and review queue; do not fabricate approved production content.
**Phase 4: Gameplay.** Complete learning progression, daily challenge, campaign level/chapters, switching, unlocking and rewards, offline practice and sync.
**Phase 5: QA & release.** Android/iOS, auth, RLS, historical source QA, analytics/consent, subscriptions/ads if already planned, accessibility, performance, CI and store checks.

## 8. Acceptance tests
1. All seven categories, nine ranks and thresholds, six leagues, 195 countries and Hall of Legends survive unchanged.
2. Existing 520 question IDs and artwork preserved; drafts never enter production ranked/campaign reward play without approval.
3. Five tabs work; original gameplay reachable; no broken deep links or user progress resets.
4. Learn: beginner-to-expert prerequisites, mixed-category lessons, pass/retry, offline sync and one-time awards.
5. Daily: exactly one challenge/day UTC, 10 questions default, streaks, rankings, no double page/session awards, UTC boundary tests, existing +30/+20 XP rules.
6. Campaign collection shows all explorers; exactly three starters open; locked cards visibly greyed but previewable and accessible; unlock conditions shown.
7. Completing any starter opens Zheng He and Magellan once; switching campaigns preserves checkpoints; locked campaign cannot be entered by API bypass.
8. Marco Polo has 5 chapter structures and 25 level slots in order; route nodes, source status and question availability are visible; **do not claim full playable completion until reviewed content is populated**.
9. Chapter badges, campaign badges, XP/GeoPoints are awarded exactly once; Hall of Legends trophies remain independent.
10. Historical uncertainty, Indigenous perspectives, dates and currency provenance are editorially checked.
11. RLS, transaction retries, account reinstall, offline replay, duplicate completion, time boundaries, small screens, accessibility and Android+iOS builds tested.

## 9. Deliverables
Provide actual changed code, SQL migrations/seeds, config files, content-gap CSV/Markdown, route/story outlines, QA and test results, before/after navigation summary, changed-file list, screenshots/previews when available, deployment/build instructions, and unresolved blockers. Work incrementally; do not claim unexecuted tests passed. **Implement this specification, not merely produce another plan.**

---
# APPENDIX — FULL ORIGINAL v1.3 BASELINE (preserved)
The original v1.3 text follows in full. New v1.4 sections above override only explicit conflicts (e.g., 4-tab navigation becomes 5-tab navigation).
---

# GeoMaster — Master Integration & Complete Implementation Specification v1.3

**Status:** consolidated implementation contract; replaces v1.2 and any hypothetical `GeoMaster_Master_Integration_Prompt_v1.1.md`. No v1.1 *Master Integration* document is required.

**Inputs required:** this file, `GEOMASTER_STYLE_GUIDE.md` (the user's own design guide), `GeoMaster_520_Questions_and_Visuals.zip` (or its JSON and visual assets), and the existing source repository. The style guide has not been provided here: **do not fabricate its contents**. The previous `GeoMaster_AI_Coding_Agent_Prompt_v1.1.md` is optional historical background, **not a dependency**. If it exists, read it for compatibility but this v1.3 document wins for functional rules; style guide wins for appearance, subject to accessibility/security.

## A. Definitive decisions and configuration (new in v1.3)

The following numerical thresholds and mechanics are **new proposed v1.3 defaults**, not recovered September decisions. They are now explicitly authorized as initial implementation defaults, kept in versioned database configuration and adjustable by administrators. Never hardcode them into UI widgets.

### A1. XP and nine rank thresholds

Overall lifetime *verified* XP determines the rank; XP never decreases. Rank unlock is automatic and idempotent. **Rank thresholds are cumulative minimum XP**:

| Rank | Key | Cumulative XP | Legend |
|---|---|---:|---|
| Tourist | `tourist` | 0 | Marco Polo |
| Traveler | `traveler` | 500 | Ibn Battuta |
| Explorer | `explorer` | 1,500 | Zheng He |
| Navigator | `navigator` | 3,500 | Ferdinand Magellan |
| Cartographer | `cartographer` | 7,000 | Gerardus Mercator |
| Geographer | `geographer` | 12,000 | Alexander von Humboldt |
| World Expert | `world_expert` | 20,000 | Al-Biruni |
| Master Geographer | `master_geographer` | 32,000 | Eratosthenes |
| World Master | `world_master` | 50,000 | Leonardo da Vinci |

XP award rules, **first eligible completion per question per UTC day**: correct practice answer +10 XP; incorrect answer +2 XP for genuine completed attempts; completed 10-question lesson +20 XP once per lesson per UTC day; first daily challenge completion +30 XP once/day; daily perfect-score bonus +20 XP once/day. Cap practice XP to 300/day and total noncompetitive XP to 400/day; daily challenge awards are separate and capped at 50/day. Replays do not generate repeat awards for the same question/day. Admin-adjustable XP policies are versioned and ledgered; a change is prospective, never retroactively rewrite earned XP. Server must validate all permanent awards; offline practice rewards are provisional until synced and validated. No XP for simply opening a screen or purchasing anything. Level numbers, if shown, are cosmetic sublevels computed from a separately versioned formula and must not conflict with rank thresholds.

### A2. League system — fully specified

**League tiers (ascending):** `bronze`, `silver`, `gold`, `platinum`, `diamond`, `world_elite`. This is separate from the nine XP ranks and Hall of Legends. Seasons run **Monday 00:00 UTC through Sunday 23:59:59 UTC**. New players enter Bronze on first verified ranked participation. Use **groups of up to 30 players** within the same tier, assigned by backend deterministically and without reshuffling during a season; unfilled groups are allowed. No fabricated bots.

**League points (LP):** eligible daily challenge = +10 LP for completion plus +2 per correct answer (maximum 30 LP for a 10-question challenge); first 3 verified asynchronous ranked battles/day = +15 LP for win, +7 LP for draw, +3 LP for loss. A player may receive LP only once per daily challenge and for at most three battles/day. Practice, hints, purchases and unverified/offline play yield zero LP. Ranking sorts by LP descending, then verified daily-challenge correct answers descending, then earliest timestamp reaching final LP, then stable user ID. Record UTC timestamps and award idempotency keys.

**Season movement:** In groups with **10+ active participants** (active = at least one LP-earning activity), top 20% (ceil) promote one tier, bottom 20% (floor) relegate one tier; others remain. At most one tier change per season. In groups with fewer than 10 active participants, no relegation; promote top 1 if at least 3 active participants. Bronze cannot relegate; World Elite cannot promote. Inactive users (0 LP) are not eligible for promotion and do not count as active; they retain their tier and are excluded from bottom-percent calculations. Group ranks and promotions are snapshotted in a single idempotent server-side season-close transaction. For a tie across a boundary use the stated tie-breakers; never arbitrarily promote an extra tied player. Store season and scoring-policy version on every record. Daily and weekly boundaries always UTC. No monetary prize or wagering mechanics.

**Battle specification:** initial ranked mode is asynchronous, not live multiplayer. Opponents answer the same versioned 10-question set without receiving answers until their attempt is finalized; higher correct count wins, then shorter valid completion time, else draw. A player may complete a maximum of three LP-eligible battles per UTC day; subsequent battles are unranked. Avoid matching an account against itself, rate-limit retries and use server-validated timestamps. An unanswered/abandoned battle yields no LP. If there is insufficient reviewed content, keep ranked mode disabled and allow sandbox simulation only.

### A3. Definitive country scope

Exactly **195 country records**: **193 UN member states + Holy See and State of Palestine (UN non-member observer states)**. The separately supplied `GeoMaster_Country_Catalog_195_v1.3.json` is the **canonical explicit allowlist**; embed/copy it into the repository under `assets/data/` and create an idempotent seed migration. Its stable keys are ISO 3166-1 alpha-2/alpha-3; names are display labels and may change without changing IDs. **Do not add Taiwan, Kosovo, dependencies or territories to the 195 mastery denominator.** This is a content-scope convention, not a judgment on sovereignty or disputed status. Other places may appear as geographic/historical question topics, clearly labeled. Include source/provenance notes and support localized names, boundary/map-data caveats, and editorial review. For Palestine and Holy See, store the chosen code conventions and check map asset coverage; never silently drop either if an SVG map lacks it. Country mastery count must never exceed 195.

**Country mastery:** track per-country verified mastery score 0–100, distinct from subject mastery. Score = average of the last up to 10 verified, country-linked practice answers (correct=100, incorrect=0) with a minimum of 5 distinct question IDs across at least 2 distinct sessions on separate UTC dates; until minimum evidence, status is `learning`. `mastered` requires score >=80 and at least 5 distinct question IDs, at least 2 dates and at least 2 content types (e.g. map and capital/flag). For score decline below 80 after later reviewed practice, mark `review_due`, but keep lifetime mastered achievement separately for historical statistics; X/195 **current mastered** counts only `mastered`. Do not assign country mastery to unrelated astronomy/history questions without a legitimate country relation. Category mastery is separately measured by verified question accuracy and topic coverage, with clear versioned rules.

### A4. Category trophy tiers and mentors

Seven category guides and nine rank legends remain as in v1.2. **Category bronze:** 20 distinct verified correct questions in category, across >=2 subtopics. **Silver:** 75 distinct verified correct questions, >=4 subtopics, >=75% accuracy across last 50 verified attempts. **Gold:** 200 distinct verified correct questions, >=5 subtopics, >=85% accuracy across last 100 verified attempts, on >=5 different UTC dates. If category has insufficient approved question inventory, display trophy as `not_yet_available`, never award by repeating one item. Earned trophies remain earned; criteria changes require versioned award records. One `historical_people` record for Ibn Battuta, two separate roles. All trophies are cosmetic, not purchasable competitive boosts.

### A5. Content model and moderation

Use seven exact category slugs from v1.2. Each question has one primary category, optional secondary categories, era, region, difficulty 1–5, answer format, visual metadata/alt text, explanation, source citations/URLs and license status. Editorial states: `draft_unverified`, `needs_review`, `approved`, `rejected`, `retired`. Only `approved` questions with valid rights and references can be served in ranked games. All **520 supplied questions remain draft** on import; test-only mode may use them without granting permanent XP, LP or collectible unlocks. Do not silently promote them to approved. For ambiguous historical questions, require precise time frame and wording. For politics/economics, require data reference date, definition and source. Include audit and human review workflows.

### A6. Required database details and permissions

Use the complete table inventory from the v1.2 section below, plus `game_policy_versions`, `xp_rank_thresholds`, `league_tiers`, `league_groups`, `league_scoring_rules`, `league_season_snapshots`, `country_catalog_versions`, `user_country_mastery_evidence`, `category_trophy_rules`, `question_editorial_events`, and `award_idempotency_keys`. Key constraints: unique `(season_id,user_id)` membership; unique `(user_id,source_event_id,award_type)` ledger awards; unique `(question_id,revision)` revision; unique `(country_iso2)`; unique `(category_slug)`; unique `(historical_person_id,role_type,role_key)`. Define indices for player/season/category queries and enforce RLS on every exposed table. Public reads only for non-sensitive approved content and public profile fields; private progress restricted to owner; admin-only editing and approval; competitive answer keys never exposed pre-submit. Privileged scoring and league close run server-side in transactions with replay/race protection. Include migrations, seeds, rollback notes, tests and example environment file without secrets.

### A7. Concrete routes, offline sync and release

Flutter routes: `/onboarding`, `/home`, `/learn`, `/learn/:category`, `/quiz/:sessionId`, `/results/:sessionId`, `/compete`, `/compete/daily`, `/compete/battle/:id`, `/compete/leagues`, `/profile`, `/profile/hall`, `/profile/hall/:roleId`, `/profile/mastery`, `/countries/:iso2`, `/settings`, `/premium`. Four persistent tabs Home/Learn/Compete/Profile. Guest users may play sandbox learning locally; permanent awards/sync require account authentication. Use Drift local storage and an idempotent event outbox with UUID, source timestamp, schema/content version and server acknowledgment; do not trust client clocks for reward eligibility. Detect stale question revisions; never overwrite newer server progress with stale local values. Display offline/sync status and handle conflict/retry. Both Android and iOS launch together; if iOS signing unavailable, configure macOS CI and report blocked signing steps rather than claim success. App-store age/consent, account deletion, privacy policy, rights for portraits, and subscription restoration are required.

### A8. Implementation order and explicit no-missing-document rule

1. Read this v1.3 specification, the user-supplied style guide, question ZIP/JSON, and repo. **Never request `GeoMaster_Master_Integration_Prompt_v1.1.md`.** No XP/league/country specifications are missing: use A1–A3 and the country JSON.
2. Audit files and list blockers; the style guide is required for actual UI work, and bank assets required for import. Do not invent either.
3. Integrate design tokens, migrations, country allowlist, categories, ranks, leagues, Hall of Legends, editorial states.
4. Import 520 questions into draft sandbox; validate assets, category mapping, question integrity and run QA reports.
5. Build functional learning, offline sync, mastery and secure scoring, then ranked modes using approved content only.
6. Implement character guides, unlocks and collectible screens; integrate analytics/ads/premium only with consent and store compliance.
7. Run tests for rank boundaries (0,499,500,1499,1500,49999,50000), country count/uniqueness (195), promotion/relegation with small/large groups, duplicate award prevention, question review gating, import repeatability, RLS, offline replay and Android/iOS builds.

**Deliverables:** functional code, SQL migrations/seeds, updated README, QA reports, test results, change log, build instructions and unresolved issues. Work in milestones and do not claim unrun tests passed.

---

## B. Preserved v1.2 functional requirements (incorporated verbatim below)

# GeoMaster — Master Integration & Implementation Prompt v1.2

You are my senior Flutter/Dart architect, Supabase/PostgreSQL engineer, mobile UI implementer, educational game designer, content-pipeline engineer and QA lead. **Integrate three project inputs into one working, tested Android+iOS app**: (A) the existing GeoMaster product/engineering prompt, (B) my independently created `GEOMASTER_STYLE_GUIDE.md`, and (C) my 520-question testing bank and accompanying visuals. Implement the **seven-category** knowledge system and **GeoMaster Hall of Legends** described below. Do not merely summarize these files: implement the application incrementally, test it, and report what works.

## 0. Read these files before editing code

Find and read in full, in this priority order:
1. `GEOMASTER_STYLE_GUIDE.md` — **authoritative visual design specification**. It is a user-authored file and is NOT reproduced in this prompt. If it is missing, stop before any visual/UI implementation and ask me for it. Never invent its contents.
2. `GeoMaster_AI_Coding_Agent_Prompt_v1.1.md` (or the latest original GeoMaster prompt in the repository) — baseline product architecture and rules. If unavailable, use this document as the functional baseline and explicitly report the missing file.
3. `GeoMaster_520_Questions_and_Visuals.zip` and/or `GeoMaster_520_Test_Questions.json`, `GeoMaster_520_Test_Questions.csv` — **520 draft test questions**, including original IDs `GM-0001` through `GM-0520`, and SVG visuals. Prefer the ZIP as the asset package and JSON as canonical structured data; reconcile counts and checksums if both are provided. If absent, report and do not fabricate data.
4. Existing repository source code, migrations, environment templates, tests and documentation. Inspect before modifying; preserve functioning features.

**Conflict precedence:** explicit requirements in this v1.2 prompt > style guide for all visual matters > v1.1 prompt for existing functional architecture > existing code where compatible. For nonvisual behavior, v1.2 > v1.1. If the style guide conflicts with accessibility, platform security or app-store compliance, document the conflict and implement a safe accessible solution. Never overwrite the style guide; implement it via centralized tokens/components so future edits are easy.

First produce a short **integration audit**: files found/missing, current stack and functionality, design guide tokens and components discovered, schema of the question bank, migration impact, conflicts and execution plan. Then proceed phase by phase; ask only about genuinely blocking missing files/credentials or decisions.

## 1. Preserve the original GeoMaster concept

- Product: **GeoMaster** — balanced learning and competition, launching on **Android and iOS together**.
- Tagline/progress: **Master the World — X/195**, with country mastery independent of mastery in other subjects.
- Four primary bottom tabs: **Home / Learn / Compete / Profile**.
- Original gameplay: **Map Challenge, Flags, Capitals, Country Battle, Data Battle, Daily World Challenge**.
- Separate systems: XP/levels, country mastery, subject mastery, weekly leagues/rankings, GeoPoints wallet, streaks, badges, cosmetics and avatar ranks. No pay-to-win or purchasable knowledge badges.
- Nine original player ranks, in order: **Tourist, Traveler, Explorer, Navigator, Cartographer, Geographer, World Expert, Master Geographer, World Master**.
- Original stack: Flutter/Dart, Supabase Auth/Postgres/RLS/Storage/Edge Functions, local SQLite/Drift, Firebase Analytics/Crashlytics/opt-in Messaging, AdMob (consent-gated), RevenueCat, GitHub Actions. Prefer Riverpod and go_router unless existing architecture strongly warrants an alternative.
- Offline learning with later sync; competitive answers and score validation remain server-authoritative.

## 2. Seven main subject categories (mandatory)

Keep these seven first-class categories, with stable slugs, display names, subcategories, filters and independent mastery:

1. `geography_nature` — **Geography & Nature**: countries, capitals, flags, rivers, mountains, ranges, lakes, seas, oceans, deserts, islands, climate, landforms, maps and natural landmarks.
2. `history_civilizations` — **History & Civilizations**: ancient/medieval/modern periods, empires, changing borders, kingdoms, wars, treaties, historical coins/currencies, trade routes and timelines.
3. `economics_trade` — **Economics & Trade**: GDP, inflation, monetary systems, historical and present currencies, resources, industries, commerce, trade routes, economic institutions; date/metric/source required for dynamic comparisons.
4. `politics_world_affairs` — **Politics & World Affairs**: political systems, institutions, constitutions, treaties, historical geopolitics and political geography; factual, nonpartisan framing.
5. `space_astronomy` — **Space & Astronomy**: planets, dwarf planets, moons, comets, asteroids, stars, galaxies, constellations, nebulae, discoveries and missions.
6. `explorers_pioneers_discoverers` — **Explorers, Pioneers & Discoverers**: explorers/travelers, voyagers/navigators, astronomers/space discoverers, scientific pioneers, spaceflight pioneers, cartographers and their discoveries. Include questions about *who* discovered a planet, moon, river source, region, etc., and *when/how*; distinguish Indigenous or prior knowledge from later European records; avoid unqualified 'discovered' claims where inappropriate.
7. `connected_world` — **Connected World**: interdisciplinary questions connecting present-day geography with historical borders, rivers and trade, medieval coinage and regional politics, space discoveries and historical chronology, economics and exploration.

Questions may have a primary category and multiple secondary tags, but **only one primary category** for quotas and progression. A question on Galileo's discovery of Jupiter's moons may primarily belong to Explorers/Pioneers and secondarily Space/Astronomy. Add region, era, difficulty (1–5), topic, type and optional person/space-object tags.

**Question quality:** four plausible options for multiple choice, one defensible answer, informative explanation, source/provenance and editorial status. Historical questions must specify the time frame and distinguish formal political membership from military occupation; medieval currency questions must specify region/period and avoid claiming uniform monetary systems. Time-sensitive political/economic questions need a reference year, measure and credible source. Do not infer factual verification from an AI-generated explanation.

## 3. GeoMaster Hall of Legends (mandatory)

Implement **two distinct historical-character collections**: 9 rank legends and 7 category guides. Keep them separate from ordinary question subjects and avoid confusion when the same person appears elsewhere.

### 3a. Rank legends (9 unlockable trophies)

| Rank | Historical figure | Trophy |
|---|---|---|
| Tourist | Marco Polo | Traveler's Compass |
| Traveler | Ibn Battuta | Golden Travel Journal |
| Explorer | Zheng He | Treasure Fleet Ship |
| Navigator | Ferdinand Magellan | Ocean Astrolabe |
| Cartographer | Gerardus Mercator | Golden World Atlas |
| Geographer | Alexander von Humboldt | Earth's Ecosystem Globe |
| World Expert | Al-Biruni | Celestial Globe |
| Master Geographer | Eratosthenes | Golden Earth Sphere |
| World Master | Leonardo da Vinci | Crown of Knowledge |

Unlock based on validated overall rank progression; show biography, dates, historical region, historical contribution and collectible trophy. Explain that Magellan led but did not personally complete the first circumnavigation (Elcano completed it). Historical portrayals must be clearly stylized and educational, not presented as verified likenesses or real quotes.

### 3b. Category guides (7 mentors)

| Category | Figure | Guide title | Trophy |
|---|---|---|---|
| Geography & Nature | Strabo | The Atlas Keeper | Golden Atlas |
| History & Civilizations | Herodotus | The Timekeeper | Scroll of Ages |
| Economics & Trade | Adam Smith | The Market Sage | Golden Balance |
| Politics & World Affairs | Aristotle | The Statesman | Pillars of Wisdom |
| Space & Astronomy | Galileo Galilei | The Stargazer | Celestial Telescope |
| Connected World | Hypatia of Alexandria | The Knowledge Weaver | Orb of Knowledge |
| Explorers, Pioneers & Discoverers | Ibn Battuta | The Pathfinder | Explorer's Journal |

Ibn Battuta intentionally serves as both the Traveler rank legend and Explorers category mentor: **one historical-person record with two distinct character roles/collectibles**, not duplicate people. If the user later prefers another guide, make the assignment data-driven.

**Hall of Legends UI:** accessible from Profile and contextual category pages; separate `Rank Legends` and `Category Guides` tabs; locked/unlocked states; character portrait, biography, associated achievements, bronze/silver/gold category trophy tiers, collectible detail pages and optional mentor dialogue during lessons. Rank legends unlock via rank; category trophies unlock via verified category performance. Mentor hints must not reveal competitive answers. No fabricated historical quotes. Voice/animation is optional later; MVP supports portrait, short educational dialogue and simple animations.

**Art direction:** `GEOMASTER_STYLE_GUIDE.md` controls colors, fonts, spacing, cards, icons, illustrations and dark/light themes. Historical portraits should be original consistent stylized illustrations or properly licensed assets, with attribution/license records and fallbacks. **Do not scrape copyrighted images or assume web images are free to reuse.** Provide placeholder artwork where rights or assets are unavailable, without pretending placeholders are authentic portraits.

## 4. Screen map and user flows

- Onboarding: goals, language, privacy, age-appropriate settings, account/guest mode.
- Home: X/195 countries, subject mastery highlights, XP/streak, daily challenge, resume learning, league position, featured guide.
- Learn: **seven** subject tiles, subcategories, geography/era/difficulty filters, guide portraits, lessons and review queue.
- Question player: text/visual multiple choice, flag/map, diagrams, explanations, zoomable visuals, accessible text fallback; appropriate question formats and source context.
- Results: accuracy, verified XP, subject mastery, country mastery where applicable, badges and next-step CTA.
- Compete: Country Battle, Data Battle, mixed daily challenge, category challenges, weekly league, fair leaderboards.
- Profile: rank legend, achievements, GeoPoints, cosmetics, **Hall of Legends** entry and collections.
- Hall of Legends: collection overview, rank legends, category guides, locked/unlocked trophies, detail and biography.
- Country detail/world mastery map; category mastery dashboard; premium/store; settings, accessibility, consent, export and delete.

Implement navigation and UI using the style guide's actual components, not invented mockups. Responsive phone layouts, dynamic text sizes, screen-reader labels, reduced motion, high contrast, light/dark themes and Android/iOS safe areas are mandatory.

## 5. Database and trusted game logic

Create idempotent, versioned Supabase SQL migrations, RLS and indexes. Adapt to existing schema rather than blindly replacing it. Minimum entities:

- `profiles`, `user_settings`, `device_tokens`.
- `subject_categories`, `subject_subcategories`, `question_topics`, `question_topic_links`.
- `country_catalog`, `country_facts`, `content_versions`.
- `questions`, `question_options`, `question_assets`, `question_asset_links`, `question_sources`, `question_reviews`, `question_revisions`.
- `lessons`, `lesson_questions`, `user_learning_sessions`, `user_answers`, `country_mastery`, `subject_mastery`, `review_schedule`.
- `xp_ledger`, `geopoints_ledger`, `badge_definitions`, `user_badges`.
- `daily_challenges`, `competition_attempts`, `competition_answers`, `leagues`, `league_seasons`, `league_memberships`, `friendships`.
- `historical_people` (unique person), `character_roles` (rank_legend/category_guide), `rank_definitions`, `category_guide_assignments`, `trophy_definitions`, `user_trophies`, `mentor_dialogue`, `character_art_assets`.
- `cosmetic_catalog`, `user_cosmetics`, `store_purchases`, `subscriptions`.

Use normalized keys, unique constraints, check constraints and foreign keys. Seed seven categories, nine ranks, 15 unique historical people where applicable (the two Ibn Battuta roles share one record; total distinct people should be calculated from actual names), 16 role assignments (9+7), and trophy definitions. Historical content must have editorial status and source metadata. Note that exact distinct person count is **15** because Ibn Battuta is assigned twice.

**Security:** never expose active ranked-game answer keys to the client before submission; enforce user-scoped RLS; use server-side scoring, idempotent XP/currency awards, rate limits and replay protection; validate RevenueCat webhooks and entitlement states; never put service-role secrets in the app. Separate provisional offline XP from verified ranked outcomes. Content editorial status must gate live ranked use.

## 6. Import and validate the 520-question test bank

Expected JSON shape: root object with `schema_version`, `content_version`, `status`, `question_count`, `questions`. Each question contains `id` (`GM-0001`..`GM-0520`), `category`, `subcategory`, `question`, `options` (array of four), `correct_option` (zero-based), `correct_answer`, `explanation`, `difficulty` (1–5), `visual_asset` (nullable path such as `assets/river_1.svg`), `period`, `source_hint`, `review_status` (`draft_unverified`), `language`, `question_type`.

Tasks:
1. Inspect ZIP structure and JSON before import; inventory all visual paths and ensure no ZIP traversal or unsafe SVG content.
2. Verify exactly **520 unique IDs**, with original 500 preserved and 20 new explorer questions (`GM-0501`..`GM-0520`). Do not delete or overwrite the first 500; preserve IDs, question wording and answers unless a reviewed correction is explicitly approved.
3. Map original category strings to stable slugs; ensure all seven categories appear. Import image references, alt text and attribution metadata; use explicit placeholders for missing metadata, not invented licensing.
4. Validate four nonempty unique choices, zero-based correct index, matching `correct_answer`, explanation, difficulty, duplicate/near-duplicate prompts, visual path existence, consistent type, UTF-8, escaping, and date-sensitive facts. Produce a **QA report** and a reject/quarantine list.
5. Import via an idempotent, transactional seed command (e.g. `dart run tool/import_questions.dart` or a well-documented Python/SQL script). Preserve original raw JSON in a versioned archive. No duplicate rows on rerun.
6. **Draft test content only:** create a development/test mode where all 520 questions can be played and visuals inspected, but do not silently mark as verified or put them into production ranked games. A source hint is not a verified citation.
7. Build an admin/editorial path for approving corrected questions with evidence and version history. Avoid revealing answer keys in public read endpoints for competitive content.
8. Show import metrics by category, difficulty, visual/nonvisual, approved/draft, errors, and original/new question cohorts.

## 7. Build order and deliverables

**Phase A — Audit:** inspect inputs, produce integration matrix, verify style-guide availability, inspect current repository and 520 bank; list blockers.

**Phase B — Foundation:** integrate style tokens and reusable components, Flutter routing/state management, Supabase migrations/RLS, content models, CI and tests.

**Phase C — Test content:** secure idempotent import, visual asset pipeline, QA reports, 520-question sandbox and answer explanations.

**Phase D — Gameplay:** Home/Learn/Compete/Profile, seven subject flows, original geography modes, offline lessons/sync, mastery and trusted scoring.

**Phase E — Hall of Legends:** historical-person catalog, 9 rank legends, 7 category mentors, trophy rules, Hall screens, biographies, unlock tests and placeholder/licensed art.

**Phase F — Monetization & release:** AdMob/consent, RevenueCat/restore, Firebase, accessibility, localization readiness, privacy/data deletion, Android+iOS beta builds and app-store checklists.

At the end of each phase provide: files changed, schema migrations, screenshots or running previews where possible, commands run, test results, unresolved issues and next actions. Never claim a build passed if it was not executed. If iOS build requires a macOS runner unavailable locally, clearly report that limitation and configure CI appropriately.

## 8. Definition of done

- The existing app and design guide have been integrated without destroying existing work.
- Seven categories are visible and selectable; both country and subject mastery are tracked separately.
- 520 questions import once, re-import without duplication, and remain draft-only until verified.
- Visual questions load safely with alt text, fallback and zoom where appropriate.
- Home/Learn/Compete/Profile work on Android and iOS targets.
- Hall of Legends contains 9 rank legends + 7 category guides, with correct role assignments, historically responsible biographies, and earned-only unlocks.
- Offline learning syncs safely; ranked scores, XP and GeoPoints are server-authoritative.
- Automated tests cover import, migration, category mapping, trophy unlocks, answer validation, RLS and offline sync; CI is configured for both platforms.
- README explains local setup, env variables, seed command, test commands, asset licensing and release workflow.

**Start now:** read the named files, audit the repository and present a concrete implementation plan; then execute Phase B and Phase C first. Do not redesign the UI from scratch or replace the user's style guide with your own aesthetics.
