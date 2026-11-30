-- GeoMaster 1.4 / 0100: additive extensions to v1.3 tables. Nothing is dropped or reset.
-- Every check-constraint change below only WIDENS the allowed values, so existing rows stay valid.
-- Rollback: supabase/rollback/20261130_v14_rollback.sql (restores the v1.3 constraint lists).

-- Helper: replace a check constraint idempotently.
create or replace function pg_temp.replace_check(p_table text, p_name text, p_expr text)
returns void language plpgsql as $$
begin
  execute format('alter table public.%I drop constraint if exists %I', p_table, p_name);
  execute format('alter table public.%I add constraint %I check (%s)', p_table, p_name, p_expr);
end $$;

-- New versioned policy families (v1.4 §2–4). Old keys unchanged.
select pg_temp.replace_check('game_policy_versions', 'game_policy_versions_policy_key_check',
  $$policy_key in ('xp_ranks', 'xp_awards', 'league_scoring', 'country_mastery', 'category_trophies',
                   'learning', 'daily_challenge', 'campaign_unlocks', 'campaign_rewards')$$);

-- One-time campaign awards (v1.4 §4.2) are ledgered as their own XP type.
select pg_temp.replace_check('xp_ledger', 'xp_ledger_award_type_check',
  $$award_type in ('practice_correct', 'practice_incorrect', 'lesson_complete', 'daily_complete',
                   'daily_perfect', 'ranked', 'achievement', 'campaign_award')$$);

-- Campaign answers are recorded with the existing answer ledger.
select pg_temp.replace_check('user_answers', 'user_answers_mode_check',
  $$mode in ('learn', 'review', 'sandbox', 'campaign')$$);
select pg_temp.replace_check('user_learning_sessions', 'user_learning_sessions_mode_check',
  $$mode in ('learn', 'review', 'sandbox', 'map_challenge', 'flags', 'capitals')$$);

-- Learning-objective tags (v1.4 §2: tag by category, difficulty, country/region, era, topic, objective).
select pg_temp.replace_check('question_topics', 'question_topics_topic_kind_check',
  $$topic_kind in ('topic', 'region', 'era', 'person', 'space_object', 'country', 'secondary_category',
                   'learning_objective')$$);

-- Learning sessions double as learning-node attempts (no parallel attempts table).
alter table public.user_learning_sessions
  add column if not exists learning_node_id uuid,
  add column if not exists question_ids uuid[] not null default '{}',
  add column if not exists status text not null default 'in_progress',
  add column if not exists correct_count smallint,
  add column if not exists total_count smallint,
  add column if not exists passed boolean,
  add column if not exists is_sandbox boolean not null default false,
  add column if not exists result jsonb;
select pg_temp.replace_check('user_learning_sessions', 'user_learning_sessions_status_check',
  $$status in ('in_progress', 'submitted', 'void')$$);
create index if not exists user_learning_sessions_node_idx
  on public.user_learning_sessions (user_id, learning_node_id) where learning_node_id is not null;

-- Daily challenge (v1.4 §3): reuse daily_challenges. One PRODUCTION challenge per UTC date;
-- a separately labelled sandbox challenge may exist for content testers.
alter table public.daily_challenges
  add column if not exists content_mode text not null default 'production',
  add column if not exists question_count smallint not null default 10,
  add column if not exists policy_version_id uuid references public.game_policy_versions (id),
  add column if not exists selection_version text not null default 'v1',
  add column if not exists created_at timestamptz not null default now();
select pg_temp.replace_check('daily_challenges', 'daily_challenges_content_mode_check',
  $$content_mode in ('production', 'sandbox')$$);
select pg_temp.replace_check('daily_challenges', 'daily_challenges_question_count_check',
  $$question_count between 5 and 20$$);
select pg_temp.replace_check('daily_challenges', 'daily_challenges_utc_window_check',
  $$opens_at = (challenge_date::timestamp at time zone 'utc')
    and closes_at = ((challenge_date + 1)::timestamp at time zone 'utc')$$);
alter table public.daily_challenges drop constraint if exists daily_challenges_challenge_date_key;
create unique index if not exists daily_challenges_date_mode_unique
  on public.daily_challenges (challenge_date, content_mode);

-- Daily attempts reuse competition_attempts (mode = 'daily'); keep the selected set and the result.
alter table public.competition_attempts
  add column if not exists question_ids uuid[] not null default '{}',
  add column if not exists correct_count smallint,
  add column if not exists is_sandbox boolean not null default false,
  add column if not exists result jsonb;
create index if not exists competition_attempts_daily_scored_idx
  on public.competition_attempts (daily_challenge_id, status) where mode = 'daily';

-- Badge kinds for campaign collectibles; Hall of Legends trophies stay in trophy_definitions.
alter table public.badge_definitions
  add column if not exists badge_kind text not null default 'achievement',
  add column if not exists art_bundle_path text,
  add column if not exists is_placeholder_art boolean not null default true,
  add column if not exists sort_order integer not null default 100;
select pg_temp.replace_check('badge_definitions', 'badge_definitions_badge_kind_check',
  $$badge_kind in ('achievement', 'campaign_chapter', 'campaign_complete', 'learning_tier', 'daily_streak')$$);

alter table public.user_badges
  add column if not exists award_source text,
  add column if not exists policy_version_id uuid references public.game_policy_versions (id);

-- Public, privacy-safe leaderboard name: username if set, else a stable pseudonym. Never e-mail.
create or replace function public.public_player_name(p_user uuid)
returns text language sql stable security definer set search_path = public as $$
  select coalesce(nullif(p.username, ''), 'Explorer ' || upper(substr(md5(p.id::text), 1, 5)))
  from profiles p where p.id = p_user
$$;
