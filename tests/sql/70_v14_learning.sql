-- v1.4 Learning Mode: tiers, mixed categories, prerequisites, sandbox gating, pass/retry,
-- idempotent completion and v1.3 XP limits. Runs as the database owner (calls internal _functions).

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000d1', 'learner@example.test'),
  ('00000000-0000-0000-0000-0000000000d2', 'learner2@example.test')
on conflict do nothing;

create function pg_temp.answers(p_ids uuid[], p_correct boolean) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('question_id', k.question_id,
                   'selected_position', case when p_correct then k.correct_position else (k.correct_position + 1) % 4 end))
  from question_answer_keys k where k.question_id = any (p_ids)
$$;
create function pg_temp.node(p_slug text) returns uuid language sql as $$ select id from learning_nodes where slug = p_slug $$;

-- Structure.
do $$ begin
  assert (select string_agg(display_name, ',' order by position) from learning_tiers)
    = 'Beginner,Foundation,Intermediate,Advanced,Expert', 'five tiers in order';
  assert (select count(*) from learning_nodes) = 40, '40 nodes';
  assert (select count(*) from learning_nodes where is_mixed) = 5, 'one mixed lesson per tier';
  assert (select count(*) from learning_node_categories c join learning_nodes n on n.id = c.node_id where n.is_mixed) = 30,
    'mixed lessons carry six secondary categories';
  assert (select count(*) from learning_nodes where is_open_intro) = 8, 'all beginner lessons open';
  assert not exists (select 1 from learning_nodes n where n.tier_slug <> 'beginner'
                     and not exists (select 1 from learning_prerequisites p where p.node_id = n.id)), 'later tiers gated';
  assert (select count(*) from learning_node_questions) > 0, 'draft pool linked';
  assert not exists (select 1 from learning_nodes where editorial_status = 'approved'), 'curriculum stays draft';
  begin
    insert into learning_node_categories values (pg_temp.node('beginner_geography_nature'), 'geography_nature');
    raise exception 'secondary = primary accepted';
  exception when raise_exception then
    if sqlerrm = 'secondary = primary accepted' then raise; end if;
  end;
end $$;

-- Draft content: players are refused, testers get a labelled sandbox that records nothing permanent.
do $$ declare r jsonb; s jsonb; u uuid := '00000000-0000-0000-0000-0000000000d1';
              tst uuid := '00000000-0000-0000-0000-00000000000b'; begin
  r := _get_learning_map(u);
  assert (select n ->> 'status' from jsonb_array_elements(r -> 'tiers') t, jsonb_array_elements(t -> 'nodes') n
          where n ->> 'slug' = 'beginner_geography_nature') = 'available', 'beginner available';
  assert (select n ->> 'status' from jsonb_array_elements(r -> 'tiers') t, jsonb_array_elements(t -> 'nodes') n
          where n ->> 'slug' = 'foundation_geography_nature') = 'locked', 'foundation locked';
  assert (select n ->> 'content_mode' from jsonb_array_elements(r -> 'tiers') t, jsonb_array_elements(t -> 'nodes') n
          where n ->> 'slug' = 'beginner_geography_nature') = 'sandbox_only', 'drafts are sandbox only';
  begin
    perform _start_learning_node(u, pg_temp.node('beginner_geography_nature'), gen_random_uuid(), now());
    raise exception 'player played draft lesson';
  exception when sqlstate 'P0001' then null; end;

  s := _start_learning_node(tst, pg_temp.node('expert_history_civilizations'), gen_random_uuid(), now());
  assert s ->> 'mode' = 'sandbox' and s ->> 'sandbox_notice' is not null, 'tester sandbox (prereqs bypassed)';
  assert not (s::text ~ 'correct_position'), 'no answer key in payload';
  r := _submit_learning_node(tst, (s ->> 'session_id')::uuid,
         pg_temp.answers(array(select (x ->> 'question_id')::uuid from jsonb_array_elements(s -> 'questions') x), true), now());
  assert (r ->> 'xp_awarded')::int = 0 and r ->> 'mode' = 'sandbox', 'sandbox earns nothing';
  assert not exists (select 1 from user_learning_progress where user_id = tst), 'sandbox records no progress';
  assert not exists (select 1 from xp_ledger where user_id = tst), 'no XP for testers in sandbox';
  assert exists (select 1 from user_answers where user_id = tst and mode = 'sandbox'), 'sandbox answers logged as sandbox';
end $$;

-- Approved content (rolled back): prerequisites, pass/retry, idempotent completion, XP rules.
begin;
update questions set editorial_status = 'approved'
where id in (select question_id from learning_node_questions lq join learning_nodes n on n.id = lq.node_id
             where n.primary_category_slug = 'geography_nature' and not n.is_mixed);
update learning_nodes set editorial_status = 'approved' where primary_category_slug = 'geography_nature' and not is_mixed;

do $$ declare u uuid := '00000000-0000-0000-0000-0000000000d1'; s jsonb; r jsonb; ids uuid[];
              d1 timestamptz := '2026-12-01T10:00:00Z'; d2 timestamptz := '2026-12-02T10:00:00Z'; begin
  begin
    perform _start_learning_node(u, pg_temp.node('foundation_geography_nature'), gen_random_uuid(), d1);
    raise exception 'prerequisite bypassed';
  exception when insufficient_privilege then null; end;

  s := _start_learning_node(u, pg_temp.node('beginner_geography_nature'), '11111111-0000-0000-0000-000000000001', d1);
  assert s ->> 'mode' = 'learn' and jsonb_array_length(s -> 'questions') = 10, 'ten-question verified lesson';
  ids := array(select (x ->> 'question_id')::uuid from jsonb_array_elements(s -> 'questions') x);
  -- Resuming with the same client session id returns the same lesson (offline-safe).
  assert (_start_learning_node(u, pg_temp.node('beginner_geography_nature'), '11111111-0000-0000-0000-000000000001', d1)
          ->> 'session_id') = s ->> 'session_id', 'start is idempotent';

  -- Server-side validation of submissions.
  begin perform _submit_learning_node(u, (s ->> 'session_id')::uuid,
          jsonb_build_array(jsonb_build_object('question_id', gen_random_uuid(), 'selected_position', 0)), d1);
    raise exception 'foreign answer accepted';
  exception when sqlstate '22023' then null; end;

  -- Fail first: 0/10 -> retry, still in progress.
  r := _submit_learning_node(u, (s ->> 'session_id')::uuid, pg_temp.answers(ids, false), d1);
  assert not (r ->> 'passed')::boolean and r ->> 'next_step' = 'retry', 'fail -> retry';
  assert (r ->> 'xp_awarded')::int = 10 * 2 + 20, '+2 per genuine incorrect answer, +20 completed lesson';
  assert (select status from user_learning_progress where user_id = u and node_id = pg_temp.node('beginner_geography_nature'))
         = 'in_progress', 'not passed yet';

  -- Retry the same day with the same questions: question XP and lesson XP already used today.
  s := _start_learning_node(u, pg_temp.node('beginner_geography_nature'), '11111111-0000-0000-0000-000000000002', d1);
  ids := array(select (x ->> 'question_id')::uuid from jsonb_array_elements(s -> 'questions') x);
  r := _submit_learning_node(u, (s ->> 'session_id')::uuid, pg_temp.answers(ids, true), d1);
  assert (r ->> 'passed')::boolean, 'pass at 100%';
  assert (r -> 'newly_unlocked') @> '[{"slug": "foundation_geography_nature"}]', 'next tier unlocked';
  assert (r ->> 'lesson_xp')::int = 0, 'lesson XP once per lesson per UTC day';
  -- Offline replay of the same submission is a no-op.
  assert (_submit_learning_node(u, (s ->> 'session_id')::uuid, pg_temp.answers(ids, true), d1) ->> 'replayed')::boolean,
    'replay flagged';
  assert (select count(*) from user_answers where session_id = (s ->> 'session_id')::uuid) = 10, 'answers stored once';

  -- Next UTC day: lesson XP is available again (v1.3 limit), replays still cannot duplicate.
  s := _start_learning_node(u, pg_temp.node('beginner_geography_nature'), '11111111-0000-0000-0000-000000000003', d2);
  r := _submit_learning_node(u, (s ->> 'session_id')::uuid,
         pg_temp.answers(array(select (x ->> 'question_id')::uuid from jsonb_array_elements(s -> 'questions') x), true), d2);
  assert (r ->> 'lesson_xp')::int = 20, 'lesson XP again on a new UTC day';
  assert (select attempts from user_learning_progress where user_id = u and node_id = pg_temp.node('beginner_geography_nature')) = 3,
    'attempts counted';
  assert (select status from user_learning_progress where user_id = u and node_id = pg_temp.node('beginner_geography_nature'))
         = 'passed', 'passed stays passed';

  -- Foundation now startable.
  s := _start_learning_node(u, pg_temp.node('foundation_geography_nature'), gen_random_uuid(), d2);
  assert s ->> 'mode' = 'learn', 'prerequisite satisfied server-side';
  assert (select answered from subject_mastery where user_id = u and category_slug = 'geography_nature') = 30,
    'subject mastery counts verified answers only';
  assert exists (select 1 from review_schedule where user_id = u), 'spaced review queue fed';
end $$;

-- v1.3 caps: practice <= 300/day, non-competitive (practice + lessons) <= 400/day.
do $$ declare u uuid := '00000000-0000-0000-0000-0000000000d2'; total int := 0; q uuid;
              d timestamptz := '2026-12-05T08:00:00Z'; begin
  for q in select id from questions where editorial_status = 'approved' order by external_id limit 40 loop
    total := total + _award_practice_answer_xp(u, q, true, d);
  end loop;
  assert total = 300, 'practice cap 300, got ' || total;
  assert _award_practice_answer_xp(u, (select id from questions order by external_id limit 1), true, d + interval '1 day') = 10,
    'cap resets at the next UTC date';
end $$;

-- Ranked-eligible questions never reveal their key in practice feedback.
do $$ declare f jsonb; begin
  f := _feedback_json(jsonb_build_array(jsonb_build_object('question_id', gen_random_uuid(), 'ord', 1, 'selected', 1,
         'correct_position', 2, 'is_correct', false, 'explanation', 'x', 'ranked_eligible', true)));
  assert not (f -> 0 ? 'correct_position') and not (f -> 0 ? 'explanation'), 'ranked keys hidden';
end $$;
rollback;
