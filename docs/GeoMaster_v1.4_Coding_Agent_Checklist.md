# GeoMaster v1.4 — Coding Agent Implementation Checklist

**Companion to:** `GeoMaster_Master_Integration_Prompt_v1.4.md`  
**Rule:** The master prompt is authoritative; use this checklist to track delivery. Mark tasks complete only after verifying them.

## 1. Audit and safeguards
- [ ] Read the entire v1.4 prompt, existing repository, `GEOMASTER_STYLE_GUIDE.md`, question bank, and existing artwork.
- [ ] Inventory working screens, routes, database tables, migrations, badges, ranks, leagues and current progress.
- [ ] Produce a preserve/change/add matrix and list missing files or blockers.
- [ ] Back up data and plan reversible migrations; do not reset existing users or progress.

## 2. Foundation and navigation
- [ ] Preserve the seven categories, nine XP ranks, six leagues, 195-country mastery and Hall of Legends.
- [ ] Implement five destinations: Home, Learn, Campaigns, Compete, Profile.
- [ ] Keep Daily Challenge accessible from Home and Compete.
- [ ] Preserve existing gameplay, visual design, artwork, deep links and accessibility.

## 3. Learning Mode
- [ ] Create five configurable learning tiers from Beginner to Expert.
- [ ] Support single-category and mixed-category lessons, prerequisites, progress and review.
- [ ] Implement pass/retry, explanations, mastery updates and offline-safe synchronization.
- [ ] Verify XP cannot be duplicated through replays.

## 4. Daily Challenge
- [ ] Create one UTC-dated, 10-question challenge per day.
- [ ] Add completion status, streaks, history and weekly/monthly leaderboards.
- [ ] Preserve v1.3 reward policy: +30 XP completion and +20 XP perfect score, once per day.
- [ ] Test UTC rollover, retries, duplicate attempts and server-side score validation.

## 5. Explorer Campaigns
- [ ] Show the complete explorer catalog from the beginning.
- [ ] Unlock Marco Polo, Christopher Columbus and Ibn Battuta initially.
- [ ] Display other explorers as greyed-out, accessible, previewable cards with clear unlock requirements.
- [ ] Unlock Zheng He and Magellan after completion of any starter campaign.
- [ ] Allow switching between unlocked campaigns without losing progress.
- [ ] Create Marco Polo's five chapters and 25 ordered level slots, each tied to a historically plausible route.
- [ ] Plan 20–30 levels for other explorers where historically/content-appropriate.
- [ ] Add chapter rewards, unique campaign badges and one-time XP/GeoPoints awards.
- [ ] Keep campaign badges separate from Hall of Legends rank trophies.

## 6. Content and backend
- [ ] Preserve all 520 original question IDs, answers and assets; keep unverified content in sandbox.
- [ ] Produce a content gap report for route-specific questions, maps and historically sourced narratives.
- [ ] Add normalized curriculum, campaign, unlock, attempt, reward and daily challenge data structures.
- [ ] Enforce server-side prerequisites, scoring, idempotent awards and row-level security.
- [ ] Version reward policies and avoid conflicts with existing XP caps.

## 7. Testing and release
- [ ] Test campaign locks/unlocks, resume, retries, offline sync, duplicate awards and account reinstall.
- [ ] Test mixed-category lesson progress, daily streaks and date boundaries.
- [ ] Verify historical accuracy, uncertainty notes, Indigenous perspectives and source references.
- [ ] Test small-screen layout, screen readers, Android and iOS builds.
- [ ] Report exact changed files, migrations, tests run/results, screenshots and unresolved blockers.

## Final acceptance
- [ ] Existing features and user progress preserved.
- [ ] All three gameplay modes work as specified.
- [ ] Locked campaigns are visible and previewable.
- [ ] Rewards and unlocks are server-authoritative and awarded only once.
- [ ] No draft/unverified content is incorrectly presented as production-approved.
- [ ] The coding agent provides evidence for every completed checkbox.

**Recommended execution order:** Audit → Database/security → Navigation → Learning → Daily Challenge → Campaigns → Content review → QA/release.
