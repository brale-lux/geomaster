# GeoMaster v1.4 integration report

Spec: [`GeoMaster_Master_Integration_Prompt_v1.4.md`](GeoMaster_Master_Integration_Prompt_v1.4.md) (authoritative).
Tracking: [`GeoMaster_v1.4_Coding_Agent_Checklist.md`](GeoMaster_v1.4_Coding_Agent_Checklist.md), with evidence in §7 below.
Branch `claude/project-thread-n4nok2`, stacked on `data-foundation-and-question-import` (PR #1, not yet merged).

## 1. Phase 0 audit

What the repository held before this change:

- **Database (v1.3):** Supabase migrations for profiles, the 7 categories, 9 XP ranks, 6 leagues with seasons,
  195-country catalogue and mastery, Hall of Legends (rank legends and category guides), versioned
  `game_policy_versions`, `xp_ledger` with idempotency keys, `daily_challenges` / `competition_attempts` tables
  (no scheduling or scoring functions), `user_learning_sessions` (empty shell), editorial and sandbox RPCs.
- **Content:** the 520-question bank (GM-0001–GM-0520), all `draft_unverified`, 27 question SVGs, art pack, 195 flags.
- **App:** none. There was no Flutter project, so there were no existing screens or user progress on devices.
  "Navigation before" therefore means the v1.3 spec (A7): four tabs, Home / Learn / Compete / Profile.
- **Design inputs:** `design/` copies of the style guide, tokens and theme. The copies in project files are one
  revision older than the repository (they lack the Ibn Battuta "Pathfinder" guide row added at the owner's request
  on 2026-11-16); the repository copies were kept, unchanged.

### Preserve / change / add

| Area | Preserve | Change (additive only) | Add |
|---|---|---|---|
| Categories, ranks, leagues, countries, Hall of Legends | All rows and rules | — | — |
| Question bank | IDs, answers, assets, draft status | New link tables only | Campaign/learning candidate links (`candidate`, never auto-approved) |
| Policies | v1.3 XP awards and caps | Policy key check widened | `learning`, `daily_challenge`, `campaign_unlocks`, `campaign_rewards` |
| `xp_ledger`, `user_answers` | Rows, idempotency | `campaign_award` type, `campaign` mode | — |
| `user_learning_sessions` | Rows | Node, question list, status, score, sandbox columns | Curriculum tables |
| `daily_challenges`, `competition_attempts` | Rows | Content mode, window check, question list, score columns; unique per (date, mode) | `daily_streaks`, `daily_challenge_attempts` view |
| `badge_definitions`, `user_badges` | Rows | `badge_kind`, art and award-source columns | Campaign and chapter badges (separate from Hall trophies) |
| Navigation | v1.3 A7 routes and deep links | — | Campaigns tab, `/campaigns/:slug`, `/profile/collection` |

## 2. Migrations, risk and rollback

Twelve migrations, `20261130000100` to `20261130000710`. All are idempotent (`if not exists`, `on conflict`,
guarded constraint swaps) and additive: no table or column is dropped, no row is deleted or rewritten.

| Risk | Mitigation |
|---|---|
| Replacing `daily_challenges` unique(date) with unique(date, content_mode) | Existing rows default to `production`, so no conflicts; tested on re-apply |
| Widened check constraints | Done through a helper that drops and re-adds the named check in one transaction |
| New SECURITY DEFINER functions | `search_path` pinned; every internal `_function` is service_role only; clients get thin `auth.uid()` wrappers |
| Seeds re-run | `on conflict do update` on stable keys; test runner applies all migrations twice |

**Before applying in production:** take a Supabase backup (`supabase db dump` or a PITR point).
**Rollback:** [`supabase/rollback/20261130_v14_rollback.sql`](../supabase/rollback/20261130_v14_rollback.sql) is
manual. It drops v1.4 functions, views and tables, removes v1.4 policy rows, sandbox dailies and unearned campaign
badge definitions, and restores the date-only daily unique constraint. Added columns and widened checks are
left in place because they are nullable and ledger rows may use them (the script lists them for manual removal).
Apply → rollback → re-apply was run on the test database and succeeded. Rolling back removes v1.4 progress
(campaign, learning and streak rows); XP and GeoPoints already awarded stay in the ledgers, and earned campaign
badges stay in `user_badges`.

## 3. Navigation

Before (v1.3 spec): Home, Learn, Compete, Profile. After: **Home, Learn, Campaigns, Compete, Profile**
(bottom bar; navigation rail at ≥ 840 px). The Daily Challenge card is on both Home and Compete and opens
`/compete/daily`. Every v1.3 A7 route still resolves (`/quiz/:id`, `/results/:id`, `/countries/:iso2`,
`/compete/battle/:id`, `/compete/leagues`, `/profile/hall[/:roleId]`, `/profile/mastery`, `/settings`, `/premium`,
`/onboarding`); `/daily`, `/hall` and `/collection` redirect to their canonical paths.

## 4. Server API and policies

Client RPCs (authenticated only; all scoring, locks and awards are server-side):

| Mode | RPCs |
|---|---|
| Learning | `get_learning_map`, `start_learning_node`, `submit_learning_node` |
| Daily | `get_daily_status`, `start_daily_challenge`, `submit_daily_challenge`, `get_daily_review`, `get_daily_history`, `get_daily_leaderboard` |
| Campaigns | `get_campaign_collection`, `get_campaign_detail`, `set_active_campaign`, `start_campaign_level`, `submit_campaign_level` |
| Content ops (service_role) | `apply_v14_question_links()` |

Policy decisions (all stored in `game_policy_versions`, changeable without code):

- **Learning:** 5 tiers, 40 nodes (7 categories + mixed "World" per tier), pass threshold 70 %, 5–15 questions
  (default 10), beginner nodes open, later nodes need the matching node of the previous tier (rule groups:
  AND within a group, OR across groups). Per-answer XP uses the v1.3 practice rule and caps (300/day practice,
  400/day non-competitive); lesson-complete XP +20 at most once per node per UTC day.
- **Daily:** one challenge per UTC date, 10 questions interleaved across categories, 30-day freshness window,
  one attempt per user per day, 300 s grace after 00:00 UTC, +30 XP completion and +20 XP perfect (v1.3, cap 50),
  XP dated to the challenge date so a late-evening finish never eats the next day's cap. Answers and explanations
  are revealed only after the day closes. Leaderboards are ISO week / calendar month, production results only,
  guests and sandbox excluded, public names only.
- **Campaigns:** 3 starters; any one starter unlocks Zheng He and Magellan; Vasco da Gama needs Zheng He or
  Magellan; James Cook needs Magellan. Levels are sequential. Each chapter badge, campaign badge, and the
  100 XP + 50 GeoPoints campaign reward are granted exactly once.
- **Cap resolution (needs owner sign-off):** per-answer campaign XP counts toward the v1.3 caps; the one-time
  campaign completion award (100 XP) does not, so finishing a campaign late in the day is never silently
  capped. Recorded as `owner_signoff: pending` in the `campaign_rewards` policy.

## 5. Content status

- 0 of 520 questions are approved, so **no production daily, lesson or campaign level is reward-bearing yet.**
  Players see "not available yet"; testers can play draft content in a clearly labelled sandbox that never
  awards XP, LP, badges or streaks.
- Campaign plan: [`content/campaigns/explorer_campaigns_v1.json`](../content/campaigns/explorer_campaigns_v1.json).
  Marco Polo 5 chapters / 25 level slots, Columbus 20, Ibn Battuta 24. The four locked explorers are chapter
  outlines with planned level counts (20–25) but no invented levels.
- Gap report: [`reports/CAMPAIGN_CONTENT_GAP.md`](../reports/CAMPAIGN_CONTENT_GAP.md) (and `.csv`):
  **795 new route-specific questions** needed; 22 disputed or approximate route nodes flagged.
- Stories, coordinates and references are drafts. Columbus and Cook narratives name the impact on Indigenous
  peoples; "discovered" is rejected by the generator. All need editorial and historical review.

## 6. Tests run (2026-11-30)

| Command | Result |
|---|---|
| `python3 -m unittest discover -s tests -p 'test_*.py'` | 23 tests OK |
| `tests/run_db_tests.sh` (Postgres 16, migrations ×2, import ×2, linker ×2) | 10 suites PASS |
| `cd app && flutter analyze` | No issues |
| `cd app && flutter test` | 20 tests passed |
| Rollback: apply → rollback → re-apply | Succeeded |
| Web build screenshots (390×844) | [`docs/v14-screenshots/`](v14-screenshots/) |

**Not run here:** Android and iOS builds (no Android SDK or macOS in this environment). CI now has a `flutter`
job (analyze, test, `build apk --debug`) and an `ios-build` job (`build ios --no-codesign`); their first run is on
this PR. No screen-reader session on a real device; semantics labels are asserted in widget tests.

## 7. Checklist evidence

Legend: ✅ done and verified, 🟡 partly done, ⛔ blocked.

**1. Audit and safeguards**
- ✅ Read prompt, repo, style guide, bank, art — §1.
- ✅ Inventory — §1.
- ✅ Preserve/change/add matrix and blockers — §1, §8.
- ✅ Reversible migrations, no resets — §2; rollback tested.

**2. Foundation and navigation**
- ✅ Categories, ranks, leagues, 195 countries, Hall preserved — `tests/sql/10_reference_seed.sql` (counts unchanged plus 3 new people).
- ✅ Five destinations — widget test "five destinations".
- ✅ Daily from Home and Compete — widget tests.
- 🟡 Deep links and accessibility preserved — widget test "existing deep links resolve", 200 % text at 320×568 with no overflow; several destinations are placeholders (§8).

**3. Learning Mode**
- ✅ Five configurable tiers — `learning_tiers` seed, `70_v14_learning.sql`.
- ✅ Single and mixed lessons, prerequisites, progress — `70_v14_learning.sql`. 🟡 Review uses the existing v1.3 review schedule; no review UI.
- 🟡 Pass/retry, explanations, mastery, offline-safe sync — server side tested (replay is a no-op, resume with the same client id). The app has no question player or offline outbox yet.
- ✅ No duplicate XP on replay — `70_v14_learning.sql`.

**4. Daily Challenge**
- ✅ One UTC-dated 10-question challenge — `80_v14_daily.sql`.
- ✅ Status, streaks, history, weekly/monthly leaderboards — server tested; app shows status only (unavailable until content is approved).
- ✅ +30 / +20 once per day — `80_v14_daily.sql`.
- ✅ UTC rollover, retries, duplicates, server scoring — `80_v14_daily.sql`.

**5. Explorer Campaigns**
- ✅ Full catalogue visible; 3 starters; locked cards greyed, previewable, with requirements — `90_v14_campaigns.sql`, widget tests, screenshots.
- ✅ Any starter unlocks Zheng He and Magellan — SQL and Dart tests share the same cases.
- ✅ Switching keeps progress — `90_v14_campaigns.sql`.
- 🟡 Marco Polo 5 chapters / 25 ordered slots tied to the route — done; historical review pending.
- 🟡 20–30 levels planned for others — Columbus 20 and Ibn Battuta 24 as slots; locked four as outlines with planned counts only.
- ✅ Chapter rewards, unique badges, one-time XP/GP — `90_v14_campaigns.sql`. Badge art is placeholder.
- ✅ Campaign badges separate from Hall trophies — `badge_kind`, separate collection screen.

**6. Content and backend**
- ✅ 520 IDs, answers and assets preserved; unverified content sandbox-only — import tests, sandbox tests.
- ✅ Gap report — §5.
- ✅ Normalised data structures — migrations 0200–0400.
- ✅ Server prerequisites, scoring, idempotent awards, RLS — `95_v14_rls.sql` and the mode suites.
- 🟡 Versioned reward policies without cap conflicts — done; the cap resolution needs owner sign-off.

**7. Testing and release**
- 🟡 Locks/unlocks, resume, retries, duplicate awards, reinstall — server tested; offline sync on device not built.
- ✅ Mixed-category progress, streaks, date boundaries — SQL suites.
- ⛔ Historical accuracy and Indigenous perspectives verified — needs a human reviewer.
- 🟡 Small screens and screen readers — widget tests; ⛔ Android/iOS builds not run here (configured in CI).
- ✅ Report — this file and the PR.

**Final acceptance**
- ✅ Existing features and data preserved (additive migrations, seeds unchanged).
- 🟡 Three modes work as specified on the server; ⛔ not playable end to end until content is approved and the question player is built.
- ✅ Locked campaigns visible and previewable.
- ✅ Rewards and unlocks server-authoritative and once only.
- ✅ No draft content presented as approved (sandbox labels, no rewards).

## 8. Unresolved blockers

1. **Owner sign-off** on the campaign XP cap resolution (§4).
2. **Content approval:** 0 approved questions. Daily, lessons and campaigns stay unavailable to players until
   editors approve questions and confirm campaign links; 795 new campaign questions are needed.
3. **Historical and cultural review** of all campaign stories, coordinates and references.
4. **No Supabase project or credentials**, so the app runs on bundled preview data (`PreviewRepository`).
5. **iOS signing** is not configured; Android and iOS builds are untested until CI runs.
6. **Not built in the app yet:** question player, offline outbox (Drift), Hall of Legends, Mastery and Settings
   screens, daily history and leaderboard screens. Icons are Material outlined, not Lucide. Explorer and badge art
   and the route basemap are labelled placeholders.
7. Country mastery is not updated by the new modes (questions have no country links yet).
