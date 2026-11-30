-- GeoMaster 1.4 / 0400: Explorer Campaign Mode (v1.4 §4).
-- A campaign references the SAME historical_people row used by the Hall of Legends; campaign
-- badges live in badge_definitions/user_badges and never touch trophy_definitions/user_trophies.

create table if not exists public.explorer_campaigns (
  id                    uuid primary key default gen_random_uuid(),
  slug                  text not null unique check (slug ~ '^[a-z0-9_]{2,60}$'),
  historical_person_id  uuid not null unique references public.historical_people (id),
  title                 text not null,
  date_label            text not null,
  start_year            smallint not null,
  end_year              smallint not null check (end_year >= start_year),
  overview              text not null,
  route_summary         text not null,
  perspective_note      text,
  reference_list        text[] not null default '{}',
  is_starter            boolean not null default false,
  sort_order            smallint not null unique,
  -- Configurable per explorer (v1.4 §4.1: 20–30 for substantial campaigns, never forced).
  planned_level_count   smallint not null check (planned_level_count between 1 and 60),
  content_status        text not null default 'outline_only'
                          check (content_status in ('outline_only', 'level_slots_draft', 'content_in_review', 'ready')),
  -- Chapters/levels unlock in order unless configured otherwise.
  sequential_levels     boolean not null default true,
  editorial_status      text not null default 'draft_unverified'
                          check (editorial_status in ('draft_unverified', 'needs_review', 'approved', 'retired')),
  icon_key              text not null default 'route',
  art_bundle_path       text,
  is_placeholder_art    boolean not null default true,
  plan_version          text not null,
  created_at            timestamptz not null default now()
);

create table if not exists public.campaign_chapters (
  id                    uuid primary key default gen_random_uuid(),
  campaign_id           uuid not null references public.explorer_campaigns (id) on delete cascade,
  chapter_number        smallint not null check (chapter_number between 1 and 20),
  slug                  text not null check (slug ~ '^[a-z0-9_]{2,60}$'),
  title                 text not null,
  introduction          text not null,
  route_segment         text not null,
  recap                 text,
  planned_level_count   smallint not null default 0 check (planned_level_count >= 0),
  -- Illustrated route segment: placeholder until approved art exists.
  route_art_bundle_path text,
  is_placeholder_art    boolean not null default true,
  editorial_status      text not null default 'draft_unverified'
                          check (editorial_status in ('draft_unverified', 'needs_review', 'approved', 'retired')),
  unique (campaign_id, chapter_number),
  unique (campaign_id, slug)
);

create table if not exists public.campaign_map_nodes (
  id               uuid primary key default gen_random_uuid(),
  campaign_id      uuid not null references public.explorer_campaigns (id) on delete cascade,
  slug             text not null check (slug ~ '^[a-z0-9_]{2,80}$'),
  label            text not null,
  -- Curated historical region always present; lat/lon optional and approximate where marked.
  region_label     text not null,
  lat              numeric(8, 5) check (lat between -90 and 90),
  lon              numeric(8, 5) check (lon between -180 and 180),
  certainty        text not null check (certainty in ('documented', 'approximate', 'disputed')),
  coordinate_review text not null default 'pending' check (coordinate_review in ('pending', 'verified', 'rejected')),
  -- Screen-reader / low-bandwidth alternative to the map.
  accessible_description text not null,
  unique (campaign_id, slug),
  check ((lat is null) = (lon is null))
);

create table if not exists public.campaign_levels (
  id                    uuid primary key default gen_random_uuid(),
  campaign_id           uuid not null references public.explorer_campaigns (id) on delete cascade,
  chapter_id            uuid not null references public.campaign_chapters (id) on delete cascade,
  -- Global order within the campaign (1..N), used for chronological progression.
  level_number          smallint not null check (level_number between 1 and 60),
  slug                  text not null check (slug ~ '^[a-z0-9_]{2,80}$'),
  title                 text not null,
  map_node_id           uuid not null references public.campaign_map_nodes (id),
  timeframe_label       text not null,
  start_year            smallint not null,
  end_year              smallint not null check (end_year >= start_year),
  story_passage         text not null check (char_length(story_passage) between 20 and 1200),
  learning_objectives   text[] not null check (cardinality(learning_objectives) >= 1),
  narrative_basis       text not null check (narrative_basis in ('documented', 'account_only', 'disputed', 'later_retelling')),
  question_count        smallint not null default 5 check (question_count between 5 and 10),
  pass_threshold        numeric(4, 3) not null default 0.700 check (pass_threshold > 0 and pass_threshold <= 1),
  source_status         text not null default 'unverified'
                          check (source_status in ('unverified', 'partially_sourced', 'sourced', 'verified')),
  editorial_status      text not null default 'draft_unverified'
                          check (editorial_status in ('draft_unverified', 'needs_review', 'approved', 'retired')),
  unique (campaign_id, level_number),
  unique (campaign_id, slug)
);
create index if not exists campaign_levels_chapter_idx on public.campaign_levels (chapter_id, level_number);

-- Mixed category tags per level (questions keep their own single primary category).
create table if not exists public.campaign_level_categories (
  level_id       uuid not null references public.campaign_levels (id) on delete cascade,
  category_slug  text not null references public.subject_categories (slug) on update cascade,
  is_primary     boolean not null default false,
  primary key (level_id, category_slug)
);
create unique index if not exists campaign_level_one_primary
  on public.campaign_level_categories (level_id) where is_primary;

create table if not exists public.campaign_level_questions (
  level_id     uuid not null references public.campaign_levels (id) on delete cascade,
  question_id  uuid not null references public.questions (id),
  position     smallint not null,
  -- 'candidate' = draft link proposed for review; 'confirmed' = editor approved the fit.
  link_status  text not null default 'candidate' check (link_status in ('candidate', 'confirmed')),
  primary key (level_id, question_id),
  unique (level_id, position)
);
create index if not exists campaign_level_questions_q_idx on public.campaign_level_questions (question_id);

create table if not exists public.campaign_level_sources (
  id           uuid primary key default gen_random_uuid(),
  level_id     uuid references public.campaign_levels (id) on delete cascade,
  campaign_id  uuid references public.explorer_campaigns (id) on delete cascade,
  citation     text not null,
  url          text check (url is null or url ~ '^https://'),
  status       text not null default 'unverified_reference'
                 check (status in ('unverified_reference', 'checked', 'rejected')),
  check ((level_id is null) <> (campaign_id is null))
);

-- Versioned unlock rules: rows with the same rule_group are ANDed; any satisfied group unlocks.
create table if not exists public.campaign_unlock_rules (
  id                     uuid primary key default gen_random_uuid(),
  policy_version_id      uuid not null references public.game_policy_versions (id),
  target_campaign_id     uuid not null references public.explorer_campaigns (id) on delete cascade,
  rule_group             smallint not null check (rule_group >= 1),
  rule_type              text not null check (rule_type in ('starter', 'campaign_completed')),
  requires_campaign_id   uuid references public.explorer_campaigns (id) on delete cascade,
  check ((rule_type = 'starter') = (requires_campaign_id is null)),
  check (requires_campaign_id is distinct from target_campaign_id)
);
create unique index if not exists campaign_unlock_rules_unique
  on public.campaign_unlock_rules (policy_version_id, target_campaign_id, rule_group,
                                   coalesce(requires_campaign_id, '00000000-0000-0000-0000-000000000000'::uuid));

create table if not exists public.campaign_reward_definitions (
  id                 uuid primary key default gen_random_uuid(),
  policy_version_id  uuid not null references public.game_policy_versions (id),
  campaign_id        uuid not null references public.explorer_campaigns (id) on delete cascade,
  chapter_id         uuid references public.campaign_chapters (id) on delete cascade,
  award_type         text not null check (award_type in ('chapter_badge', 'campaign_badge', 'campaign_xp', 'campaign_geopoints')),
  badge_slug         text references public.badge_definitions (slug),
  amount             integer check (amount > 0 and amount <= 1000),
  check ((award_type = 'chapter_badge') = (chapter_id is not null)),
  check ((award_type in ('chapter_badge', 'campaign_badge')) = (badge_slug is not null)),
  check ((award_type in ('campaign_xp', 'campaign_geopoints')) = (amount is not null))
);
create unique index if not exists campaign_reward_definitions_unique
  on public.campaign_reward_definitions (policy_version_id, campaign_id,
                                         coalesce(chapter_id, '00000000-0000-0000-0000-000000000000'::uuid), award_type);

-- Per-user state. Written only by server functions.
create table if not exists public.user_campaign_unlocks (
  user_id            uuid not null references public.profiles (id) on delete cascade,
  campaign_id        uuid not null references public.explorer_campaigns (id) on delete cascade,
  unlocked_at        timestamptz not null default now(),
  unlock_source      text not null,
  policy_version_id  uuid references public.game_policy_versions (id),
  primary key (user_id, campaign_id)
);

create table if not exists public.user_campaign_progress (
  user_id               uuid not null references public.profiles (id) on delete cascade,
  campaign_id           uuid not null references public.explorer_campaigns (id) on delete cascade,
  status                text not null default 'in_progress' check (status in ('in_progress', 'completed')),
  -- Independent checkpoint per campaign: switching campaigns never resets another's progress.
  checkpoint_level_id   uuid references public.campaign_levels (id),
  levels_passed         smallint not null default 0 check (levels_passed >= 0),
  chapters_completed    smallint not null default 0 check (chapters_completed >= 0),
  started_at            timestamptz not null default now(),
  last_played_at        timestamptz not null default now(),
  completed_at          timestamptz,
  primary key (user_id, campaign_id)
);

create table if not exists public.user_campaign_level_attempts (
  id                 uuid primary key default gen_random_uuid(),
  user_id            uuid not null references public.profiles (id) on delete cascade,
  level_id           uuid not null references public.campaign_levels (id) on delete cascade,
  campaign_id        uuid not null references public.explorer_campaigns (id) on delete cascade,
  client_attempt_id  uuid not null,
  question_ids       uuid[] not null,
  status             text not null default 'in_progress' check (status in ('in_progress', 'submitted', 'void')),
  -- Draft content is playable only in labelled sandbox mode: no progress, unlocks or awards.
  is_sandbox         boolean not null,
  correct_count      smallint,
  total_count        smallint,
  passed             boolean,
  result             jsonb,
  started_at         timestamptz not null default now(),
  submitted_at       timestamptz,
  unique (user_id, client_attempt_id)
);
create index if not exists user_campaign_level_attempts_passed_idx
  on public.user_campaign_level_attempts (user_id, level_id) where passed and not is_sandbox;

-- Active campaign selection (switching is a pointer change only).
create table if not exists public.user_campaign_selection (
  user_id             uuid primary key references public.profiles (id) on delete cascade,
  active_campaign_id  uuid not null references public.explorer_campaigns (id),
  updated_at          timestamptz not null default now()
);

-- Seed staging: question links proposed by the content plan, by stable external ID. Applied after the
-- question-bank import by apply_v14_question_links() (idempotent). Admin/service only.
create table if not exists public.content_seed_question_links (
  link_kind       text not null check (link_kind in ('campaign_level')),
  campaign_slug   text not null,
  level_slug      text not null,
  external_id     text not null check (external_id ~ '^GM-[0-9]{4,}$'),
  plan_version    text not null,
  primary key (link_kind, campaign_slug, level_slug, external_id)
);
