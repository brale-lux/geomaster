-- GeoMaster v1.4 rollback (MANUAL; never run automatically). Reverts migrations 20261130000100–0710.
-- Effect: removes v1.4 tables, functions and seed rows. v1.3 data (profiles, XP/GeoPoints ledgers,
-- badges, trophies, leagues, questions) is kept. XP and GeoPoints already awarded by v1.4 stay in the
-- ledgers by design (XP never decreases); campaign badges stay in user_badges unless deleted below.
-- Take a database backup first: supabase db dump --data-only > backup_before_v14_rollback.sql
begin;

drop function if exists public.apply_v14_question_links();
drop function if exists public.get_campaign_collection(), public.get_campaign_detail(text), public.set_active_campaign(text),
  public.start_campaign_level(uuid, uuid), public.submit_campaign_level(uuid, jsonb),
  public.get_daily_status(), public.start_daily_challenge(boolean), public.submit_daily_challenge(uuid, jsonb),
  public.get_daily_review(date), public.get_daily_history(int), public.get_daily_leaderboard(text, date),
  public.get_learning_map(), public.start_learning_node(uuid, uuid), public.submit_learning_node(uuid, jsonb),
  public.public_player_name(uuid);
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like '\_%' escape '\'
  loop execute format('drop function %s', f.sig); end loop;
end $$;

drop view if exists public.daily_challenge_attempts;
drop table if exists public.user_campaign_selection, public.user_campaign_level_attempts, public.user_campaign_progress,
  public.user_campaign_unlocks, public.campaign_reward_definitions, public.campaign_unlock_rules,
  public.campaign_level_sources, public.campaign_level_questions, public.campaign_level_categories, public.campaign_levels,
  public.campaign_map_nodes, public.campaign_chapters, public.explorer_campaigns, public.content_seed_question_links,
  public.daily_streaks, public.user_learning_progress, public.learning_prerequisites, public.learning_node_questions,
  public.learning_node_categories;
alter table public.user_learning_sessions drop constraint if exists user_learning_sessions_learning_node_fkey;
drop table if exists public.learning_nodes, public.learning_tiers, public.learning_tracks;
drop function if exists public.tg_learning_node_secondary_not_primary();

-- Campaign badge definitions (only if no user holds them; otherwise keep them as earned history).
delete from public.badge_definitions b where b.badge_kind in ('campaign_chapter', 'campaign_complete')
  and not exists (select 1 from public.user_badges u where u.badge_slug = b.slug);
-- Campaign-only people (no Hall of Legends roles).
delete from public.historical_people p where p.slug in ('christopher_columbus', 'vasco_da_gama', 'james_cook')
  and not exists (select 1 from public.character_roles r where r.person_id = p.id);
-- v1.4 policy rows (inactive history is harmless, but remove to restore the v1.3 check list).
delete from public.game_policy_versions where policy_key in ('learning', 'daily_challenge', 'campaign_unlocks', 'campaign_rewards');

-- Daily challenges: v1.4 production/sandbox rows can stay; restore the v1.3 one-per-date constraint
-- only if no date has both modes.
delete from public.daily_challenges where content_mode = 'sandbox';
drop index if exists public.daily_challenges_date_mode_unique;
alter table public.daily_challenges add constraint daily_challenges_challenge_date_key unique (challenge_date);
alter table public.daily_challenges drop constraint if exists daily_challenges_utc_window_check,
  drop constraint if exists daily_challenges_content_mode_check, drop constraint if exists daily_challenges_question_count_check;

-- Added columns are left in place (nullable/defaulted and harmless); drop them here if required:
--   user_learning_sessions: learning_node_id, question_ids, status, correct_count, total_count, passed, is_sandbox, result
--   daily_challenges: content_mode, question_count, policy_version_id, selection_version, created_at
--   competition_attempts: question_ids, correct_count, is_sandbox, result
--   badge_definitions: badge_kind, art_bundle_path, is_placeholder_art, sort_order; user_badges: award_source, policy_version_id
-- Widened check constraints (xp_ledger.award_type 'campaign_award', user_answers.mode 'campaign',
-- question_topics 'learning_objective', policy keys) are kept, because ledger rows may use them.
commit;
