-- GeoMaster 1.4 / 0200: structured Learning Mode (v1.4 §2).
-- Tracks -> tiers (Beginner..Expert, admin configurable) -> lesson nodes with prerequisites.
-- Each node has exactly one primary category and zero or more secondary categories.
-- Attempts reuse user_learning_sessions; XP reuses xp_ledger; answers reuse user_answers.

create table if not exists public.learning_tracks (
  id           uuid primary key default gen_random_uuid(),
  slug         text not null unique check (slug ~ '^[a-z0-9_]{2,60}$'),
  title        text not null,
  description  text,
  is_default   boolean not null default false,
  sort_order   smallint not null default 100,
  created_at   timestamptz not null default now()
);
create unique index if not exists learning_tracks_one_default on public.learning_tracks (is_default) where is_default;

create table if not exists public.learning_tiers (
  slug             text primary key check (slug ~ '^[a-z_]{3,30}$'),
  position         smallint not null unique check (position between 1 and 20),
  -- Labels are admin-editable; slugs are stable.
  display_name     text not null,
  description      text,
  min_difficulty   smallint not null check (min_difficulty between 1 and 5),
  max_difficulty   smallint not null check (max_difficulty between 1 and 5),
  check (min_difficulty <= max_difficulty)
);

create table if not exists public.learning_nodes (
  id                    uuid primary key default gen_random_uuid(),
  slug                  text not null unique check (slug ~ '^[a-z0-9_]{2,80}$'),
  track_id              uuid not null references public.learning_tracks (id),
  tier_slug             text not null references public.learning_tiers (slug) on update cascade,
  primary_category_slug text not null references public.subject_categories (slug) on update cascade,
  is_mixed              boolean not null default false,
  title                 text not null,
  summary               text,
  learning_objectives   text[] not null default '{}',
  sort_order            integer not null default 100,
  question_count        smallint not null default 10 check (question_count between 5 and 15),
  pass_threshold        numeric(4, 3) not null default 0.700 check (pass_threshold > 0 and pass_threshold <= 1),
  -- Open introductory lessons need no prerequisites. Never gated by payment.
  is_open_intro         boolean not null default false,
  -- Optional link to a v1.2 lesson row so older lesson content is reused, not duplicated.
  lesson_id             uuid unique references public.lessons (id),
  editorial_status      text not null default 'draft_unverified'
                          check (editorial_status in ('draft_unverified', 'needs_review', 'approved', 'retired')),
  created_at            timestamptz not null default now(),
  unique (track_id, tier_slug, sort_order)
);
create index if not exists learning_nodes_tier_idx on public.learning_nodes (track_id, tier_slug, sort_order);

-- Secondary categories (zero or more); never the same as the primary.
create table if not exists public.learning_node_categories (
  node_id        uuid not null references public.learning_nodes (id) on delete cascade,
  category_slug  text not null references public.subject_categories (slug) on update cascade,
  primary key (node_id, category_slug)
);
create or replace function public.tg_learning_node_secondary_not_primary()
returns trigger language plpgsql as $$
begin
  if exists (select 1 from public.learning_nodes n where n.id = new.node_id
             and n.primary_category_slug = new.category_slug) then
    raise exception 'secondary category equals primary category';
  end if;
  return new;
end $$;
drop trigger if exists learning_node_secondary_not_primary on public.learning_node_categories;
create trigger learning_node_secondary_not_primary before insert or update on public.learning_node_categories
  for each row execute function public.tg_learning_node_secondary_not_primary();

-- Candidate question pool for a node (a session draws question_count from it).
create table if not exists public.learning_node_questions (
  node_id      uuid not null references public.learning_nodes (id) on delete cascade,
  question_id  uuid not null references public.questions (id),
  position     smallint not null,
  primary key (node_id, question_id),
  unique (node_id, position)
);
create index if not exists learning_node_questions_q_idx on public.learning_node_questions (question_id);

-- Prerequisites: all rows with the same requirement_group are required together (AND);
-- the node unlocks when ANY group is satisfied (OR). A node with no rows is unlocked.
create table if not exists public.learning_prerequisites (
  node_id            uuid not null references public.learning_nodes (id) on delete cascade,
  requirement_group  smallint not null default 1 check (requirement_group >= 1),
  requires_node_id   uuid not null references public.learning_nodes (id) on delete cascade,
  primary key (node_id, requirement_group, requires_node_id),
  check (node_id <> requires_node_id)
);

create table if not exists public.user_learning_progress (
  user_id           uuid not null references public.profiles (id) on delete cascade,
  node_id           uuid not null references public.learning_nodes (id) on delete cascade,
  status            text not null default 'in_progress' check (status in ('in_progress', 'passed')),
  attempts          integer not null default 0 check (attempts >= 0),
  best_score        numeric(4, 3) not null default 0 check (best_score between 0 and 1),
  last_score        numeric(4, 3) check (last_score between 0 and 1),
  first_passed_at   timestamptz,
  last_attempt_at   timestamptz,
  policy_version_id uuid references public.game_policy_versions (id),
  primary key (user_id, node_id)
);

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'user_learning_sessions_learning_node_fkey') then
    alter table public.user_learning_sessions add constraint user_learning_sessions_learning_node_fkey
      foreign key (learning_node_id) references public.learning_nodes (id);
  end if;
end $$;
