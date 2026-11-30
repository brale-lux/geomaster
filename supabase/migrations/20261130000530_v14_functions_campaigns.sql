-- GeoMaster 1.4 / 0530: Explorer Campaign server functions (v1.4 §4).
-- Unlocks, chronological progression, scoring and rewards are enforced here, never only in the UI.
-- Award idempotency keys follow v1.4 §4.2: (user, campaign, chapter, award_type) / (user, campaign, award_type).

create or replace function public._ensure_starter_unlocks(p_user uuid, p_at timestamptz)
returns void language sql security definer set search_path = public as $$
  insert into user_campaign_unlocks (user_id, campaign_id, unlocked_at, unlock_source, policy_version_id)
  select p_user, r.target_campaign_id, p_at, 'starter', r.policy_version_id
  from campaign_unlock_rules r
  where r.policy_version_id = active_policy_id('campaign_unlocks') and r.rule_type = 'starter'
  on conflict do nothing
$$;

create or replace function public._campaign_unlocked(p_user uuid, p_campaign uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from user_campaign_unlocks where user_id = p_user and campaign_id = p_campaign)
$$;

-- Applies every satisfied rule group of the active policy; returns newly unlocked campaign slugs.
create or replace function public._evaluate_campaign_unlocks(p_user uuid, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_new jsonb;
begin
  with satisfied as (
    select r.target_campaign_id, min(r.rule_group) as rule_group
    from campaign_unlock_rules r
    where r.policy_version_id = active_policy_id('campaign_unlocks')
    group by r.target_campaign_id, r.rule_group
    having bool_and(r.rule_type = 'starter'
                    or exists (select 1 from user_campaign_progress p where p.user_id = p_user
                               and p.campaign_id = r.requires_campaign_id and p.status = 'completed'))
  ), ins as (
    insert into user_campaign_unlocks (user_id, campaign_id, unlocked_at, unlock_source, policy_version_id)
    select distinct on (s.target_campaign_id) p_user, s.target_campaign_id, p_at,
           'rule_group:' || s.rule_group, active_policy_id('campaign_unlocks')
    from satisfied s order by s.target_campaign_id, s.rule_group
    on conflict do nothing
    returning campaign_id
  )
  select coalesce(jsonb_agg(c.slug order by c.sort_order), '[]'::jsonb) into v_new
  from ins join explorer_campaigns c on c.id = ins.campaign_id;
  return v_new;
end $$;

create or replace function public._level_pool_count(p_level uuid, p_sandbox boolean)
returns int language sql stable security definer set search_path = public as $$
  select count(*)::int from campaign_level_questions lq join questions q on q.id = lq.question_id
  where lq.level_id = p_level and _practice_eligible(q.editorial_status, q.ranked_eligible, p_sandbox)
    and (p_sandbox or lq.link_status = 'confirmed')
$$;

-- Reward-bearing play requires an approved campaign, an approved level and enough approved, confirmed questions.
create or replace function public._level_ready(p_level uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select l.editorial_status = 'approved' and c.editorial_status = 'approved'
         and _level_pool_count(l.id, false) >= l.question_count
  from campaign_levels l join explorer_campaigns c on c.id = l.campaign_id where l.id = p_level
$$;

create or replace function public._level_passed(p_user uuid, p_level uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from user_campaign_level_attempts
                 where user_id = p_user and level_id = p_level and passed and not is_sandbox)
$$;

-- Human-readable unlock requirement built from the rule data (shown on locked cards).
create or replace function public._unlock_requirement_text(p_campaign uuid)
returns text language sql stable security definer set search_path = public as $$
  with groups as (
    select r.rule_group, bool_or(r.rule_type = 'starter') as is_starter,
           string_agg(h.display_name, ' and ' order by h.display_name) as names
    from campaign_unlock_rules r
    left join explorer_campaigns c on c.id = r.requires_campaign_id
    left join historical_people h on h.id = c.historical_person_id
    where r.target_campaign_id = p_campaign and r.policy_version_id = active_policy_id('campaign_unlocks')
    group by r.rule_group)
  select case when (select bool_or(is_starter) from groups) then 'Unlocked from the start'
              when not exists (select 1 from groups) then 'Not yet available'
              when (select count(*) from groups) = 1 then 'Complete the ' || (select names from groups) || ' campaign'
              else 'Complete any one of these campaigns: '
                   || (select string_agg(names, ', ' order by rule_group) from groups) end
$$;

create or replace function public._campaign_rewards_json(p_campaign uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('award_type', d.award_type, 'chapter_id', d.chapter_id,
                                               'badge_slug', d.badge_slug, 'badge_name', b.name, 'amount', d.amount)
                            order by d.award_type, d.chapter_id), '[]'::jsonb)
  from campaign_reward_definitions d left join badge_definitions b on b.slug = d.badge_slug
  where d.campaign_id = p_campaign and d.policy_version_id = active_policy_id('campaign_rewards')
$$;

-- Collection: ALL campaigns, starters unlocked, the rest visible with their exact unlock requirement.
create or replace function public._get_campaign_collection(p_user uuid, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform _ensure_starter_unlocks(p_user, p_at);
  perform _evaluate_campaign_unlocks(p_user, p_at);
  return jsonb_build_object(
    'active_campaign_slug', (select c.slug from user_campaign_selection s join explorer_campaigns c on c.id = s.active_campaign_id
                             where s.user_id = p_user),
    'campaigns', (select jsonb_agg(jsonb_build_object(
      'id', c.id, 'slug', c.slug, 'title', c.title, 'person_name', h.display_name, 'person_slug', h.slug,
      'date_label', c.date_label, 'overview', c.overview, 'route_summary', c.route_summary,
      'perspective_note', c.perspective_note, 'is_starter', c.is_starter,
      'state', case when p.status = 'completed' then 'completed' when p.status = 'in_progress' then 'in_progress'
                    when u.campaign_id is not null then 'unlocked' else 'locked' end,
      'unlock_requirement', _unlock_requirement_text(c.id),
      'chapter_count', (select count(*) from campaign_chapters ch where ch.campaign_id = c.id),
      'level_count', (select count(*) from campaign_levels l where l.campaign_id = c.id),
      'planned_level_count', c.planned_level_count, 'content_status', c.content_status,
      'editorial_status', c.editorial_status,
      'levels_ready', (select count(*) from campaign_levels l where l.campaign_id = c.id and _level_ready(l.id)),
      'levels_passed', coalesce(p.levels_passed, 0), 'chapters_completed', coalesce(p.chapters_completed, 0),
      'progress_pct', case when (select count(*) from campaign_levels l where l.campaign_id = c.id) = 0 then 0
                           else round(100.0 * coalesce(p.levels_passed, 0)
                                      / (select count(*) from campaign_levels l where l.campaign_id = c.id)) end,
      'rewards', _campaign_rewards_json(c.id),
      'is_placeholder_art', c.is_placeholder_art, 'icon_key', c.icon_key)
      order by c.sort_order)
      from explorer_campaigns c join historical_people h on h.id = c.historical_person_id
      left join user_campaign_unlocks u on u.campaign_id = c.id and u.user_id = p_user
      left join user_campaign_progress p on p.campaign_id = c.id and p.user_id = p_user
      where c.editorial_status <> 'retired'));
end $$;

-- Detail / preview. Locked campaigns are fully previewable; only play is refused.
create or replace function public._get_campaign_detail(p_user uuid, p_slug text, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_c explorer_campaigns; v_unlocked boolean; v_prev_passed boolean := true; v_out jsonb := '[]'; ch record; lv record;
        v_levels jsonb; v_status text;
begin
  perform _ensure_starter_unlocks(p_user, p_at);
  select * into v_c from explorer_campaigns where slug = p_slug and editorial_status <> 'retired';
  if v_c.id is null then raise exception 'campaign not found' using errcode = 'P0002'; end if;
  v_unlocked := _campaign_unlocked(p_user, v_c.id);
  for ch in select * from campaign_chapters where campaign_id = v_c.id order by chapter_number loop
    v_levels := '[]';
    for lv in select l.*, n.label as node_label, n.region_label, n.lat, n.lon, n.certainty, n.accessible_description
              from campaign_levels l join campaign_map_nodes n on n.id = l.map_node_id
              where l.chapter_id = ch.id order by l.level_number loop
      v_status := case when _level_passed(p_user, lv.id) then 'passed'
                       when not v_unlocked then 'locked'
                       when v_c.sequential_levels and not v_prev_passed then 'locked'
                       else 'available' end;
      v_prev_passed := v_status = 'passed';
      v_levels := v_levels || jsonb_build_object(
        'id', lv.id, 'level_number', lv.level_number, 'slug', lv.slug, 'title', lv.title, 'status', v_status,
        'timeframe', lv.timeframe_label, 'start_year', lv.start_year, 'end_year', lv.end_year,
        'story', lv.story_passage, 'learning_objectives', to_jsonb(lv.learning_objectives),
        'narrative_basis', lv.narrative_basis, 'source_status', lv.source_status, 'editorial_status', lv.editorial_status,
        'map_node', jsonb_build_object('label', lv.node_label, 'region', lv.region_label, 'lat', lv.lat, 'lon', lv.lon,
                                       'certainty', lv.certainty, 'accessible_description', lv.accessible_description),
        'categories', (select jsonb_agg(category_slug order by not is_primary, category_slug)
                       from campaign_level_categories where level_id = lv.id),
        'question_count', lv.question_count,
        'approved_questions', _level_pool_count(lv.id, false), 'draft_candidates', _level_pool_count(lv.id, true),
        'content_mode', case when _level_ready(lv.id) then 'ready' else 'sandbox_only' end);
    end loop;
    v_out := v_out || jsonb_build_object('chapter_number', ch.chapter_number, 'slug', ch.slug, 'title', ch.title,
      'introduction', ch.introduction, 'route_segment', ch.route_segment, 'recap', ch.recap,
      'planned_level_count', ch.planned_level_count, 'is_placeholder_art', ch.is_placeholder_art, 'levels', v_levels);
  end loop;
  return jsonb_build_object('slug', v_c.slug, 'title', v_c.title, 'date_label', v_c.date_label, 'overview', v_c.overview,
    'route_summary', v_c.route_summary, 'perspective_note', v_c.perspective_note, 'references', to_jsonb(v_c.reference_list),
    'is_unlocked', v_unlocked, 'unlock_requirement', _unlock_requirement_text(v_c.id),
    'content_status', v_c.content_status, 'editorial_status', v_c.editorial_status,
    'rewards', _campaign_rewards_json(v_c.id), 'chapters', v_out);
end $$;

create or replace function public._set_active_campaign(p_user uuid, p_slug text, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform _ensure_starter_unlocks(p_user, p_at);
  select id into v_id from explorer_campaigns where slug = p_slug;
  if v_id is null then raise exception 'campaign not found' using errcode = 'P0002'; end if;
  if not _campaign_unlocked(p_user, v_id) then
    raise exception 'campaign is locked' using errcode = '42501';
  end if;
  insert into user_campaign_selection (user_id, active_campaign_id, updated_at) values (p_user, v_id, p_at)
  on conflict (user_id) do update set active_campaign_id = excluded.active_campaign_id, updated_at = p_at;
  return jsonb_build_object('active_campaign_slug', p_slug);
end $$;

create or replace function public._start_campaign_level(p_user uuid, p_level uuid, p_client_attempt uuid, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_l campaign_levels; v_c explorer_campaigns; v_att user_campaign_level_attempts; v_sandbox boolean; v_ids uuid[];
  v_prev uuid; v_tester boolean := (select app_role in ('tester', 'editor', 'admin') from profiles where id = p_user);
begin
  select * into v_att from user_campaign_level_attempts where user_id = p_user and client_attempt_id = p_client_attempt;
  if v_att.id is not null then
    if v_att.level_id <> p_level then raise exception 'client attempt id reused' using errcode = '22023'; end if;
    return jsonb_build_object('attempt_id', v_att.id, 'status', v_att.status,
                              'mode', case when v_att.is_sandbox then 'sandbox' else 'campaign' end,
                              'questions', _question_payload(v_att.question_ids), 'result', v_att.result);
  end if;

  select * into v_l from campaign_levels where id = p_level;
  if v_l.id is null then raise exception 'level not found' using errcode = 'P0002'; end if;
  select * into v_c from explorer_campaigns where id = v_l.campaign_id;
  perform _ensure_starter_unlocks(p_user, p_at);
  v_sandbox := not _level_ready(p_level);

  if v_sandbox then
    if not coalesce(v_tester, false) then
      raise exception 'level content is still in editorial review' using errcode = 'P0001',
        hint = 'Draft campaign content is playable only by content testers in sandbox mode.';
    end if;
  else
    if not _campaign_unlocked(p_user, v_c.id) then
      raise exception 'campaign is locked' using errcode = '42501';
    end if;
    if v_c.sequential_levels then
      select id into v_prev from campaign_levels where campaign_id = v_c.id and level_number = v_l.level_number - 1;
      if v_prev is not null and not _level_passed(p_user, v_prev) then
        raise exception 'complete the previous level first' using errcode = '42501';
      end if;
    end if;
  end if;

  select array_agg(id order by h) into v_ids from (
    select q.id, md5(p_client_attempt::text || q.id::text) as h
    from campaign_level_questions lq join questions q on q.id = lq.question_id
    where lq.level_id = p_level and _practice_eligible(q.editorial_status, q.ranked_eligible, v_sandbox)
      and (v_sandbox or lq.link_status = 'confirmed')
    order by h limit v_l.question_count) s;
  if coalesce(cardinality(v_ids), 0) = 0 then
    raise exception 'no questions are linked to this level yet' using errcode = 'P0001';
  end if;

  insert into user_campaign_level_attempts (user_id, level_id, campaign_id, client_attempt_id, question_ids, is_sandbox, started_at)
  values (p_user, p_level, v_c.id, p_client_attempt, v_ids, v_sandbox, p_at)
  returning * into v_att;

  if not v_sandbox then
    insert into user_campaign_progress (user_id, campaign_id, checkpoint_level_id, started_at, last_played_at)
    values (p_user, v_c.id, p_level, p_at, p_at)
    on conflict (user_id, campaign_id) do update set last_played_at = p_at;
    insert into user_campaign_selection (user_id, active_campaign_id, updated_at) values (p_user, v_c.id, p_at)
    on conflict (user_id) do update set active_campaign_id = excluded.active_campaign_id, updated_at = p_at;
  end if;

  return jsonb_build_object('attempt_id', v_att.id, 'status', 'in_progress',
    'mode', case when v_sandbox then 'sandbox' else 'campaign' end,
    'sandbox_notice', case when v_sandbox then 'Draft campaign content: no progress, unlocks, badges, XP or GeoPoints.' end,
    'level', jsonb_build_object('title', v_l.title, 'story', v_l.story_passage, 'timeframe', v_l.timeframe_label,
                                'narrative_basis', v_l.narrative_basis, 'pass_threshold', v_l.pass_threshold),
    'questions', _question_payload(v_ids));
end $$;

-- Grants a badge once; returns true only on the first grant.
create or replace function public._grant_badge(p_user uuid, p_badge text, p_source text, p_policy uuid, p_at timestamptz)
returns boolean language plpgsql security definer set search_path = public as $$
declare v_rows int;
begin
  insert into user_badges (user_id, badge_slug, earned_at, award_source, policy_version_id)
  values (p_user, p_badge, p_at, p_source, p_policy) on conflict do nothing;
  get diagnostics v_rows = row_count;
  return v_rows = 1;
end $$;

create or replace function public._submit_campaign_level(p_user uuid, p_attempt uuid, p_answers jsonb, p_at timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_att user_campaign_level_attempts; v_l campaign_levels; v_c explorer_campaigns; v_rows jsonb;
  v_correct int; v_total int; v_passed boolean; v_xp int := 0; v_rewards jsonb := '[]'; v_unlocked jsonb := '[]';
  v_policy uuid := active_policy_id('campaign_rewards'); v_cfg jsonb := _policy_config('campaign_rewards');
  v_levels int; v_passed_levels int; v_chapters int; v_next uuid; d record; v_rows_ins int; v_result jsonb;
begin
  select * into v_att from user_campaign_level_attempts where id = p_attempt for update;
  if v_att.id is null or v_att.user_id <> p_user then raise exception 'attempt not found' using errcode = 'P0002'; end if;
  if v_att.status = 'submitted' then return v_att.result || jsonb_build_object('replayed', true); end if;
  if v_att.status <> 'in_progress' then raise exception 'attempt cannot be submitted' using errcode = '22023'; end if;
  select * into v_l from campaign_levels where id = v_att.level_id;
  select * into v_c from explorer_campaigns where id = v_att.campaign_id;

  select jsonb_agg(to_jsonb(s)), count(*) filter (where s.is_correct), count(*)
  into v_rows, v_correct, v_total from _score_answers(v_att.question_ids, p_answers) s;
  v_passed := v_correct::numeric / greatest(v_total, 1) >= v_l.pass_threshold;

  v_xp := _record_practice_answers(p_user, null, 'campaign:' || v_att.id, 'campaign', v_rows, v_att.is_sandbox, p_at);

  if v_passed and not v_att.is_sandbox then
    -- Mark this attempt passed first so progress counts include it.
    update user_campaign_level_attempts set passed = true where id = v_att.id;
    perform _lock_user_awards(p_user);

    select count(*) into v_levels from campaign_levels where campaign_id = v_c.id;
    select count(distinct a.level_id) into v_passed_levels from user_campaign_level_attempts a
    where a.user_id = p_user and a.campaign_id = v_c.id and a.passed and not a.is_sandbox;
    select count(*) into v_chapters from campaign_chapters ch
    where ch.campaign_id = v_c.id and exists (select 1 from campaign_levels l where l.chapter_id = ch.id)
      and not exists (select 1 from campaign_levels l where l.chapter_id = ch.id and not _level_passed(p_user, l.id));
    select id into v_next from campaign_levels l where l.campaign_id = v_c.id and not _level_passed(p_user, l.id)
    order by level_number limit 1;

    update user_campaign_progress set levels_passed = v_passed_levels, chapters_completed = v_chapters,
      checkpoint_level_id = coalesce(v_next, v_l.id), last_played_at = p_at,
      status = case when v_passed_levels >= v_levels then 'completed' else status end,
      completed_at = case when v_passed_levels >= v_levels then coalesce(completed_at, p_at) end
    where user_id = p_user and campaign_id = v_c.id;

    if coalesce((v_cfg ->> 'enabled')::boolean, false) then
      -- Chapter badges for every fully passed chapter (one-time).
      for d in select r.* from campaign_reward_definitions r join campaign_chapters ch on ch.id = r.chapter_id
               where r.policy_version_id = v_policy and r.campaign_id = v_c.id and r.award_type = 'chapter_badge'
                 and not exists (select 1 from campaign_levels l where l.chapter_id = ch.id and not _level_passed(p_user, l.id)) loop
        insert into award_idempotency_keys (user_id, source_event_id, award_type)
        values (p_user, 'campaign:' || v_c.id || ':chapter:' || d.chapter_id, 'badge:chapter_badge') on conflict do nothing;
        if _grant_badge(p_user, d.badge_slug, 'campaign_chapter:' || d.chapter_id, v_policy, p_at) then
          v_rewards := v_rewards || jsonb_build_object('award_type', 'chapter_badge', 'badge_slug', d.badge_slug);
        end if;
      end loop;

      if v_passed_levels >= v_levels then
        for d in select * from campaign_reward_definitions where policy_version_id = v_policy and campaign_id = v_c.id
                   and award_type in ('campaign_badge', 'campaign_xp', 'campaign_geopoints') loop
          if d.award_type = 'campaign_badge' then
            insert into award_idempotency_keys (user_id, source_event_id, award_type)
            values (p_user, 'campaign:' || v_c.id, 'badge:campaign_badge') on conflict do nothing;
            if _grant_badge(p_user, d.badge_slug, 'campaign_complete:' || v_c.id, v_policy, p_at) then
              v_rewards := v_rewards || jsonb_build_object('award_type', 'campaign_badge', 'badge_slug', d.badge_slug);
            end if;
          elsif d.award_type = 'campaign_xp' then
            -- Campaign award: one-time per campaign, outside the daily practice caps by policy.
            if _award_xp_at(p_user, d.amount, 'campaign_award', 'campaign:' || v_c.id, 'campaign completed: ' || v_c.title, p_at) > 0 then
              v_rewards := v_rewards || jsonb_build_object('award_type', 'campaign_xp', 'amount', d.amount);
            end if;
          else
            insert into award_idempotency_keys (user_id, source_event_id, award_type)
            values (p_user, 'campaign:' || v_c.id, 'gp:campaign_complete') on conflict do nothing;
            get diagnostics v_rows_ins = row_count;
            if v_rows_ins = 1 then
              insert into geopoints_ledger (user_id, amount, award_type, source_event_id, reason, created_at)
              values (p_user, d.amount, 'reward', 'campaign:' || v_c.id, 'campaign completed: ' || v_c.title, p_at);
              v_rewards := v_rewards || jsonb_build_object('award_type', 'campaign_geopoints', 'amount', d.amount);
            end if;
          end if;
        end loop;
      end if;
    end if;
    v_unlocked := _evaluate_campaign_unlocks(p_user, p_at);
  end if;

  v_result := jsonb_build_object('attempt_id', v_att.id, 'mode', case when v_att.is_sandbox then 'sandbox' else 'campaign' end,
    'level_number', v_l.level_number, 'correct_count', v_correct, 'total_count', v_total, 'passed', v_passed,
    'pass_threshold', v_l.pass_threshold, 'xp_awarded', v_xp, 'rewards', v_rewards, 'newly_unlocked_campaigns', v_unlocked,
    'next_level_id', case when v_passed and not v_att.is_sandbox then v_next end,
    'next_step', case when not v_passed then 'retry' when v_next is null and not v_att.is_sandbox then 'campaign_complete' else 'continue' end,
    'feedback', _feedback_json(v_rows));
  update user_campaign_level_attempts set status = 'submitted', submitted_at = p_at, correct_count = v_correct,
    total_count = v_total, passed = v_passed, result = v_result
  where id = v_att.id;
  return v_result;
end $$;

-- Client-facing wrappers.
create or replace function public.get_campaign_collection()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _get_campaign_collection(auth.uid(), now());
end $$;
create or replace function public.get_campaign_detail(p_slug text)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _get_campaign_detail(auth.uid(), p_slug, now());
end $$;
create or replace function public.set_active_campaign(p_slug text)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _set_active_campaign(auth.uid(), p_slug, now());
end $$;
create or replace function public.start_campaign_level(p_level uuid, p_client_attempt uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _start_campaign_level(auth.uid(), p_level, p_client_attempt, now());
end $$;
create or replace function public.submit_campaign_level(p_attempt uuid, p_answers jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'sign in required' using errcode = '42501'; end if;
  return _submit_campaign_level(auth.uid(), p_attempt, p_answers, now());
end $$;
