-- GeoMaster 1.4 / 0500: shared server-side helpers for v1.4 modes.
-- Internal helpers start with '_' and take an explicit server time (p_at) so UTC-boundary
-- behaviour is testable; they are executable by service_role only. Client-facing wrappers
-- (0510–0530) always pass now(), so clients can never choose the clock.

create or replace function public._policy_config(p_key text)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce((select config from game_policy_versions where policy_key = p_key and is_active), '{}'::jsonb)
$$;

create or replace function public._utc_date(p_at timestamptz)
returns date language sql immutable as $$ select (p_at at time zone 'utc')::date $$;

-- Serialise all award writes for one user inside the current transaction (cap/race protection).
create or replace function public._lock_user_awards(p_user uuid)
returns void language sql volatile as $$
  select pg_advisory_xact_lock(hashtextextended('geomaster-awards:' || p_user::text, 0))
$$;

-- Like v1.3 award_xp, but dated by server time p_at and returning the amount awarded (0 on replay).
create or replace function public._award_xp_at(p_user uuid, p_amount int, p_award_type text,
                                               p_source_event_id text, p_reason text, p_at timestamptz,
                                               p_idempotency_type text default null)
returns int language plpgsql security definer set search_path = public as $$
declare v_rows int;
begin
  if p_amount is null or p_amount <= 0 then return 0; end if;
  insert into award_idempotency_keys (user_id, source_event_id, award_type)
  values (p_user, p_source_event_id, coalesce(p_idempotency_type, 'xp:' || p_award_type))
  on conflict do nothing;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then return 0; end if;
  insert into xp_ledger (user_id, amount, award_type, source_event_id, reason, is_verified,
                         policy_version_id, award_date_utc, created_at)
  values (p_user, p_amount, p_award_type, p_source_event_id, p_reason, true,
          active_policy_id(case when p_award_type = 'campaign_award' then 'campaign_rewards' else 'xp_awards' end),
          _utc_date(p_at), p_at);
  update profiles set total_verified_xp = total_verified_xp + p_amount where id = p_user;
  perform public.sync_user_rank(p_user);
  return p_amount;
end $$;

-- XP already earned today (UTC) in a set of award types.
create or replace function public._xp_today(p_user uuid, p_types text[], p_at timestamptz)
returns int language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0)::int from xp_ledger
  where user_id = p_user and award_date_utc = _utc_date(p_at) and award_type = any (p_types)
$$;

-- v1.3 A1 practice XP: first eligible answer per question per UTC day; +10 correct / +2 incorrect;
-- practice cap 300/day and non-competitive cap 400/day. Used by Learning and Campaign levels.
create or replace function public._award_practice_answer_xp(p_user uuid, p_question uuid, p_correct boolean,
                                                            p_at timestamptz)
returns int language plpgsql security definer set search_path = public as $$
declare
  c jsonb := _policy_config('xp_awards');
  v_event text := 'practice:' || p_question || ':' || _utc_date(p_at);
  v_amount int := case when p_correct then (c ->> 'practice_correct')::int else (c ->> 'practice_incorrect')::int end;
  v_room int;
  v_rows int;
begin
  perform _lock_user_awards(p_user);
  v_room := least((c ->> 'practice_daily_cap')::int
                    - _xp_today(p_user, array['practice_correct', 'practice_incorrect'], p_at),
                  (c ->> 'noncompetitive_daily_cap')::int
                    - _xp_today(p_user, array['practice_correct', 'practice_incorrect', 'lesson_complete'], p_at));
  v_amount := greatest(least(v_amount, v_room), 0);
  if v_amount = 0 then
    -- Still consume the once-per-question-per-day slot so a later replay cannot earn it.
    insert into award_idempotency_keys (user_id, source_event_id, award_type)
    values (p_user, v_event, 'xp:practice_answer') on conflict do nothing;
    return 0;
  end if;
  return _award_xp_at(p_user, v_amount,
                      case when p_correct then 'practice_correct' else 'practice_incorrect' end,
                      v_event, 'practice answer', p_at, 'xp:practice_answer');
end $$;

-- Question payload for play: never includes the answer key.
create or replace function public._question_payload(p_ids uuid[])
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'question_id', q.id, 'external_id', q.external_id, 'prompt', q.prompt,
           'category_slug', q.primary_category_slug, 'difficulty', q.difficulty,
           'period_label', q.period_label, 'editorial_status', q.editorial_status,
           'options', (select jsonb_agg(o.option_text order by o.position)
                       from question_options o where o.question_id = q.id),
           'asset_bundle_path', a.bundle_path, 'asset_alt_text', a.alt_text)
         order by x.ord), '[]'::jsonb)
  from unnest(p_ids) with ordinality as x(id, ord)
  join questions q on q.id = x.id
  left join question_asset_links l on l.question_id = q.id and l.role = 'prompt'
  left join question_assets a on a.id = l.asset_id
$$;

-- Server-side scoring of a submitted answer list against the attempt's question set.
-- p_answers: [{"question_id": uuid, "selected_position": int}, ...]. Unanswered = incorrect.
-- Answers for questions outside the set, or duplicates, are rejected.
create or replace function public._score_answers(p_ids uuid[], p_answers jsonb)
returns table (question_id uuid, ord int, selected smallint, correct_position smallint, is_correct boolean,
               explanation text, ranked_eligible boolean, category_slug text)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_answers is null or jsonb_typeof(p_answers) <> 'array' then
    raise exception 'answers must be a JSON array' using errcode = '22023';
  end if;
  if exists (select 1 from jsonb_array_elements(p_answers) e
             where not coalesce((e ->> 'question_id')::uuid = any (p_ids), false)) then
    raise exception 'answer for a question outside this attempt' using errcode = '22023';
  end if;
  if (select count(*) from jsonb_array_elements(p_answers))
     <> (select count(distinct e ->> 'question_id') from jsonb_array_elements(p_answers) e) then
    raise exception 'duplicate answers' using errcode = '22023';
  end if;
  return query
  select q.id, x.ord::int, (a ->> 'selected_position')::smallint, k.correct_position,
         coalesce((a ->> 'selected_position')::smallint = k.correct_position, false),
         q.explanation, q.ranked_eligible, q.primary_category_slug
  from unnest(p_ids) with ordinality as x(id, ord)
  join questions q on q.id = x.id
  join question_answer_keys k on k.question_id = q.id
  left join lateral (select e as a from jsonb_array_elements(p_answers) e
                     where (e ->> 'question_id')::uuid = q.id limit 1) s on true
  order by x.ord;
end $$;

-- Per-question feedback. Ranked-eligible questions never reveal the key or explanation here.
create or replace function public._feedback_json(p_rows jsonb)
returns jsonb language sql immutable as $$
  select coalesce(jsonb_agg(case when (r ->> 'ranked_eligible')::boolean
           then jsonb_build_object('question_id', r -> 'question_id', 'selected_position', r -> 'selected',
                                   'is_correct', r -> 'is_correct')
           else jsonb_build_object('question_id', r -> 'question_id', 'selected_position', r -> 'selected',
                                   'is_correct', r -> 'is_correct', 'correct_position', r -> 'correct_position',
                                   'explanation', r -> 'explanation') end
         order by (r ->> 'ord')::int), '[]'::jsonb)
  from jsonb_array_elements(p_rows) r
$$;

-- Records verified practice answers (idempotent per attempt/question), updates subject mastery and
-- the spaced-review queue, and awards practice XP. Sandbox answers are recorded but earn nothing.
create or replace function public._record_practice_answers(p_user uuid, p_session uuid, p_attempt_key text,
                                                           p_mode text, p_rows jsonb, p_sandbox boolean,
                                                           p_at timestamptz)
returns int language plpgsql security definer set search_path = public as $$
declare r jsonb; v_xp int := 0; v_rows int;
begin
  for r in select * from jsonb_array_elements(p_rows) loop
    insert into user_answers (user_id, session_id, question_id, selected_position, is_correct, mode,
                              answered_at, synced_at, is_provisional, client_answer_id)
    values (p_user, p_session, (r ->> 'question_id')::uuid, coalesce((r ->> 'selected')::smallint, 0),
            (r ->> 'is_correct')::boolean, case when p_sandbox then 'sandbox' else p_mode end,
            p_at, p_at, false, md5(p_attempt_key || ':' || (r ->> 'question_id'))::uuid)
    on conflict (user_id, client_answer_id) do nothing;
    get diagnostics v_rows = row_count;
    continue when v_rows = 0 or p_sandbox;

    insert into subject_mastery (user_id, category_slug, answered, correct, status, updated_at)
    values (p_user, r ->> 'category_slug', 1, case when (r ->> 'is_correct')::boolean then 1 else 0 end,
            'learning', p_at)
    on conflict (user_id, category_slug) do update set
      answered = subject_mastery.answered + 1,
      correct = subject_mastery.correct + excluded.correct,
      status = case when subject_mastery.status = 'not_started' then 'learning' else subject_mastery.status end,
      updated_at = p_at;

    -- Simple spaced review on existing review_schedule: wrong -> due tomorrow; right -> interval grows.
    insert into review_schedule (user_id, question_id, due_at, interval_days, ease, repetitions)
    values (p_user, (r ->> 'question_id')::uuid, p_at + interval '1 day', 1, 2.5,
            case when (r ->> 'is_correct')::boolean then 1 else 0 end)
    on conflict (user_id, question_id) do update set
      interval_days = case when (r ->> 'is_correct')::boolean
                           then least(review_schedule.interval_days * review_schedule.ease, 365) else 1 end,
      repetitions = case when (r ->> 'is_correct')::boolean then review_schedule.repetitions + 1 else 0 end,
      due_at = p_at + make_interval(days => ceil(case when (r ->> 'is_correct')::boolean
                           then least(review_schedule.interval_days * review_schedule.ease, 365) else 1 end)::int);

    v_xp := v_xp + _award_practice_answer_xp(p_user, (r ->> 'question_id')::uuid,
                                             (r ->> 'is_correct')::boolean, p_at);
  end loop;
  return v_xp;
end $$;

-- Eligible practice pool: approved, not ranked (ranked keys are never revealed in practice);
-- sandbox pool: any draft/review/approved content, for content testers only.
create or replace function public._practice_eligible(p_status text, p_ranked boolean, p_sandbox boolean)
returns boolean language sql immutable as $$
  select case when p_sandbox then p_status in ('draft_unverified', 'needs_review', 'approved')
              else p_status = 'approved' and not p_ranked end
$$;
