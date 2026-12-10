-- Disposable baseline shaped like the live database the migration preflight expects.
-- Not for production. Creates roles, a stand-in auth schema, and stub functions
-- that production_release_migration.sql replaces or leaves in place.

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

do $roles$
begin
	if not exists (select 1 from pg_roles where rolname = 'anon') then
		create role anon nologin;
	end if;
	if not exists (select 1 from pg_roles where rolname = 'authenticated') then
		create role authenticated nologin;
	end if;
	-- Local stand-in only. Hosted Supabase already has service_role and
	-- BYPASSRLS. This file is not applied to a hosted project, and the
	-- migration does not create or alter that role.
	if not exists (select 1 from pg_roles where rolname = 'service_role') then
		create role service_role nologin bypassrls;
	end if;
end
$roles$;

grant usage on schema public to anon, authenticated, service_role;

create schema if not exists auth;

create table if not exists auth.users (
	id uuid primary key
);

create or replace function auth.uid()
returns uuid
language sql
stable
as $$
	select nullif(current_setting('reefrun.uid', true), '')::uuid;
$$;

create table public.profiles (
	id uuid primary key references auth.users (id) on delete cascade,
	display_name text not null default 'YOU',
	created_at timestamptz not null default now()
);

create table public.daily_challenges (
	challenge_id text primary key,
	challenge_date date not null,
	course_seed bigint not null,
	course_version integer not null,
	physics_version integer not null,
	created_at timestamptz not null default now()
);

create table public.daily_attempts (
	id uuid primary key default gen_random_uuid(),
	player_id uuid not null references public.profiles (id) on delete cascade,
	challenge_id text not null references public.daily_challenges (challenge_id),
	idempotency_key uuid not null,
	score integer,
	finalized_at timestamptz,
	started_at timestamptz,
	claimed_at timestamptz not null default now(),
	constraint daily_attempts_player_challenge_key unique (player_id, challenge_id, idempotency_key)
);

create table public.leaderboard_scores (
	id uuid primary key default gen_random_uuid(),
	player_id uuid not null references public.profiles (id) on delete cascade,
	display_name text not null,
	score integer not null check (score >= 0),
	period text not null check (period in ('daily', 'weekly', 'monthly')),
	period_key text not null,
	challenge_id text,
	created_at timestamptz not null default now()
);

create unique index leaderboard_scores_player_period
	on public.leaderboard_scores (player_id, period, period_key);

create unique index leaderboard_scores_daily_period
	on public.leaderboard_scores (player_id, period, period_key)
	where challenge_id is not null;

create unique index leaderboard_scores_unlimited_period
	on public.leaderboard_scores (player_id, period, period_key)
	where challenge_id is null;

create table public.daily_mission_run_log (
	player_id uuid not null references public.profiles (id) on delete cascade,
	run_id text not null,
	pipes integer not null check (pipes between 0 and 20000),
	primary key (player_id, run_id)
);

create or replace function public.reefrun_daily_seed(p_date text, p_course_version integer)
returns bigint
language plpgsql
immutable
set search_path = ''
as $$
declare
	payload text := 'reefrun.daily.v1|' || p_date || '|cv' || p_course_version::text;
	raw bytea := pg_catalog.convert_to(payload, 'UTF8');
	h bigint := 2166136261;
	i integer;
	b integer;
begin
	for i in 0..pg_catalog.octet_length(raw) - 1 loop
		b := pg_catalog.get_byte(raw, i);
		h := (h # b) & 4294967295;
		h := (h * 16777619) & 4294967295;
	end loop;
	h := h & 2147483647;
	if h = 0 then
		h := 1;
	end if;
	return h;
end;
$$;

create or replace function public.reefrun_publish_today()
returns table (
	challenge_id text,
	challenge_date date,
	course_seed bigint,
	course_version integer,
	physics_version integer,
	as_of timestamptz,
	as_of_unix bigint,
	resets_at timestamptz,
	resets_unix bigint
)
language sql
as $$
	select null::text, null::date, null::bigint, null::integer, null::integer,
		null::timestamptz, null::bigint, null::timestamptz, null::bigint
	where false;
$$;

create or replace function public.claim_daily_attempt(p_idempotency_key uuid)
returns void
language sql
as $$ select null::void $$;

create or replace function public.start_daily_attempt(p_attempt_id uuid)
returns void
language sql
as $$ select null::void $$;

create or replace function public.get_daily_attempt_status(p_idempotency_key uuid default null)
returns void
language sql
as $$ select null::void $$;

create or replace function public.finalize_daily_attempt(
	p_attempt_id uuid,
	p_score integer,
	p_display_name text
)
returns table (
	attempt_id uuid,
	score integer,
	accepted boolean,
	duplicate boolean,
	best_score integer
)
language sql
as $$
	select null::uuid, null::integer, null::boolean, null::boolean, null::integer
	where false;
$$;

create or replace function public.submit_leaderboard_score(p_score integer, p_display_name text)
returns void
language sql
as $$ select null::void $$;

-- Left in place by the migration. The sentinel proves the body was not replaced.
create or replace function public.record_unlimited_mission_run(
	p_run_id text,
	p_pipes integer,
	p_seconds integer,
	p_coins integer,
	p_dives_entered integer,
	p_dives_completed integer,
	p_dive_seconds integer,
	p_lane_changes integer,
	p_lanes_left integer,
	p_lanes_right integer,
	p_obstacles integer,
	p_mines integer
)
returns text
language plpgsql
security definer
set search_path = public
as $$
begin
	-- reefrun-isolated-mission-sentinel
	insert into public.daily_mission_run_log (player_id, run_id, pipes)
	values (auth.uid(), p_run_id, p_pipes);
	return 'sentinel';
end;
$$;
