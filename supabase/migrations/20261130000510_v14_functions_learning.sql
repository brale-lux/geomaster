-- GeoMaster 1.4 / 0510: Learning Mode server functions (v1.4 §2).

create or replace function public._learning_node_unlocked(p_user uuid, p_node uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select n.is_open_intro
      or not exists (select 1 from learning_prerequisites p where p.node_id = n.id)
      or exists (
           select 1 from learning_prerequisites g where g.node_id = n.id
           group by g.requirement_group
           having bool_and(exists (select 1 from user_learning_progress u
                                   where u.user_id = p_user and u.node_id = g.requires_node_id
                                     and u.status = 'passed')))
  from learning_nodes n where n.id = p_node
$$;

-- Full curriculum map for the signed-in user: tiers, nodes, status and content readiness.
create or replace function public._get_learning_map(p_user uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'policy', _policy_config('learning'),
    'tiers', coalesce((select jsonb_agg(jsonb_build_object(
      'slug', t.slug, 'position', t.position, 'display_name', t.display_name, 'description', t.description,
      'nodes', coalesce((select jsonb_agg(jsonb_build_object(
          'id', n.id, 'slug', n.slug, 'title', n.title, 'summary', n.summary,
          'primary_category_slug', n.primary_category_slug, 'is_mixed', n.is_mixed,
          'secondary_category_slugs', coalesce((select jsonb_agg(c.category_slug order by c.category_slug)
                                                from learning_node_categories c where c.node_id = n.id), '[]'::jsonb),
          'learning_objectives', to_jsonb(n.learning_objectives),
          'question_count', n.question_count, 'pass_threshold', n.pass_threshold,
          'is_open_intro', n.is_open_intro, 'editorial_status', n.editorial_status,
          'status', case when p.status = 'passed' then 'passed'
                         when not _learning_node_unlocked(p_user, n.id) then 'locked'
                         when p.status = 'in_progress' then 'in_progress' else 'available' end,
          'best_score', coalesce(p.best_score, 0), 'attempts', coalesce(p.attempts, 0),
          'prerequisites', coalesce((select jsonb_agg(jsonb_build_object('group', r.requirement_group,
                                       'node_slug', rn.slug, 'title', rn.title) order by r.requirement_group, rn.sort_order)
                                     from learning_prerequisites r join learning_nodes rn on rn.id = r.requires_node_id
                                     where r.node_id = n.id), '[]'::jsonb),
          'approved_question_pool', (select count(*) from learning_node_questions lq join questions q on q.id = lq.question_id
                                     where lq.node_id = n.id and _practice_eligible(q.editorial_status, q.ranked_eligible, false)),
          'content_mode', case when n.editorial_status = 'approved'
                                 and (select count(*) from learning_node_questions lq join questions q on q.id = lq.question_id
                                      where lq.node_id = n.id and _practice_eligible(q.editorial_status, q.ranked_eligible, false))
                                     >= n.question_count
                               then 'ready' else 'sandbox_only' end)
        order by n.sort_order)
        from learning_nodes n left join user_learning_progress p on p.node_id = n.id and p.user_id = p_user
        where n.tier_slug = t.slug and n.editorial_status <> 'retired'), '[]'::jsonb))
      order by t.position) from learning_tiers t), '[]'::jsonb))
$$;

create or replace function public._start_learning_node(p_user uuid, p_node uuid, p_client_session uuid,
                                                       p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_node learning_nodes; v_sess user_learning_sessions; v_sandbox boolean; v_ids uuid[]; v_pool int;
  v_tester boolean := (select app_role in ('tester', 'editor', 'admin') from profiles where id = p_user);
begin
  select * into v_sess from user_learning_sessions where user_id = p_user and client_session_id = p_client_session;
  if v_sess.id is not null then
    if v_sess.learning_node_id is distinct from p_node then
      raise exception 'client session id already used for another lesson' using errcode = '22023';
    end if;
    return jsonb_build_object('session_id', v_sess.id, 'mode', case when v_sess.is_sandbox then 'sandbox' else 'learn' end,
                              'status', v_sess.status, 'questions', _question_payload(v_sess.question_ids),
                              'result', v_sess.result);
  end if;

  select * into v_node from learning_nodes where id = p_node and editorial_status <> 'retired';
  if v_node.id is null then raise exception 'lesson not found' using errcode = 'P0002'; end if;

  select count(*) into v_pool from learning_node_questions lq join questions q on q.id = lq.question_id
  where lq.node_id = p_node and _practice_eligible(q.editorial_status, q.ranked_eligible, false);
  v_sandbox := not (v_node.editorial_status = 'approved' and v_pool >= v_node.question_count);

  if v_sandbox and not coalesce(v_tester, false) then
    raise exception 'lesson content is still in editorial review' using errcode = 'P0001',
      hint = 'Draft content is playable only by content testers in sandbox mode.';
  end if;
  -- Prerequisites are enforced server-side for every verified session.
  if not v_sandbox and not _learning_node_unlocked(p_user, p_node) then
    raise exception 'lesson is locked: complete its prerequisites first' using errcode = '42501';
  end if;

  -- Freshness: least recently answered first, then a per-session deterministic shuffle.
  select array_agg(id order by last_seen nulls first, shuffle) into v_ids from (
    select q.id, (select max(ua.answered_at) from user_answers ua where ua.user_id = p_user and ua.question_id = q.id) as last_seen,
           md5(p_client_session::text || q.id::text) as shuffle
    from learning_node_questions lq join questions q on q.id = lq.question_id
    where lq.node_id = p_node and _practice_eligible(q.editorial_status, q.ranked_eligible, v_sandbox)
    order by 2 nulls first, 3 limit v_node.question_count) s;
  if coalesce(cardinality(v_ids), 0) = 0 then
    raise exception 'no questions are linked to this lesson yet' using errcode = 'P0001';
  end if;

  insert into user_learning_sessions (user_id, mode, category_slug, learning_node_id, started_at, client_session_id,
                                      question_ids, is_sandbox)
  values (p_user, case when v_sandbox then 'sandbox' else 'learn' end, v_node.primary_category_slug, p_node, p_at,
          p_client_session, v_ids, v_sandbox)
  returning * into v_sess;

  if not v_sandbox then
    insert into user_learning_progress (user_id, node_id, status, last_attempt_at, policy_version_id)
    values (p_user, p_node, 'in_progress', p_at, active_policy_id('learning'))
    on conflict (user_id, node_id) do update set last_attempt_at = p_at;
  end if;

  return jsonb_build_object('session_id', v_sess.id, 'mode', case when v_sandbox then 'sandbox' else 'learn' end,
                            'status', 'in_progress', 'sandbox_notice',
                            case when v_sandbox then 'Draft content: no XP, mastery or progress is recorded.' end,
                            'pass_threshold', v_node.pass_threshold, 'questions', _question_payload(v_ids));
end $$;

create or replace function public._submit_learning_node(p_user uuid, p_session uuid, p_answers jsonb, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_sess user_learning_sessions; v_node learning_nodes; v_rows jsonb; v_correct int; v_total int;
  v_score numeric; v_passed boolean; v_xp int := 0; v_lesson_xp int := 0; v_was_passed boolean;
  v_room int; c jsonb := _policy_config('xp_awards'); v_result jsonb; v_unlocked jsonb;
begin
  select * into v_sess from user_learning_sessions where id = p_session for update;
  if v_sess.id is null or v_sess.user_id <> p_user then
    raise exception 'session not found' using errcode = 'P0002';
  end if;
  if v_sess.status = 'submitted' then
    return v_sess.result || jsonb_build_object('replayed', true);   -- offline resync / retry: no new awards
  end if;
  if v_sess.status <> 'in_progress' or v_sess.learning_node_id is null then
    raise exception 'session cannot be submitted' using errcode = '22023';
  end if;
  select * into v_node from learning_nodes where id = v_sess.learning_node_id;

  select jsonb_agg(to_jsonb(s)), count(*) filter (where s.is_correct), count(*)
  into v_rows, v_correct, v_total from _score_answers(v_sess.question_ids, p_answers) s;
  v_score := round(v_correct::numeric / greatest(v_total, 1), 3);
  v_passed := v_score >= v_node.pass_threshold;

  v_xp := _record_practice_answers(p_user, v_sess.id, 'learn:' || v_sess.id, 'learn', v_rows, v_sess.is_sandbox, p_at);

  if not v_sess.is_sandbox then
    select status = 'passed' into v_was_passed from user_learning_progress where user_id = p_user and node_id = v_node.id;
    update user_learning_progress set
      attempts = attempts + 1, last_score = v_score, best_score = greatest(best_score, v_score),
      status = case when v_passed then 'passed' else status end,
      first_passed_at = coalesce(first_passed_at, case when v_passed then p_at end), last_attempt_at = p_at
    where user_id = p_user and node_id = v_node.id;

    -- v1.3: completed lesson +20 XP once per lesson per UTC day, within the non-competitive cap.
    perform _lock_user_awards(p_user);
    v_room := (c ->> 'noncompetitive_daily_cap')::int
              - _xp_today(p_user, array['practice_correct', 'practice_incorrect', 'lesson_complete'], p_at);
    v_lesson_xp := _award_xp_at(p_user, least((c ->> 'lesson_complete')::int, greatest(v_room, 0)),
                                'lesson_complete', 'lesson:' || v_node.id || ':' || _utc_date(p_at),
                                'lesson completed', p_at);
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('node_id', n.id, 'slug', n.slug, 'title', n.title) order by n.sort_order), '[]')
  into v_unlocked from learning_nodes n
  where v_passed and not coalesce(v_was_passed, false) and not v_sess.is_sandbox
    and exists (select 1 from learning_prerequisites p where p.node_id = n.id and p.requires_node_id = v_node.id)
    and _learning_node_unlocked(p_user, n.id);

  v_result := jsonb_build_object(
    'session_id', v_sess.id, 'node_slug', v_node.slug, 'mode', case when v_sess.is_sandbox then 'sandbox' else 'learn' end,
    'correct_count', v_correct, 'total_count', v_total, 'score', v_score, 'pass_threshold', v_node.pass_threshold,
    'passed', v_passed, 'xp_awarded', v_xp + v_lesson_xp, 'lesson_xp', v_lesson_xp,
    'next_step', case when v_passed then 'continue' else 'retry' end,
    'newly_unlocked', v_unlocked, 'feedback', _feedback_json(v_rows));

  update user_learning_sessions set status = 'submitted', ended_at = p_at, correct_count = v_correct,
    total_count = v_total, passed = v_passed, result = v_result
  where id = v_sess.id;
  return v_result;
end $$;

-- Client-facing wrappers: identity from the JWT, time from the server.
create or replace function public.get_learning_map()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _get_learning_map(auth.uid());
end $$;

create or replace function public.start_learning_node(p_node uuid, p_client_session uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _start_learning_node(auth.uid(), p_node, p_client_session, now());
end $$;

create or replace function public.submit_learning_node(p_session uuid, p_answers jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _submit_learning_node(auth.uid(), p_session, p_answers, now());
end $$;
