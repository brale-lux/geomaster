-- v1.4 Explorer Campaigns: catalogue, starters, previews, server-side locks, sequential progression,
-- sandbox gating, chapter/campaign rewards exactly once, unlock rule, switching, Hall independence.

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000f1', 'voyager1@example.test'),
  ('00000000-0000-0000-0000-0000000000f2', 'voyager2@example.test')
on conflict do nothing;

create function pg_temp.answers(p_ids uuid[], p_correct boolean) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('question_id', k.question_id,
                   'selected_position', case when p_correct then k.correct_position else (k.correct_position + 1) % 4 end))
  from question_answer_keys k where k.question_id = any (p_ids)
$$;
create function pg_temp.ids(p jsonb) returns uuid[] language sql as $$
  select array(select (x ->> 'question_id')::uuid from jsonb_array_elements(p -> 'questions') x)
$$;
create function pg_temp.level(p_campaign text, p_n int) returns uuid language sql as $$
  select l.id from campaign_levels l join explorer_campaigns c on c.id = l.campaign_id
  where c.slug = p_campaign and l.level_number = p_n
$$;
create function pg_temp.play(p_user uuid, p_campaign text, p_n int, p_correct boolean, p_at timestamptz)
returns jsonb language plpgsql as $$
declare s jsonb;
begin
  s := _start_campaign_level(p_user, pg_temp.level(p_campaign, p_n), gen_random_uuid(), p_at);
  return _submit_campaign_level(p_user, (s ->> 'attempt_id')::uuid, pg_temp.answers(pg_temp.ids(s), p_correct), p_at);
end $$;

-- Catalogue and Marco Polo structure.
do $$ begin
  assert (select count(*) from explorer_campaigns) = 7, 'seven campaigns';
  assert (select string_agg(slug, ',' order by slug) from explorer_campaigns where is_starter)
    = 'christopher_columbus,ibn_battuta,marco_polo', 'three starters';
  assert (select count(*) from campaign_chapters ch join explorer_campaigns c on c.id = ch.campaign_id
          where c.slug = 'marco_polo') = 5, 'Marco Polo 5 chapters';
  assert (select string_agg(cnt::text, ',' order by chapter_number) from (
            select ch.chapter_number, count(l.id) cnt from campaign_chapters ch
            join explorer_campaigns c on c.id = ch.campaign_id left join campaign_levels l on l.chapter_id = ch.id
            where c.slug = 'marco_polo' group by ch.chapter_number) x) = '5,5,5,5,5', '5 levels per chapter';
  assert (select array_agg(level_number order by level_number) from campaign_levels l join explorer_campaigns c on c.id = l.campaign_id
          where c.slug = 'marco_polo') = array(select generate_series(1, 25))::smallint[], 'levels 1..25 in order';
  assert not exists (select 1 from campaign_levels l join campaign_chapters ch on ch.id = l.chapter_id
                     join explorer_campaigns c on c.id = l.campaign_id
                     where c.slug = 'marco_polo' and l.level_number not between (ch.chapter_number - 1) * 5 + 1 and ch.chapter_number * 5),
    'levels follow chapter order';
  assert not exists (select 1 from campaign_levels where editorial_status = 'approved'), 'all level content draft';
  assert not exists (select 1 from explorer_campaigns where editorial_status = 'approved'), 'no campaign approved';
  assert (select count(*) from campaign_levels l join explorer_campaigns c on c.id = l.campaign_id
          where c.slug in ('zheng_he', 'ferdinand_magellan', 'vasco_da_gama', 'james_cook')) = 0,
    'locked explorers are outlines only (no invented levels)';
  -- Same historical_people row as the Hall of Legends; roles remain separate.
  assert (select c.historical_person_id from explorer_campaigns c where c.slug = 'marco_polo')
       = (select r.person_id from character_roles r where r.rank_slug = 'tourist'), 'Marco Polo is one person record';
  assert (select count(*) from campaign_map_nodes where certainty = 'disputed') >= 3, 'disputed locations marked';
  assert (select count(*) from badge_definitions where badge_kind = 'campaign_complete') = 7, 'campaign badges';
  assert not exists (select 1 from trophy_definitions where slug like 'cmp_%'), 'no campaign trophies';
end $$;

-- Collection, preview, locks, sandbox gating (no approved content).
do $$ declare u uuid := '00000000-0000-0000-0000-0000000000f1'; t uuid := '00000000-0000-0000-0000-00000000000b';
              r jsonb; c jsonb; s jsonb; at timestamptz := '2026-12-01T10:00:00Z'; begin
  r := _get_campaign_collection(u, at);
  assert jsonb_array_length(r -> 'campaigns') = 7, 'all explorers visible from the beginning';
  assert (select count(*) from jsonb_array_elements(r -> 'campaigns') x where x ->> 'state' = 'unlocked') = 3, 'three open';
  assert (select count(*) from jsonb_array_elements(r -> 'campaigns') x where x ->> 'state' = 'locked') = 4, 'four locked';
  select x into c from jsonb_array_elements(r -> 'campaigns') x where x ->> 'slug' = 'zheng_he';
  assert c ->> 'unlock_requirement' = 'Complete any one of these campaigns: Marco Polo, Christopher Columbus, Ibn Battuta',
    c ->> 'unlock_requirement';
  assert jsonb_array_length(c -> 'rewards') > 0 and (c ->> 'chapter_count')::int = 5, 'locked card has preview data';
  select x into c from jsonb_array_elements(r -> 'campaigns') x where x ->> 'slug' = 'james_cook';
  assert c ->> 'unlock_requirement' = 'Complete the Ferdinand Magellan campaign', c ->> 'unlock_requirement';

  r := _get_campaign_detail(u, 'zheng_he', at);
  assert not (r ->> 'is_unlocked')::boolean and jsonb_array_length(r -> 'chapters') = 5, 'locked campaign previewable';
  r := _get_campaign_detail(u, 'marco_polo', at);
  assert r -> 'chapters' -> 0 -> 'levels' -> 0 ->> 'status' = 'available', 'level 1 open';
  assert r -> 'chapters' -> 0 -> 'levels' -> 1 ->> 'status' = 'locked', 'level 2 sequential';
  assert r -> 'chapters' -> 2 -> 'levels' -> 4 ->> 'narrative_basis' = 'disputed', 'Xiangyang flagged disputed';
  assert r -> 'chapters' -> 0 -> 'levels' -> 0 ->> 'content_mode' = 'sandbox_only', 'not reward-bearing';

  begin perform _set_active_campaign(u, 'zheng_he', at); raise exception 'switched to locked';
  exception when insufficient_privilege then null; end;
  begin perform _start_campaign_level(u, pg_temp.level('marco_polo', 1), gen_random_uuid(), at); raise exception 'draft played';
  exception when sqlstate 'P0001' then null; end;

  s := _start_campaign_level(t, pg_temp.level('marco_polo', 25), gen_random_uuid(), at);
  assert s ->> 'mode' = 'sandbox' and s ->> 'sandbox_notice' is not null, 'tester sandbox';
  r := _submit_campaign_level(t, (s ->> 'attempt_id')::uuid, pg_temp.answers(pg_temp.ids(s), true), at);
  assert (r ->> 'passed')::boolean and r -> 'rewards' = '[]' and r -> 'newly_unlocked_campaigns' = '[]', 'sandbox: no rewards';
  assert not exists (select 1 from user_campaign_progress where user_id = t), 'sandbox: no progress';
  assert not exists (select 1 from user_badges where user_id = t), 'sandbox: no badges';
end $$;

-- Approved Marco Polo (rolled back): full playthrough, rewards once, unlock rule, switching, API bypass.
begin;
update questions set editorial_status = 'approved' where external_id between 'GM-0001' and 'GM-0130';
update explorer_campaigns set editorial_status = 'approved' where slug = 'marco_polo';
update campaign_levels set editorial_status = 'approved'
where campaign_id = (select id from explorer_campaigns where slug = 'marco_polo');
insert into campaign_level_questions (level_id, question_id, position, link_status)
select l.id, q.id, 100 + g, 'confirmed'
from campaign_levels l join explorer_campaigns c on c.id = l.campaign_id
cross join generate_series(1, 5) g
join questions q on q.external_id = 'GM-' || lpad(((l.level_number - 1) * 5 + g)::text, 4, '0')
where c.slug = 'marco_polo'
on conflict do nothing;
-- A test level inside locked Zheng He, approved, to prove the lock is enforced by the API.
update explorer_campaigns set editorial_status = 'approved' where slug = 'zheng_he';
insert into campaign_map_nodes (campaign_id, slug, label, region_label, certainty, accessible_description)
select id, 'test_node', 'Nanjing', 'Ming China', 'documented', 'test' from explorer_campaigns where slug = 'zheng_he';
insert into campaign_levels (campaign_id, chapter_id, level_number, slug, title, map_node_id, timeframe_label, start_year,
                             end_year, story_passage, learning_objectives, narrative_basis, editorial_status)
select c.id, ch.id, 1, 'test_level', 'Test', n.id, '1405', 1405, 1405, 'Test level for lock enforcement only.',
       array['test'], 'documented', 'approved'
from explorer_campaigns c join campaign_chapters ch on ch.campaign_id = c.id and ch.chapter_number = 1
join campaign_map_nodes n on n.campaign_id = c.id and n.slug = 'test_node' where c.slug = 'zheng_he';
insert into campaign_level_questions (level_id, question_id, position, link_status)
select pg_temp.level('zheng_he', 1), id, row_number() over (order by external_id), 'confirmed'
from questions where external_id between 'GM-0001' and 'GM-0005';

do $$ declare u uuid := '00000000-0000-0000-0000-0000000000f1'; r jsonb; s jsonb; i int;
              d timestamptz := '2026-12-01T10:00:00Z'; xp_before bigint; begin
  perform _get_campaign_collection(u, d);
  begin perform _start_campaign_level(u, pg_temp.level('zheng_he', 1), gen_random_uuid(), d);
    raise exception 'locked campaign entered via API';
  exception when insufficient_privilege then null; end;
  begin perform _start_campaign_level(u, pg_temp.level('marco_polo', 2), gen_random_uuid(), d);
    raise exception 'skipped level 1';
  exception when insufficient_privilege then null; end;

  -- Fail then retry level 1.
  r := pg_temp.play(u, 'marco_polo', 1, false, d);
  assert not (r ->> 'passed')::boolean and r ->> 'next_step' = 'retry', 'fail -> retry';
  r := pg_temp.play(u, 'marco_polo', 1, true, d);
  assert (r ->> 'passed')::boolean and r -> 'rewards' = '[]', 'level pass, no chapter yet';

  for i in 2 .. 5 loop r := pg_temp.play(u, 'marco_polo', i, true, d); end loop;
  assert r -> 'rewards' @> '[{"award_type": "chapter_badge", "badge_slug": "cmp_marco_polo_ch1"}]', 'chapter 1 badge';
  assert (select chapters_completed from user_campaign_progress where user_id = u) = 1, 'chapter counted';

  -- Switch to another unlocked campaign and back: checkpoint kept independently.
  perform _set_active_campaign(u, 'ibn_battuta', d);
  assert (_get_campaign_collection(u, d) ->> 'active_campaign_slug') = 'ibn_battuta', 'switched';
  assert (select levels_passed from user_campaign_progress p join explorer_campaigns c on c.id = p.campaign_id
          where p.user_id = u and c.slug = 'marco_polo') = 5, 'progress preserved after switch';
  assert (select l.level_number from user_campaign_progress p join campaign_levels l on l.id = p.checkpoint_level_id
          where p.user_id = u) = 6, 'checkpoint at level 6';

  -- Replaying a passed level never re-awards the chapter badge.
  r := pg_temp.play(u, 'marco_polo', 5, true, d);
  assert r -> 'rewards' = '[]', 'no duplicate chapter badge';

  xp_before := (select total_verified_xp from profiles where id = u);
  for i in 6 .. 25 loop r := pg_temp.play(u, 'marco_polo', i, true, d); end loop;
  assert r ->> 'next_step' = 'campaign_complete', r::text;
  assert r -> 'rewards' @> '[{"award_type": "campaign_badge", "badge_slug": "cmp_marco_polo_complete"}]', 'campaign badge';
  assert r -> 'rewards' @> '[{"award_type": "campaign_xp", "amount": 100}]', 'campaign XP';
  assert r -> 'rewards' @> '[{"award_type": "campaign_geopoints", "amount": 50}]', 'campaign GeoPoints';
  assert r -> 'newly_unlocked_campaigns' = '["zheng_he", "ferdinand_magellan"]', r::text;
  assert (select count(*) from user_badges where user_id = u and badge_slug like 'cmp_marco_polo_ch%') = 5, 'five chapter badges';

  -- Exactly once: replay the final submission, replay a level, re-evaluate unlocks.
  assert (_submit_campaign_level(u, (r ->> 'attempt_id')::uuid, '[]', d) ->> 'replayed')::boolean, 'offline replay';
  r := pg_temp.play(u, 'marco_polo', 25, true, d + interval '2 days');
  assert r -> 'rewards' = '[]' and r -> 'newly_unlocked_campaigns' = '[]', 'no second award';
  assert (select count(*) from xp_ledger where user_id = u and award_type = 'campaign_award') = 1, 'campaign XP once';
  assert (select sum(amount) from geopoints_ledger where user_id = u) = 50, 'GeoPoints once';
  assert (select count(*) from user_campaign_unlocks where user_id = u) = 5, '3 starters + Zheng He + Magellan';
  assert not exists (select 1 from user_campaign_unlocks u2 join explorer_campaigns c on c.id = u2.campaign_id
                     where u2.user_id = u and c.slug in ('vasco_da_gama', 'james_cook')), 'later explorers still locked';
  -- Practice XP inside levels stays within the v1.3 daily practice cap.
  assert (select coalesce(sum(amount), 0) from xp_ledger where user_id = u and award_date_utc = '2026-12-01'
          and award_type in ('practice_correct', 'practice_incorrect')) <= 300, 'practice cap respected';

  -- Hall of Legends independence: campaign completion grants no trophies; trophies come from rank only.
  assert not exists (select 1 from user_trophies where user_id = u and unlock_source not like 'rank:%'), 'rank-only trophies';
  -- Now unlocked: the Zheng He test level is playable.
  s := _start_campaign_level(u, pg_temp.level('zheng_he', 1), gen_random_uuid(), d);
  assert s ->> 'mode' = 'campaign', 'unlocked after completing a starter';
end $$;

-- Reinstall: a fresh client attempt id on a new device sees server progress; old ids replay safely.
do $$ declare u uuid := '00000000-0000-0000-0000-0000000000f2'; s jsonb; r jsonb; begin
  perform _get_campaign_collection(u, '2026-12-01T10:00:00Z');
  s := _start_campaign_level(u, pg_temp.level('marco_polo', 1), 'aaaaaaaa-0000-0000-0000-000000000001', '2026-12-01T10:00:00Z');
  r := _submit_campaign_level(u, (s ->> 'attempt_id')::uuid, pg_temp.answers(pg_temp.ids(s), true), '2026-12-01T10:00:00Z');
  assert (_start_campaign_level(u, pg_temp.level('marco_polo', 1), 'aaaaaaaa-0000-0000-0000-000000000001', '2026-12-01T11:00:00Z')
          ->> 'status') = 'submitted', 'same client id returns stored attempt';
  r := _get_campaign_detail(u, 'marco_polo', '2026-12-02T10:00:00Z');
  assert r -> 'chapters' -> 0 -> 'levels' -> 1 ->> 'status' = 'available', 'progress survives reinstall';
end $$;
rollback;
