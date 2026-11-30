-- GeoMaster 1.4 / 0520: Daily World Challenge server functions (v1.4 §3).
-- One production challenge per UTC date, server-selected and versioned. Rewards: the existing v1.3
-- daily_complete (+30) and daily_perfect (+20) XP, once per UTC date, plus v1.3 league points.
-- Missed days: the streak resets to 0 once a full UTC date passes without a completed challenge.
-- Late play: an attempt must be STARTED before 00:00 UTC and SUBMITTED within the policy grace period.

create or replace function public._ensure_daily_challenge(p_date date, p_mode text, p_at timestamptz)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  c jsonb := _policy_config('daily_challenge'); v_id uuid; v_n int := coalesce((c ->> 'question_count')::int, 10);
  v_fresh int := coalesce((c ->> 'freshness_days')::int, 30); v_ids uuid[];
begin
  if p_mode not in ('production', 'sandbox') then raise exception 'bad mode'; end if;
  select id into v_id from daily_challenges where challenge_date = p_date and content_mode = p_mode;
  if v_id is not null then return v_id; end if;

  -- Deterministic, category-interleaved selection seeded by the date. Production uses approved,
  -- ranked-eligible questions only and avoids questions used in the last v_fresh production dailies.
  for v_pass in 1 .. 2 loop
    select array_agg(id order by rn, h) into v_ids from (
      select q.id, md5(p_date::text || q.external_id) as h,
             row_number() over (partition by q.primary_category_slug order by md5(p_date::text || q.external_id)) as rn
      from questions q
      where case when p_mode = 'production' then q.editorial_status = 'approved' and q.ranked_eligible
                 else q.editorial_status in ('draft_unverified', 'needs_review', 'approved') end
        and (v_pass = 2 or not exists (
              select 1 from daily_challenge_questions dq join daily_challenges d on d.id = dq.daily_challenge_id
              where dq.question_id = q.id and d.content_mode = p_mode
                and d.challenge_date between p_date - v_fresh and p_date - 1))
      order by rn, h limit v_n) s;
    exit when coalesce(cardinality(v_ids), 0) >= v_n;
  end loop;
  if coalesce(cardinality(v_ids), 0) < v_n then
    return null;   -- not enough approved content: no production challenge is faked
  end if;

  insert into daily_challenges (challenge_date, title, opens_at, closes_at, content_mode, question_count,
                                policy_version_id, selection_version)
  values (p_date, 'Daily World Challenge ' || to_char(p_date, 'YYYY-MM-DD'),
          p_date::timestamp at time zone 'utc', (p_date + 1)::timestamp at time zone 'utc',
          p_mode, v_n, active_policy_id('daily_challenge'), 'v1-interleaved-md5')
  on conflict (challenge_date, content_mode) do nothing
  returning id into v_id;
  if v_id is null then   -- a concurrent caller created it first
    select id into v_id from daily_challenges where challenge_date = p_date and content_mode = p_mode;
    return v_id;
  end if;
  insert into daily_challenge_questions (daily_challenge_id, question_id, position)
  select v_id, x.id, x.ord from unnest(v_ids) with ordinality as x(id, ord);
  return v_id;
end $$;

-- Effective streak: a streak survives only if the last completion was today or yesterday (UTC).
create or replace function public._effective_streak(p_user uuid, p_at timestamptz)
returns int language sql stable security definer set search_path = public as $$
  select coalesce((select case when last_completed_date >= _utc_date(p_at) - 1 then current_streak else 0 end
                   from daily_streaks where user_id = p_user), 0)
$$;

create or replace function public._get_daily_status(p_user uuid, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_date date := _utc_date(p_at); v_id uuid; v_att competition_attempts;
begin
  v_id := _ensure_daily_challenge(v_date, 'production', p_at);
  if v_id is not null then
    select * into v_att from competition_attempts where user_id = p_user and daily_challenge_id = v_id;
  end if;
  return jsonb_build_object(
    'challenge_date', v_date,
    'resets_at_utc', (v_date + 1)::timestamp at time zone 'utc',
    'available', v_id is not null,
    'unavailable_reason', case when v_id is null then 'not_enough_approved_content' end,
    'state', case when v_id is null then 'unavailable' when v_att.status = 'scored' then 'completed'
                  when v_att.status = 'in_progress' then 'in_progress' when v_att.status = 'void' then 'missed'
                  else 'available' end,
    'result', case when v_att.status = 'scored' then v_att.result end,
    'current_streak', _effective_streak(p_user, p_at),
    'longest_streak', coalesce((select longest_streak from daily_streaks where user_id = p_user), 0),
    'sandbox_available', (select app_role in ('tester', 'editor', 'admin') from profiles where id = p_user));
end $$;

create or replace function public._start_daily_challenge(p_user uuid, p_sandbox boolean, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_date date := _utc_date(p_at); v_id uuid; v_ch daily_challenges; v_att competition_attempts;
begin
  if p_sandbox and not (select app_role in ('tester', 'editor', 'admin') from profiles where id = p_user) then
    raise exception 'sandbox daily is limited to content testers' using errcode = '42501';
  end if;
  v_id := _ensure_daily_challenge(v_date, case when p_sandbox then 'sandbox' else 'production' end, p_at);
  if v_id is null then
    raise exception 'no daily challenge today: not enough approved content' using errcode = 'P0001';
  end if;
  select * into v_ch from daily_challenges where id = v_id;

  select * into v_att from competition_attempts where user_id = p_user and daily_challenge_id = v_id;
  if v_att.id is null then
    insert into competition_attempts (user_id, mode, daily_challenge_id, status, started_at, question_ids, is_sandbox)
    values (p_user, 'daily', v_id, 'in_progress', p_at,
            (select array_agg(question_id order by position) from daily_challenge_questions where daily_challenge_id = v_id),
            p_sandbox)
    on conflict (user_id, daily_challenge_id) where daily_challenge_id is not null do nothing;
    select * into v_att from competition_attempts where user_id = p_user and daily_challenge_id = v_id;
  end if;
  if v_att.status <> 'in_progress' then
    -- One attempt per user per day: no retries that could boost competitive scores.
    return jsonb_build_object('attempt_id', v_att.id, 'status', v_att.status, 'result', v_att.result);
  end if;
  return jsonb_build_object('attempt_id', v_att.id, 'status', 'in_progress', 'challenge_date', v_ch.challenge_date,
                            'mode', v_ch.content_mode, 'closes_at_utc', v_ch.closes_at,
                            'sandbox_notice', case when p_sandbox then 'Sandbox daily: draft content, not a verified result. No XP, LP or streak.' end,
                            'questions', _question_payload(v_att.question_ids));
end $$;

create or replace function public._submit_daily_challenge(p_user uuid, p_attempt uuid, p_answers jsonb, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_att competition_attempts; v_ch daily_challenges; v_rows jsonb; v_correct int; v_total int;
  cx jsonb := _policy_config('xp_awards'); cd jsonb := _policy_config('daily_challenge');
  cl jsonb := _policy_config('league_scoring');
  v_xp int := 0; v_lp int := 0; v_mem league_memberships; v_rows_ins int; v_streak daily_streaks;
  v_result jsonb; v_event text; v_award_at timestamptz;
begin
  select * into v_att from competition_attempts where id = p_attempt for update;
  if v_att.id is null or v_att.user_id <> p_user or v_att.mode <> 'daily' then
    raise exception 'attempt not found' using errcode = 'P0002';
  end if;
  if v_att.status = 'scored' then return v_att.result || jsonb_build_object('replayed', true); end if;
  if v_att.status <> 'in_progress' then
    return jsonb_build_object('status', v_att.status, 'reason', 'attempt_closed');
  end if;
  select * into v_ch from daily_challenges where id = v_att.daily_challenge_id;

  if p_at > v_ch.closes_at + make_interval(secs => coalesce((cd ->> 'submission_grace_seconds')::int, 0))
     or v_att.started_at >= v_ch.closes_at then
    update competition_attempts set status = 'void', submitted_at = p_at,
      result = jsonb_build_object('status', 'void', 'reason', 'window_closed')
    where id = v_att.id;
    return jsonb_build_object('status', 'void', 'reason', 'window_closed');
  end if;

  select jsonb_agg(to_jsonb(s)), count(*) filter (where s.is_correct), count(*)
  into v_rows, v_correct, v_total from _score_answers(v_att.question_ids, p_answers) s;

  insert into competition_answers (attempt_id, question_id, selected_position, is_correct, answered_at, server_elapsed_ms)
  select v_att.id, (r ->> 'question_id')::uuid, (r ->> 'selected')::smallint, (r ->> 'is_correct')::boolean, p_at,
         (extract(epoch from (p_at - v_att.started_at)) * 1000)::int
  from jsonb_array_elements(v_rows) r
  on conflict do nothing;

  if not v_att.is_sandbox then
    v_event := 'daily:' || v_ch.challenge_date;
    -- Daily XP is dated to the challenge's UTC date even when submitted inside the grace period,
    -- so a late-evening attempt never eats into the next day's daily cap.
    v_award_at := least(p_at, v_ch.closes_at - interval '1 millisecond');
    perform _lock_user_awards(p_user);
    -- v1.3: +30 first completion, +20 perfect, once per UTC date, separate 50/day cap.
    v_xp := _award_xp_at(p_user, least((cx ->> 'daily_complete')::int,
                           (cx ->> 'daily_challenge_daily_cap')::int - _xp_today(p_user, array['daily_complete', 'daily_perfect'], v_award_at)),
                         'daily_complete', v_event, 'daily challenge completed', v_award_at);
    if v_correct = v_total then
      v_xp := v_xp + _award_xp_at(p_user, least((cx ->> 'daily_perfect')::int,
                       (cx ->> 'daily_challenge_daily_cap')::int - _xp_today(p_user, array['daily_complete', 'daily_perfect'], v_award_at)),
                     'daily_perfect', v_event, 'daily challenge perfect score', v_award_at);
    end if;

    -- v1.3 A2 league points, only if the player is in this week's league and only once per challenge.
    select m.* into v_mem from league_memberships m join league_seasons s on s.id = m.season_id
    where m.user_id = p_user and p_at between s.starts_at and s.ends_at and s.status <> 'closed';
    if v_mem.user_id is not null then
      insert into award_idempotency_keys (user_id, source_event_id, award_type)
      values (p_user, v_event, 'lp:daily') on conflict do nothing;
      get diagnostics v_rows_ins = row_count;
      if v_rows_ins = 1 then
        v_lp := least((select points from league_scoring_rules where policy_version_id = active_policy_id('league_scoring')
                         and rule_key = 'daily_completion')
                      + v_correct * (select points from league_scoring_rules where policy_version_id = active_policy_id('league_scoring')
                                     and rule_key = 'daily_per_correct'),
                      coalesce((cl ->> 'daily_challenge_max_lp')::int, 30));
        update league_memberships set league_points = league_points + v_lp, daily_correct = daily_correct + v_correct,
          lp_reached_at = p_at
        where season_id = v_mem.season_id and user_id = p_user;
      end if;
    end if;

    insert into daily_streaks (user_id, current_streak, longest_streak, last_completed_date, total_completed, updated_at)
    values (p_user, 1, 1, v_ch.challenge_date, 1, p_at)
    on conflict (user_id) do update set
      current_streak = case when daily_streaks.last_completed_date = excluded.last_completed_date then daily_streaks.current_streak
                            when daily_streaks.last_completed_date = excluded.last_completed_date - 1 then daily_streaks.current_streak + 1
                            else 1 end,
      longest_streak = greatest(daily_streaks.longest_streak,
                            case when daily_streaks.last_completed_date = excluded.last_completed_date then daily_streaks.current_streak
                                 when daily_streaks.last_completed_date = excluded.last_completed_date - 1 then daily_streaks.current_streak + 1
                                 else 1 end),
      total_completed = daily_streaks.total_completed
                        + case when daily_streaks.last_completed_date = excluded.last_completed_date then 0 else 1 end,
      last_completed_date = greatest(daily_streaks.last_completed_date, excluded.last_completed_date),
      updated_at = p_at
    returning * into v_streak;
  end if;

  -- Feedback is correct/incorrect only; answers and explanations unlock after the UTC day closes.
  v_result := jsonb_build_object(
    'status', 'scored', 'challenge_date', v_ch.challenge_date, 'mode', v_ch.content_mode,
    'correct_count', v_correct, 'total_count', v_total, 'perfect', v_correct = v_total,
    'xp_awarded', v_xp, 'lp_awarded', v_lp, 'current_streak', coalesce(v_streak.current_streak, 0),
    'review_available_at_utc', v_ch.closes_at,
    'breakdown', (select jsonb_agg(jsonb_build_object('question_id', r -> 'question_id', 'is_correct', r -> 'is_correct',
                                                      'category_slug', r -> 'category_slug') order by (r ->> 'ord')::int)
                  from jsonb_array_elements(v_rows) r));
  update competition_attempts set status = 'scored', submitted_at = p_at, score = v_correct, correct_count = v_correct,
    result = v_result
  where id = v_att.id;
  return v_result;
end $$;

-- Previous-day review: answers and explanations only after the challenge has closed.
create or replace function public._get_daily_review(p_user uuid, p_date date, p_at timestamptz)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_ch daily_challenges; v_att competition_attempts;
begin
  select * into v_ch from daily_challenges where challenge_date = p_date and content_mode = 'production';
  if v_ch.id is null then raise exception 'no challenge on that date' using errcode = 'P0002'; end if;
  if p_at < v_ch.closes_at then
    raise exception 'review opens after 00:00 UTC' using errcode = '42501';
  end if;
  select * into v_att from competition_attempts where user_id = p_user and daily_challenge_id = v_ch.id;
  return jsonb_build_object('challenge_date', p_date, 'my_status', coalesce(v_att.status, 'not_played'),
    'my_correct', v_att.correct_count,
    'questions', (select jsonb_agg(jsonb_build_object('position', dq.position, 'question_id', q.id, 'prompt', q.prompt,
                    'options', (select jsonb_agg(o.option_text order by o.position) from question_options o where o.question_id = q.id),
                    'correct_position', k.correct_position, 'explanation', q.explanation,
                    'my_selected_position', ca.selected_position) order by dq.position)
                  from daily_challenge_questions dq join questions q on q.id = dq.question_id
                  join question_answer_keys k on k.question_id = q.id
                  left join competition_answers ca on ca.attempt_id = v_att.id and ca.question_id = q.id
                  where dq.daily_challenge_id = v_ch.id));
end $$;

create or replace function public._get_daily_history(p_user uuid, p_limit int)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x order by x ->> 'challenge_date' desc), '[]'::jsonb) from (
    select jsonb_build_object('challenge_date', d.challenge_date, 'status', a.status, 'correct_count', a.correct_count,
                              'total_count', d.question_count) as x
    from competition_attempts a join daily_challenges d on d.id = a.daily_challenge_id
    where a.user_id = p_user and a.mode = 'daily' and d.content_mode = 'production'
    order by d.challenge_date desc limit least(greatest(p_limit, 1), 90)) s
$$;

-- Weekly (Mon–Sun UTC) or monthly leaderboard from verified production results only.
create or replace function public._get_daily_leaderboard(p_user uuid, p_period text, p_anchor date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_from date; v_to date;
begin
  if p_period = 'week' then
    v_from := p_anchor - (extract(isodow from p_anchor)::int - 1); v_to := v_from + 6;
  elsif p_period = 'month' then
    v_from := date_trunc('month', p_anchor)::date; v_to := (date_trunc('month', p_anchor) + interval '1 month - 1 day')::date;
  else raise exception 'period must be week or month' using errcode = '22023';
  end if;
  return jsonb_build_object('period', p_period, 'from', v_from, 'to', v_to, 'entries', coalesce((
    select jsonb_agg(jsonb_build_object('rank', rnk, 'public_name', public_player_name(user_id),
                                        'total_correct', total_correct, 'challenges_completed', n,
                                        'is_me', user_id = p_user) order by rnk)
    from (select a.user_id, sum(a.correct_count) as total_correct, count(*) as n,
                 rank() over (order by sum(a.correct_count) desc, count(*) desc) as rnk
          from competition_attempts a join daily_challenges d on d.id = a.daily_challenge_id
          join profiles p on p.id = a.user_id
          where a.mode = 'daily' and a.status = 'scored' and not a.is_sandbox and d.content_mode = 'production'
            and d.challenge_date between v_from and v_to and not p.is_guest
          group by a.user_id order by 4 limit 100) t), '[]'::jsonb));
end $$;

-- Client-facing wrappers.
create or replace function public.get_daily_status()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _get_daily_status(auth.uid(), now());
end $$;
create or replace function public.start_daily_challenge(p_sandbox boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _start_daily_challenge(auth.uid(), p_sandbox, now());
end $$;
create or replace function public.submit_daily_challenge(p_attempt uuid, p_answers jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _submit_daily_challenge(auth.uid(), p_attempt, p_answers, now());
end $$;
create or replace function public.get_daily_review(p_date date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _get_daily_review(auth.uid(), p_date, now());
end $$;
create or replace function public.get_daily_history(p_limit int default 30)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _get_daily_history(auth.uid(), p_limit);
end $$;
create or replace function public.get_daily_leaderboard(p_period text, p_anchor date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _get_daily_leaderboard(auth.uid(), p_period, coalesce(p_anchor, _utc_date(now())));
end $$;
