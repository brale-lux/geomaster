-- GeoMaster 1.4 / 0700: v1.4 policy versions and the starter learning curriculum (idempotent upserts).
-- Policies are data, versioned and admin-adjustable; a change is a new version, never retroactive.

insert into public.game_policy_versions (policy_key, version, is_active, effective_from, source, config) values
  ('learning', 1, true, '2026-11-30T00:00:00Z', 'GeoMaster spec v1.4 §2', jsonb_build_object(
     'default_question_count', 10, 'min_question_count', 5, 'max_question_count', 15,
     'default_pass_threshold', 0.70, 'open_intro_tier', 'beginner',
     'xp_rules', 'v1.3 xp_awards: +10/+2 per first answer per question per UTC day, +20 per completed lesson per UTC day, caps 300/400',
     'unlock_basis', 'prerequisites only; never payment')),
  ('daily_challenge', 1, true, '2026-11-30T00:00:00Z', 'GeoMaster spec v1.4 §3 + v1.3 A1/A2', jsonb_build_object(
     'question_count', 10, 'timezone', 'UTC', 'freshness_days', 30, 'submission_grace_seconds', 300,
     'attempts_per_day', 1, 'production_content', 'approved and ranked_eligible only',
     'xp_rules', 'v1.3 xp_awards daily_complete +30, daily_perfect +20, cap 50/day',
     'missed_day', 'streak resets to 0 after a UTC date with no completed challenge',
     'late_play', 'attempt must start before 00:00 UTC and be submitted within the grace period')),
  ('campaign_unlocks', 1, true, '2026-11-30T00:00:00Z', 'GeoMaster spec v1.4 §4', jsonb_build_object(
     'starters', jsonb_build_array('marco_polo', 'christopher_columbus', 'ibn_battuta'),
     'rule', 'completing ANY one starter unlocks Zheng He and Magellan; further explorers by explicit rules')),
  ('campaign_rewards', 1, true, '2026-11-30T00:00:00Z', 'GeoMaster spec v1.4 §4.2', jsonb_build_object(
     'enabled', true, 'chapter_badge', true, 'campaign_badge', true,
     'campaign_xp', 100, 'campaign_geopoints', 50, 'counts_toward_daily_caps', false,
     'cap_resolution', 'Bonus XP is a one-time campaign_award per (user, campaign), outside the daily practice/non-competitive caps; per-answer XP inside levels stays within those caps. Only approved, confirmed content is reward-bearing.',
     'owner_signoff', 'pending'))
on conflict (policy_key, version) do nothing;

insert into public.learning_tracks (slug, title, description, is_default, sort_order) values
  ('world_curriculum', 'World Curriculum', 'Beginner-to-expert lessons across the seven GeoMaster categories.', true, 1)
on conflict (slug) do nothing;

-- Five tiers (labels admin-editable). Difficulty bands match the 1–5 question difficulty scale.
insert into public.learning_tiers (slug, position, display_name, description, min_difficulty, max_difficulty) values
  ('beginner', 1, 'Beginner', 'First steps: well-known places, flags and facts.', 1, 2),
  ('foundation', 2, 'Foundation', 'Core knowledge in every category.', 2, 2),
  ('intermediate', 3, 'Intermediate', 'Broader coverage and trickier distractors.', 2, 3),
  ('advanced', 4, 'Advanced', 'Detailed knowledge and connections between topics.', 3, 4),
  ('expert', 5, 'Expert', 'The hardest questions in the bank.', 4, 5)
on conflict (slug) do nothing;

-- 5 tiers x (7 single-category lessons + 1 mixed lesson) = 40 nodes.
insert into public.learning_nodes (slug, track_id, tier_slug, primary_category_slug, is_mixed, title, summary,
                                   learning_objectives, sort_order, is_open_intro)
select t.slug || '_' || c.slug, tr.id, t.slug, c.slug, false, c.display_name || ': ' || t.display_name,
       t.description, array['Answer ' || lower(t.display_name) || '-level questions on ' || c.display_name,
                            'Review explanations for every missed question'],
       c.sort_order, t.position = 1
from public.learning_tiers t cross join public.subject_categories c
join public.learning_tracks tr on tr.slug = 'world_curriculum'
on conflict (slug) do nothing;

insert into public.learning_nodes (slug, track_id, tier_slug, primary_category_slug, is_mixed, title, summary,
                                   learning_objectives, sort_order, is_open_intro)
select t.slug || '_world_mix', tr.id, t.slug, 'connected_world', true, 'World Mix: ' || t.display_name,
       'A mixed lesson drawing on all seven categories.',
       array['Connect knowledge across categories', 'Apply ' || lower(t.display_name) || '-level knowledge in mixed contexts'],
       8, t.position = 1
from public.learning_tiers t join public.learning_tracks tr on tr.slug = 'world_curriculum'
on conflict (slug) do nothing;

-- Mixed nodes: primary connected_world for reporting, the other six as secondary categories.
insert into public.learning_node_categories (node_id, category_slug)
select n.id, c.slug from public.learning_nodes n cross join public.subject_categories c
where n.is_mixed and c.slug <> n.primary_category_slug
on conflict do nothing;

-- Prerequisites: each node requires the same-category (or mixed) node of the previous tier.
insert into public.learning_prerequisites (node_id, requirement_group, requires_node_id)
select n.id, 1, p.id
from public.learning_nodes n
join public.learning_tiers t on t.slug = n.tier_slug
join public.learning_tiers pt on pt.position = t.position - 1
join public.learning_nodes p on p.tier_slug = pt.slug and p.is_mixed = n.is_mixed
                             and p.primary_category_slug = n.primary_category_slug and p.track_id = n.track_id
on conflict do nothing;
