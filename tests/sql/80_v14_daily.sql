-- v1.4 Daily World Challenge: one challenge per UTC date, 10 questions, v1.3 +30/+20 XP once,
-- one attempt per day, UTC boundaries, grace period, streaks, LP, review after close, leaderboards.

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1', 'daily1@example.test'),
  ('00000000-0000-0000-0000-0000000000e2', 'daily2@example.test'),
  ('00000000-0000-0000-0000-0000000000e3', 'daily3@example.test')
on conflict do nothing;

create function pg_temp.answers(p_ids uuid[], p_correct_n int) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('question_id', k.question_id,
                   'selected_position', case when x.ord <= p_correct_n then k.correct_position else (k.correct_position + 1) % 4 end))
  from unnest(p_ids) with ordinality x(id, ord) join question_answer_keys k on k.question_id = x.id
$$;
create function pg_temp.ids(p jsonb) returns uuid[] language sql as $$
  select array(select (x ->> 'question_id')::uuid from jsonb_array_elements(p -> 'questions') x)
$$;

-- No approved content: no production daily is faked; testers can use a labelled sandbox daily.
do $$ declare r jsonb; s jsonb; u uuid := '00000000-0000-0000-0000-0000000000e1';
              t uuid := '00000000-0000-0000-0000-00000000000b'; at timestamptz := '2026-11-30T12:00:00Z'; begin
  r := _get_daily_status(u, at);
  assert not (r ->> 'available')::boolean and r ->> 'unavailable_reason' = 'not_enough_approved_content', r::text;
  assert r ->> 'resets_at_utc' like '2026-12-01%', 'reset time is next 00:00 UTC';
  begin perform _start_daily_challenge(u, false, at); raise exception 'draft daily served';
  exception when sqlstate 'P0001' then null; end;
  begin perform _start_daily_challenge(u, true, at); raise exception 'player got sandbox daily';
  exception when insufficient_privilege then null; end;
  s := _start_daily_challenge(t, true, at);
  assert s ->> 'mode' = 'sandbox' and jsonb_array_length(s -> 'questions') = 10, 'sandbox daily for testers';
  r := _submit_daily_challenge(t, (s ->> 'attempt_id')::uuid, pg_temp.answers(pg_temp.ids(s), 10), at);
  assert (r ->> 'xp_awarded')::int = 0 and (r ->> 'lp_awarded')::int = 0, 'sandbox daily awards nothing';
  assert not exists (select 1 from daily_streaks where user_id = t), 'no streak from sandbox';
  assert not exists (select 1 from daily_challenges where content_mode = 'production'), 'no production daily created';
end $$;

begin;
-- Approve 60 questions across categories for ranked/daily use (rolled back at the end).
update questions set editorial_status = 'approved', ranked_eligible = true
where id in (select id from (select id, row_number() over (partition by primary_category_slug order by external_id) rn
                             from questions) x where rn <= 9);

-- Season covering the test week, with players e1 in bronze.
insert into league_seasons (id, starts_at, ends_at, status, policy_version_id)
values ('00000000-0000-0000-0000-00000000a001', '2026-11-30T00:00:00Z', '2026-12-06T23:59:59Z', 'active',
        active_policy_id('league_scoring'));
insert into league_groups (id, season_id, tier_slug, group_number)
values ('00000000-0000-0000-0000-00000000a002', '00000000-0000-0000-0000-00000000a001', 'bronze', 1);
insert into league_memberships (season_id, user_id, group_id, tier_slug)
values ('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-0000000000e1',
        '00000000-0000-0000-0000-00000000a002', 'bronze');

do $$ declare
  u uuid := '00000000-0000-0000-0000-0000000000e1'; v uuid := '00000000-0000-0000-0000-0000000000e2';
  late timestamptz := '2026-12-01T23:58:00Z'; s jsonb; r jsonb; id1 uuid; id2 uuid; begin
  -- One challenge per UTC date; deterministic and idempotent; 10 questions; mixed categories.
  id1 := _ensure_daily_challenge('2026-12-01', 'production', late);
  assert id1 = _ensure_daily_challenge('2026-12-01', 'production', late), 'same challenge on rerun';
  assert (select count(*) from daily_challenges where challenge_date = '2026-12-01' and content_mode = 'production') = 1, 'one/day';
  assert (select count(*) from daily_challenge_questions where daily_challenge_id = id1) = 10, '10 questions';
  assert (select count(distinct q.primary_category_slug) from daily_challenge_questions d join questions q on q.id = d.question_id
          where d.daily_challenge_id = id1) >= 5, 'mixed categories';
  -- UTC boundary: 23:59:59 is still 1 Dec; 00:00:00 is 2 Dec.
  assert _utc_date('2026-12-01T23:59:59Z') = '2026-12-01' and _utc_date('2026-12-02T00:00:00Z') = '2026-12-02', 'utc dates';
  assert _utc_date('2026-12-01T23:30:00-05:00') = '2026-12-02', 'local evening in New York is next UTC date';
  id2 := _ensure_daily_challenge('2026-12-02', 'production', '2026-12-02T00:00:00Z');
  assert id2 <> id1, 'new challenge after 00:00 UTC';
  assert not exists (select 1 from daily_challenge_questions a join daily_challenge_questions b on a.question_id = b.question_id
                     where a.daily_challenge_id = id1 and b.daily_challenge_id = id2), 'freshness: no repeats next day';

  -- Start at 23:58, resume returns the same attempt, submit 3 minutes after reset (inside 300 s grace).
  s := _start_daily_challenge(u, false, late);
  assert not (s::text ~ 'correct_position'), 'no answer keys while active';
  assert (_start_daily_challenge(u, false, late) ->> 'attempt_id') = s ->> 'attempt_id', 'resume same attempt';
  r := _submit_daily_challenge(u, (s ->> 'attempt_id')::uuid, pg_temp.answers(pg_temp.ids(s), 10), '2026-12-02T00:03:00Z');
  assert r ->> 'status' = 'scored' and (r ->> 'perfect')::boolean, r::text;
  assert (r ->> 'xp_awarded')::int = 50, '+30 completion +20 perfect';
  assert (r ->> 'lp_awarded')::int = 30, 'LP 10 + 2 x 10, max 30';
  assert not (r::text ~ 'correct_position') and not (r::text ~ 'explanation'), 'no keys before close';
  -- XP is dated by the challenge's award time; no duplicates on replay or restart.
  assert (_submit_daily_challenge(u, (s ->> 'attempt_id')::uuid, pg_temp.answers(pg_temp.ids(s), 10), '2026-12-02T00:04:00Z')
          ->> 'replayed')::boolean, 'replay';
  assert (_start_daily_challenge(u, false, late) ->> 'status') = 'scored', 'one attempt per day';
  assert (select sum(amount) from xp_ledger where user_id = u and award_type in ('daily_complete', 'daily_perfect')) = 50, 'xp once';
  assert (select league_points from league_memberships where user_id = u) = 30, 'LP once';
  assert (select count(*) from competition_attempts where user_id = u and daily_challenge_id = id1) = 1, 'single attempt row';

  -- Late submission beyond grace is void; no XP.
  s := _start_daily_challenge(v, false, '2026-12-01T23:50:00Z');
  r := _submit_daily_challenge(v, (s ->> 'attempt_id')::uuid, pg_temp.answers(pg_temp.ids(s), 10), '2026-12-02T00:06:00Z');
  assert r ->> 'status' = 'void' and r ->> 'reason' = 'window_closed', r::text;
  assert not exists (select 1 from xp_ledger where user_id = v), 'no XP for void attempt';
  assert (_get_daily_status(v, '2026-12-01T23:59:00Z') ->> 'state') = 'missed', 'void shown as missed';

  -- Review: refused before close, available after, with keys and explanations.
  begin perform _get_daily_review(u, '2026-12-02', '2026-12-02T12:00:00Z'); raise exception 'early review';
  exception when insufficient_privilege then null; end;
  r := _get_daily_review(u, '2026-12-01', '2026-12-02T00:00:01Z');
  assert jsonb_array_length(r -> 'questions') = 10 and (r -> 'questions' -> 0) ? 'correct_position', 'review after close';
end $$;

-- Streaks: consecutive UTC dates extend; a missed date resets; perfect bonus only for 10/10.
do $$ declare u uuid := '00000000-0000-0000-0000-0000000000e1'; s jsonb; r jsonb; begin
  s := _start_daily_challenge(u, false, '2026-12-02T09:00:00Z');
  r := _submit_daily_challenge(u, (s ->> 'attempt_id')::uuid, pg_temp.answers(pg_temp.ids(s), 7), '2026-12-02T09:05:00Z');
  assert (r ->> 'current_streak')::int = 2 and (r ->> 'xp_awarded')::int = 30 and not (r ->> 'perfect')::boolean, r::text;
  assert (r ->> 'lp_awarded')::int = 24, 'LP 10 + 2 x 7';
  assert (_get_daily_status(u, '2026-12-03T18:00:00Z') ->> 'current_streak')::int = 2, 'streak alive next day';
  assert (_get_daily_status(u, '2026-12-04T00:00:00Z') ->> 'current_streak')::int = 0, 'missed 3 Dec resets streak';
  s := _start_daily_challenge(u, false, '2026-12-04T09:00:00Z');
  r := _submit_daily_challenge(u, (s ->> 'attempt_id')::uuid, pg_temp.answers(pg_temp.ids(s), 10), '2026-12-04T09:05:00Z');
  assert (r ->> 'current_streak')::int = 1, 'streak restarts';
  assert (select longest_streak from daily_streaks where user_id = u) = 2, 'longest kept';
  assert (select count(*) from jsonb_array_elements(_get_daily_history(u, 30))) = 3, 'history';
end $$;

-- Leaderboards: verified production results only, privacy-safe names, ISO week Monday–Sunday UTC.
do $$ declare r jsonb; e jsonb; begin
  r := _get_daily_leaderboard('00000000-0000-0000-0000-0000000000e1', 'week', '2026-12-03');
  assert r ->> 'from' = '2026-11-30' and r ->> 'to' = '2026-12-06', 'ISO week';
  e := r -> 'entries' -> 0;
  assert (e ->> 'is_me')::boolean and (e ->> 'total_correct')::int = 27 and e ->> 'public_name' like 'Explorer %', e::text;
  assert not (r::text ~ '@'), 'no e-mail addresses';
  assert jsonb_array_length(r -> 'entries') = 1, 'void attempts excluded';
  r := _get_daily_leaderboard('00000000-0000-0000-0000-0000000000e1', 'month', '2026-12-15');
  assert r ->> 'from' = '2026-12-01' and r ->> 'to' = '2026-12-31', 'month';
end $$;
rollback;
