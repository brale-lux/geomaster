-- GeoMaster 1.4 / 0600: RLS and execute privileges for v1.4 objects.
-- Approved content is public; draft content is visible to content testers; per-user progress is
-- owner-read-only; all writes go through SECURITY DEFINER functions. Answer keys stay unreachable.

do $$
declare t text;
begin
  foreach t in array array[
    'learning_tracks', 'learning_tiers', 'learning_nodes', 'learning_node_categories', 'learning_node_questions',
    'learning_prerequisites', 'user_learning_progress', 'daily_streaks',
    'explorer_campaigns', 'campaign_chapters', 'campaign_map_nodes', 'campaign_levels', 'campaign_level_categories',
    'campaign_level_questions', 'campaign_level_sources', 'campaign_unlock_rules', 'campaign_reward_definitions',
    'user_campaign_unlocks', 'user_campaign_progress', 'user_campaign_level_attempts', 'user_campaign_selection',
    'content_seed_question_links']
  loop
    if to_regclass('public.' || t) is not null then
      execute format('alter table public.%I enable row level security', t);
    end if;
  end loop;
end $$;

create or replace function pg_temp.policy(p_table text, p_name text, p_cmd text, p_roles text,
                                          p_using text, p_check text default null)
returns void language plpgsql as $$
begin
  execute format('drop policy if exists %I on public.%I', p_name, p_table);
  execute format('create policy %I on public.%I for %s to %s %s %s', p_name, p_table, p_cmd, p_roles,
                 case when p_using is not null then 'using (' || p_using || ')' else '' end,
                 case when p_check is not null then 'with check (' || p_check || ')' else '' end);
end $$;

-- Structure catalogs (no answers): readable by everyone, including locked-campaign previews.
select pg_temp.policy(t, 'catalog_read', 'select', 'anon, authenticated', 'true')
from unnest(array['learning_tracks', 'learning_tiers', 'learning_node_categories', 'learning_prerequisites',
                  'campaign_unlock_rules', 'campaign_reward_definitions', 'campaign_level_categories']) as t;

select pg_temp.policy('learning_nodes', 'nodes_read', 'select', 'anon, authenticated',
                      'editorial_status <> ''retired''');
select pg_temp.policy('explorer_campaigns', 'campaigns_read', 'select', 'anon, authenticated',
                      'editorial_status <> ''retired''');
select pg_temp.policy(t, 'campaign_child_read', 'select', 'anon, authenticated',
                      'exists (select 1 from public.explorer_campaigns c where c.id = campaign_id
                               and c.editorial_status <> ''retired'')')
from unnest(array['campaign_chapters', 'campaign_map_nodes', 'campaign_levels']) as t;
select pg_temp.policy('campaign_level_sources', 'sources_read', 'select', 'anon, authenticated', 'true');

-- Question links reveal which questions a lesson/level uses: approved links public, drafts to testers.
select pg_temp.policy(t, 'question_link_read', 'select', 'authenticated',
                      'exists (select 1 from public.questions q where q.id = question_id
                               and ((q.editorial_status = ''approved'' and not q.ranked_eligible)
                                    or public.is_content_tester()))')
from unnest(array['learning_node_questions', 'campaign_level_questions']) as t;

select pg_temp.policy(t, 'own_rows_read', 'select', 'authenticated', 'user_id = auth.uid()')
from unnest(array['user_learning_progress', 'daily_streaks', 'user_campaign_unlocks', 'user_campaign_progress',
                  'user_campaign_level_attempts', 'user_campaign_selection']) as t;

-- No client writes on any v1.4 table (Supabase grants table privileges broadly; RLS has no write policies,
-- and we also revoke for defence in depth).
revoke insert, update, delete on
  public.learning_tracks, public.learning_tiers, public.learning_nodes, public.learning_node_categories,
  public.learning_node_questions, public.learning_prerequisites, public.user_learning_progress, public.daily_streaks,
  public.explorer_campaigns, public.campaign_chapters, public.campaign_map_nodes, public.campaign_levels,
  public.campaign_level_categories, public.campaign_level_questions, public.campaign_level_sources,
  public.campaign_unlock_rules, public.campaign_reward_definitions, public.user_campaign_unlocks,
  public.user_campaign_progress, public.user_campaign_level_attempts, public.user_campaign_selection
from anon, authenticated;
revoke all on public.content_seed_question_links from anon, authenticated;
grant select on public.daily_challenge_attempts to authenticated;

-- Internal helpers (explicit-time, explicit-user): service role only.
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like '\_%' escape '\'
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to service_role', f.sig);
  end loop;
end $$;

-- Client RPCs: signed-in users only (guests are authenticated anonymous users in Supabase).
do $$
declare f text;
begin
  foreach f in array array[
    'get_learning_map()', 'start_learning_node(uuid, uuid)', 'submit_learning_node(uuid, jsonb)',
    'get_daily_status()', 'start_daily_challenge(boolean)', 'submit_daily_challenge(uuid, jsonb)',
    'get_daily_review(date)', 'get_daily_history(int)', 'get_daily_leaderboard(text, date)',
    'get_campaign_collection()', 'get_campaign_detail(text)', 'set_active_campaign(text)',
    'start_campaign_level(uuid, uuid)', 'submit_campaign_level(uuid, jsonb)']
  loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop;
end $$;

revoke all on function public.public_player_name(uuid) from public, anon, authenticated;
grant execute on function public.public_player_name(uuid) to service_role;
