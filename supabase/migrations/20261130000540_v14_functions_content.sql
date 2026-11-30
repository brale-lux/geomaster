-- GeoMaster 1.4 / 0540: repeatable content linking, run after the question-bank import.
--   select public.apply_v14_question_links();
-- Links never change question IDs, wording, answers or editorial status. Draft questions stay draft.

create or replace function public.apply_v14_question_links()
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_campaign int; v_learning int;
begin
  -- Campaign level candidates from the content plan (link_status 'candidate' until an editor confirms).
  insert into campaign_level_questions (level_id, question_id, position, link_status)
  select l.id, q.id,
         coalesce((select max(position) from campaign_level_questions x where x.level_id = l.id), 0)
           + row_number() over (partition by l.id order by q.external_id),
         'candidate'
  from content_seed_question_links s
  join explorer_campaigns c on c.slug = s.campaign_slug
  join campaign_levels l on l.campaign_id = c.id and l.slug = s.level_slug
  join questions q on q.external_id = s.external_id
  where s.link_kind = 'campaign_level'
    and not exists (select 1 from campaign_level_questions x where x.level_id = l.id and x.question_id = q.id);
  get diagnostics v_campaign = row_count;

  -- Learning nodes: rule-based pool by category and tier difficulty band (first 20, stable hash order).
  -- Only nodes that have no links yet are filled, so reruns never reshuffle an existing pool.
  insert into learning_node_questions (node_id, question_id, position)
  select node_id, question_id, rn from (
    select n.id as node_id, q.id as question_id,
           row_number() over (partition by n.id order by md5(n.slug || q.external_id)) as rn
    from learning_nodes n
    join learning_tiers t on t.slug = n.tier_slug
    join questions q on (n.is_mixed or q.primary_category_slug = n.primary_category_slug)
                    and q.difficulty between t.min_difficulty and t.max_difficulty
                    and q.editorial_status in ('draft_unverified', 'needs_review', 'approved')
    where not exists (select 1 from learning_node_questions x where x.node_id = n.id)) s
  where rn <= 20;
  get diagnostics v_learning = row_count;

  return jsonb_build_object('campaign_links_added', v_campaign, 'learning_links_added', v_learning);
end $$;

revoke all on function public.apply_v14_question_links() from public, anon, authenticated;
grant execute on function public.apply_v14_question_links() to service_role;
