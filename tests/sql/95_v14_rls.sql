-- v1.4 RLS and privileges: players read catalogues and their own progress; every write and every
-- internal helper is server-only; draft question links and answer keys stay hidden.

set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
do $$ declare r jsonb; begin
  assert (select count(*) from explorer_campaigns) = 7, 'campaign catalogue readable';
  assert (select count(*) from campaign_levels) = 69, 'level slots previewable';
  assert (select count(*) from learning_nodes) = 40, 'curriculum readable';
  assert (select count(*) from campaign_level_questions) = 0, 'draft question links hidden from players';
  assert (select count(*) from learning_node_questions) = 0, 'draft lesson pools hidden from players';
  r := get_campaign_collection();
  assert jsonb_array_length(r -> 'campaigns') = 7, 'RPC works for players';
  assert (select count(*) from user_campaign_unlocks) = 3, 'own unlocks only';
  assert (get_daily_status() ->> 'available') = 'false', 'daily status RPC';
  assert jsonb_array_length(get_learning_map() -> 'tiers') = 5, 'learning map RPC';
  begin insert into user_campaign_unlocks (user_id, campaign_id, unlock_source)
        select auth.uid(), id, 'cheat' from explorer_campaigns where slug = 'james_cook';
    raise exception 'client unlocked a campaign';
  exception when insufficient_privilege then null; end;
  begin update user_campaign_progress set status = 'completed'; raise exception 'progress write';
  exception when insufficient_privilege then null; end;
  begin insert into daily_streaks (user_id, current_streak, longest_streak) values (auth.uid(), 99, 99);
    raise exception 'streak write';
  exception when insufficient_privilege then null; end;
  begin perform _start_campaign_level(auth.uid(), gen_random_uuid(), gen_random_uuid(), now()); raise exception 'internal called';
  exception when insufficient_privilege then null; end;
  begin perform _award_xp_at(auth.uid(), 100, 'campaign_award', 'cheat-campaign', 'x', now()); raise exception 'xp helper';
  exception when insufficient_privilege then null; end;
  begin perform _submit_daily_challenge(auth.uid(), gen_random_uuid(), '[]', '2000-01-01'); raise exception 'clock chosen';
  exception when insufficient_privilege then null; end;
  begin perform apply_v14_question_links(); raise exception 'linker called';
  exception when insufficient_privilege then null; end;
  begin perform * from content_seed_question_links; raise exception 'staging readable';
  exception when insufficient_privilege then null; end;
  begin perform public_player_name(auth.uid()); raise exception 'name helper exposed';
  exception when insufficient_privilege then null; end;
  begin perform set_active_campaign('james_cook'); raise exception 'locked selection';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- Testers see draft links (for sandbox QA) but still never the answer-key table.
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false);
do $$ begin
  assert (select count(*) from campaign_level_questions) = 10, 'tester sees draft campaign links';
  begin perform * from question_answer_keys; raise exception 'keys readable';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- Anonymous visitors: catalogue preview only, no RPCs.
set role anon;
select set_config('request.jwt.claim.sub', '', false);
do $$ begin
  assert (select count(*) from explorer_campaigns) = 7, 'anon preview of catalogue';
  begin perform get_campaign_collection(); raise exception 'anon RPC';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
