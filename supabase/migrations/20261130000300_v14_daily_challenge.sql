-- GeoMaster 1.4 / 0300: Daily World Challenge (v1.4 §3).
-- Reuses daily_challenges, daily_challenge_questions and competition_attempts (mode = 'daily').
-- Adds only streaks and a read-only attempts view. XP: the v1.3 +30 / +20 rule, no second mechanism.

create table if not exists public.daily_streaks (
  user_id              uuid primary key references public.profiles (id) on delete cascade,
  current_streak       integer not null default 0 check (current_streak >= 0),
  longest_streak       integer not null default 0 check (longest_streak >= current_streak),
  last_completed_date  date,
  total_completed      integer not null default 0 check (total_completed >= 0),
  updated_at           timestamptz not null default now()
);

-- Name from the v1.4 inventory, as a view over the existing attempts table (no duplicate storage).
create or replace view public.daily_challenge_attempts with (security_invoker = true) as
  select a.id, a.user_id, a.daily_challenge_id, d.challenge_date, d.content_mode, a.status,
         a.started_at, a.submitted_at, a.score, a.correct_count, a.is_sandbox
  from public.competition_attempts a
  join public.daily_challenges d on d.id = a.daily_challenge_id
  where a.mode = 'daily';
