-- ReefRun production release migration.
-- Apply this file once, in the Supabase SQL editor, as the database owner.
-- Do not run approve_layout_cutover.sql in the same step.
-- Do not deploy the delete-account Edge Function until this file has committed.
--
-- This file is transactional. It does not install pg_cron or pg_net.
-- It does not delete player rows, historical challenges, or historical attempts.
-- Today's published challenge id stays daily:YYYY-MM-DD:cv1:pv1 until an
-- operator sets a future Eastern cutover date in a separate approved statement.
-- A layout 5 claim does not insert on that unversioned board. Old one-argument
-- clients still play it. The two layouts do not share the public Daily board.
--
-- Rollback of replaced function bodies is the pre-migration backup.
-- See production_release_rollback.sql for the index-only reversal.

begin;

-- ---------------------------------------------------------------------------
-- Preflight. Any failed assertion aborts the transaction.
-- ---------------------------------------------------------------------------

do $preflight$
declare
	v_daily_index text;
	v_ghost oid;
begin
	if to_regclass('public.daily_challenges') is null
		or to_regclass('public.daily_attempts') is null
		or to_regclass('public.leaderboard_scores') is null
		or to_regclass('public.profiles') is null then
		raise exception 'preflight: required public tables are missing';
	end if;

	if not exists (
		select 1
		from pg_constraint
		where conrelid = 'public.profiles'::regclass
			and contype = 'f'
			and confdeltype = 'c'
			and pg_get_constraintdef(oid) ilike '%auth.users%'
	) then
		raise exception 'preflight: profiles must reference auth.users on delete cascade';
	end if;

	if not exists (
		select 1
		from pg_constraint
		where conrelid = 'public.daily_attempts'::regclass
			and contype = 'u'
			and pg_get_constraintdef(oid) ilike '%player_id%'
			and pg_get_constraintdef(oid) ilike '%challenge_id%'
			and pg_get_constraintdef(oid) ilike '%idempotency_key%'
	) then
		raise exception 'preflight: daily_attempts must be unique on (player_id, challenge_id, idempotency_key)';
	end if;

	select indexdef
	into v_daily_index
	from pg_indexes
	where schemaname = 'public'
		and indexname = 'leaderboard_scores_daily_period';

	if v_daily_index is null then
		if not exists (
			select 1
			from pg_indexes
			where schemaname = 'public'
				and indexname = 'leaderboard_scores_daily_challenge'
		) then
			raise exception 'preflight: daily leaderboard uniqueness index is missing';
		end if;
	elsif v_daily_index not ilike '%(player_id, period, period_key)%'
		or v_daily_index not ilike '%challenge_id is not null%'
		or v_daily_index ilike '%(player_id, period, period_key, challenge_id)%' then
		raise exception 'preflight: leaderboard_scores_daily_period is not the live (player_id, period, period_key) partial index';
	end if;

	if to_regclass('public.leaderboard_scores_unlimited_period') is null then
		raise exception 'preflight: leaderboard_scores_unlimited_period is missing';
	end if;

	v_ghost := to_regclass('public.ghost_runs');
	if v_ghost is not null and not exists (
		select 1
		from information_schema.columns
		where table_schema = 'public'
			and table_name = 'ghost_runs'
			and column_name = 'client_run_id'
	) then
		raise exception 'preflight: a ghost_runs relation exists without client_run_id; do not overwrite it';
	end if;

	if to_regprocedure('public.reefrun_daily_seed(text, integer)') is null then
		raise exception 'preflight: reefrun_daily_seed(text, integer) is missing';
	end if;
	if to_regprocedure('public.reefrun_publish_today()') is null then
		raise exception 'preflight: reefrun_publish_today() is missing';
	end if;
	if to_regprocedure('public.claim_daily_attempt(uuid)') is null then
		raise exception 'preflight: claim_daily_attempt(uuid) is missing';
	end if;
	if to_regprocedure('public.finalize_daily_attempt(uuid, integer, text)') is null then
		raise exception 'preflight: finalize_daily_attempt(uuid, integer, text) is missing';
	end if;
	if to_regprocedure('public.record_unlimited_mission_run(text, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer)') is null then
		raise exception 'preflight: the twelve-argument mission recorder is missing';
	end if;
	if to_regclass('public.daily_mission_run_log') is null then
		raise exception 'preflight: daily_mission_run_log is missing';
	end if;

	if not exists (select 1 from pg_roles where rolname = 'authenticated')
		or not exists (select 1 from pg_roles where rolname = 'anon') then
		raise exception 'preflight: anon or authenticated role is missing';
	end if;

	if to_regprocedure('extensions.digest(bytea, text)') is null
		and to_regprocedure('public.digest(bytea, text)') is null then
		raise exception 'preflight: pgcrypto digest is required and was not created by this migration';
	end if;
end
$preflight$;

-- ---------------------------------------------------------------------------
-- Cutover configuration. The date stays null until the separate approval file.
-- ---------------------------------------------------------------------------

create table if not exists public.reefrun_release_config (
	id integer primary key,
	layout_cutover_date date,
	layout_version integer not null default 5,
	course_version integer not null default 1,
	physics_version integer not null default 1,
	approved_at timestamptz,
	constraint reefrun_release_config_singleton check (id = 1),
	constraint reefrun_release_config_versions check (
		layout_version = 5 and course_version = 1 and physics_version = 1
	)
);

insert into public.reefrun_release_config (id)
values (1)
on conflict (id) do nothing;

alter table public.reefrun_release_config enable row level security;
revoke all on table public.reefrun_release_config from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Helpers. Ordinary clients cannot execute these.
-- ---------------------------------------------------------------------------

create or replace function public.reefrun_require_user()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
	uid uuid := auth.uid();
begin
	if uid is null or not exists (select 1 from auth.users as u where u.id = uid) then
		raise exception 'not authenticated';
	end if;
	return uid;
end;
$fn$;

create or replace function public.reefrun_sha256_hex(p_text text)
returns text
language plpgsql
immutable
set search_path = ''
as $fn$
begin
	-- Supabase installs pgcrypto in extensions. A stock database installs it
	-- in public. The preflight accepts either; the call must follow.
	if to_regprocedure('extensions.digest(bytea, text)') is not null then
		return encode(extensions.digest(convert_to(coalesce(p_text, ''), 'utf8'), 'sha256'), 'hex');
	end if;
	return encode(public.digest(convert_to(coalesce(p_text, ''), 'utf8'), 'sha256'), 'hex');
end;
$fn$;

create or replace function public.reefrun_eastern_date()
returns date
language sql
stable
set search_path = ''
as $fn$
	select (pg_catalog.timezone('America/New_York', pg_catalog.now()))::date;
$fn$;

create or replace function public.reefrun_layout_cutover_active(p_day date)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
	select exists (
		select 1
		from public.reefrun_release_config as cfg
		where cfg.id = 1
			and cfg.layout_cutover_date is not null
			and p_day >= cfg.layout_cutover_date
	);
$fn$;

create or replace function public.reefrun_challenge_id_for(p_day date)
returns text
language sql
stable
security definer
set search_path = ''
as $fn$
	select 'daily:' || pg_catalog.to_char(p_day, 'YYYY-MM-DD') || ':cv1:pv1'
		|| case
			when public.reefrun_layout_cutover_active(p_day) then ':lv5'
			else ''
		end;
$fn$;

create or replace function public.reefrun_reject_deleted_account()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
	if auth.uid() is not null and not exists (
		select 1 from auth.users as u where u.id = auth.uid()
	) then
		raise exception 'account deleted';
	end if;
	if tg_op = 'DELETE' then
		return old;
	end if;
	return new;
end;
$fn$;

-- player_id follows profiles, and profiles follows auth.users.
-- deleteUser therefore removes these rows with the account.
create table if not exists public.reefrun_write_log (
	id bigint generated always as identity primary key,
	player_id uuid not null references public.profiles (id) on delete cascade,
	action text not null,
	created_at timestamptz not null default pg_catalog.now()
);

create index if not exists reefrun_write_log_player_action
	on public.reefrun_write_log (player_id, action, created_at desc);

do $write_log_fk$
begin
	if not exists (
		select 1
		from pg_constraint
		where conrelid = 'public.reefrun_write_log'::regclass
			and contype = 'f'
			and confrelid = 'public.profiles'::regclass
			and confdeltype = 'c'
	) then
		alter table public.reefrun_write_log
			add constraint reefrun_write_log_player_fkey
			foreign key (player_id) references public.profiles (id) on delete cascade;
	end if;
end
$write_log_fk$;

alter table public.reefrun_write_log enable row level security;
revoke all on table public.reefrun_write_log from public, anon, authenticated;

create or replace function public.reefrun_rate_allow(
	p_player uuid,
	p_action text,
	p_limit integer,
	p_window interval
) returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
	v_count integer := 0;
begin
	-- Held until the caller commits, so two requests for the same player and
	-- action cannot both observe a count below the limit.
	perform pg_catalog.pg_advisory_xact_lock(
		pg_catalog.hashtext('reefrun-rate'),
		pg_catalog.hashtext(p_player::text || ':' || coalesce(p_action, ''))
	);
	delete from public.reefrun_write_log
	where player_id = p_player
		and created_at < pg_catalog.now() - interval '2 days';
	select count(*)
	into v_count
	from public.reefrun_write_log
	where player_id = p_player
		and action = p_action
		and created_at > pg_catalog.now() - p_window;
	if v_count >= p_limit then
		return false;
	end if;
	-- Score and ghost requests reach this log before those functions create
	-- a profile. This is the same minimal insert they use. An existing
	-- profile, including its coins and referral fields, is left as it is.
	insert into public.profiles (id, display_name)
	values (p_player, 'YOU')
	on conflict (id) do nothing;
	insert into public.reefrun_write_log (player_id, action)
	values (p_player, p_action);
	return true;
end;
$fn$;

revoke all on function public.reefrun_require_user() from public, anon, authenticated;
revoke all on function public.reefrun_sha256_hex(text) from public, anon, authenticated;
revoke all on function public.reefrun_eastern_date() from public, anon, authenticated;
revoke all on function public.reefrun_layout_cutover_active(date) from public, anon, authenticated;
revoke all on function public.reefrun_challenge_id_for(date) from public, anon, authenticated;
revoke all on function public.reefrun_reject_deleted_account() from public, anon, authenticated;
revoke all on function public.reefrun_rate_allow(uuid, text, integer, interval) from public, anon, authenticated;

-- Explicit approval only. Authenticated clients cannot call this.
create or replace function public.reefrun_approve_layout_cutover(p_date date)
returns date
language plpgsql
security definer
set search_path = ''
as $fn$
declare
	v_today date := public.reefrun_eastern_date();
begin
	if p_date is null or p_date <= v_today then
		raise exception 'cutover date must be a future America/New_York date';
	end if;
	update public.reefrun_release_config
	set layout_cutover_date = p_date,
		approved_at = pg_catalog.now()
	where id = 1;
	if not found then
		raise exception 'release config is missing';
	end if;
	return p_date;
end;
$fn$;

revoke all on function public.reefrun_approve_layout_cutover(date) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Publisher. On demand. Eastern date. Does not rewrite an existing row.
-- ---------------------------------------------------------------------------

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
language plpgsql
security definer
set search_path = ''
as $fn$
declare
	v_cv integer := 1;
	v_pv integer := 1;
	v_day date := public.reefrun_eastern_date();
	v_date text;
	v_id text;
	v_seed bigint;
	v_resets timestamptz;
begin
	v_date := pg_catalog.to_char(v_day, 'YYYY-MM-DD');
	v_id := public.reefrun_challenge_id_for(v_day);
	v_seed := public.reefrun_daily_seed(v_date, v_cv);
	v_resets := (v_day + 1)::timestamp at time zone 'America/New_York';
	insert into public.daily_challenges as c (
		challenge_id, challenge_date, course_seed, course_version, physics_version
	) values (v_id, v_day, v_seed, v_cv, v_pv)
	on conflict on constraint daily_challenges_pkey do nothing;
	return query
	select
		c.challenge_id,
		c.challenge_date,
		c.course_seed,
		c.course_version,
		c.physics_version,
		pg_catalog.now(),
		extract(epoch from pg_catalog.now())::bigint,
		v_resets,
		extract(epoch from v_resets)::bigint
	from public.daily_challenges as c
	where c.challenge_id = v_id;
end;
$fn$;

revoke all on function public.reefrun_publish_today() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Daily leaderboard identity. Historical rows stay. Unlimited index stays.
-- ---------------------------------------------------------------------------

create unique index if not exists leaderboard_scores_daily_challenge
	on public.leaderboard_scores (player_id, period, period_key, challenge_id)
	where challenge_id is not null;

drop index if exists public.leaderboard_scores_daily_period;

-- A leftover non-partial unique index on the same three columns would still
-- collapse two daily challenge ids. The partial unlimited index is kept.
do $drop_full_daily_unique$
declare
	v_index record;
begin
	for v_index in
		select n.nspname, c.relname, pg_get_indexdef(i.indexrelid) as indexdef
		from pg_index as i
		join pg_class as c on c.oid = i.indexrelid
		join pg_namespace as n on n.oid = c.relnamespace
		join pg_class as t on t.oid = i.indrelid
		where n.nspname = 'public'
			and t.relname = 'leaderboard_scores'
			and i.indisunique
			and c.relname not in (
				'leaderboard_scores_daily_challenge',
				'leaderboard_scores_unlimited_period'
			)
			and pg_get_indexdef(i.indexrelid) ilike '%(player_id, period, period_key)%'
			and pg_get_indexdef(i.indexrelid) not ilike '%where%'
	loop
		execute format('drop index %I.%I', v_index.nspname, v_index.relname);
	end loop;
end
$drop_full_daily_unique$;

-- ---------------------------------------------------------------------------
-- Daily lives, counted across challenge ids that share an Eastern date.
-- ---------------------------------------------------------------------------

drop function if exists public.claim_daily_attempt(uuid, integer, boolean);
drop function if exists public.claim_daily_attempt(uuid, integer);
drop function if exists public.claim_daily_attempt(uuid);
drop function if exists public.start_daily_attempt(uuid);
drop function if exists public.get_daily_attempt_status(uuid);

create function public.claim_daily_attempt(
	p_idempotency_key uuid,
	p_layout_version integer,
	p_legacy boolean default false
)
returns table (
	attempt_id uuid,
	challenge_id text,
	challenge_date date,
	course_seed bigint,
	course_version integer,
	physics_version integer,
	as_of timestamptz,
	as_of_unix bigint,
	resets_at timestamptz,
	resets_unix bigint,
	claimed boolean,
	already_used boolean,
	idempotent_replay boolean,
	finalized boolean,
	attempts_used integer,
	attempts_remaining integer,
	best_score integer,
	compatible boolean,
	reason text
)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
	uid uuid;
	v_challenge_id text;
	v_day date;
	v_new_id uuid;
	v_existing_id uuid;
	v_finalized boolean := false;
	v_started boolean := false;
	v_owned boolean := false;
	v_replay boolean := false;
	v_compatible boolean := true;
	v_used integer := 0;
	v_rows integer := 0;
	v_pending uuid;
	v_best integer := 0;
	v_reason text := 'ok';
begin
	uid := public.reefrun_require_user();
	if p_idempotency_key is null then
		raise exception 'missing idempotency key';
	end if;
	select p.challenge_id, p.challenge_date
	into v_challenge_id, v_day
	from public.reefrun_publish_today() as p
	limit 1;
	if v_challenge_id is null or v_day is null then
		raise exception 'challenge unavailable';
	end if;

	-- Layout 5 clients do not enter the unversioned board. Old one-argument
	-- clients pass p_legacy and keep playing that board until the cutover.
	-- A layout other than 5 never inserts. :lv5 is layout 5 only.
	if p_layout_version is distinct from 5
		or (v_challenge_id like '%:lv5' and p_layout_version is distinct from 5) then
		v_compatible := false;
		v_reason := 'client_incompatible';
	elsif not coalesce(p_legacy, false) and v_challenge_id not like '%:lv5' then
		v_compatible := false;
		v_reason := 'board_pending';
	end if;

	perform pg_catalog.pg_advisory_xact_lock(
		pg_catalog.hashtext('reefrun-daily'),
		pg_catalog.hashtext(uid::text || ':' || v_day::text)
	);

	if not v_compatible then
		return query
		select
			null::uuid,
			p.challenge_id,
			p.challenge_date,
			p.course_seed,
			p.course_version,
			p.physics_version,
			p.as_of,
			p.as_of_unix,
			p.resets_at,
			p.resets_unix,
			false,
			false,
			false,
			false,
			0,
			3,
			0,
			false,
			v_reason
		from public.reefrun_publish_today() as p
		limit 1;
		return;
	end if;

	insert into public.profiles (id, display_name)
	values (uid, 'YOU')
	on conflict (id) do nothing;

	select a.id, a.finalized_at is not null, a.started_at is not null
	into v_existing_id, v_finalized, v_started
	from public.daily_attempts as a
	where a.player_id = uid
		and a.challenge_id = v_challenge_id
		and a.idempotency_key = p_idempotency_key
	for update;

	select count(*)
	into v_used
	from public.daily_attempts as a
	join public.daily_challenges as c on c.challenge_id = a.challenge_id
	where a.player_id = uid
		and c.challenge_date = v_day
		and a.started_at is not null;

	select count(*)
	into v_rows
	from public.daily_attempts as a
	where a.player_id = uid
		and a.challenge_id = v_challenge_id;

	if v_existing_id is not null then
		v_replay := true;
		v_owned := not v_started and not v_finalized;
		v_new_id := v_existing_id;
	elsif v_used >= 3 then
		v_owned := false;
	elsif not public.reefrun_rate_allow(uid, 'claim_daily_attempt', 30, interval '10 minutes') then
		raise exception 'rate limited';
	else
		select a.id
		into v_pending
		from public.daily_attempts as a
		where a.player_id = uid
			and a.challenge_id = v_challenge_id
			and a.started_at is null
			and a.finalized_at is null
		order by a.claimed_at
		limit 1
		for update;
		if v_pending is not null then
			-- challenge_id is also an output column. Qualify the table or
			-- PostgreSQL treats the reference as ambiguous.
			update public.daily_attempts as d
			set idempotency_key = p_idempotency_key
			where d.id = v_pending
				and d.player_id = uid
				and d.challenge_id = v_challenge_id
				and d.started_at is null
				and d.finalized_at is null;
			if not found then
				v_owned := false;
			else
				v_new_id := v_pending;
				v_owned := true;
			end if;
		elsif v_rows >= 3 then
			v_owned := false;
		else
			insert into public.daily_attempts as d (player_id, challenge_id, idempotency_key)
			values (uid, v_challenge_id, p_idempotency_key)
			returning id into v_new_id;
			v_owned := v_new_id is not null;
		end if;
	end if;

	select coalesce(max(s.score), 0)
	into v_best
	from public.leaderboard_scores as s
	where s.player_id = uid
		and s.period = 'daily'
		and s.challenge_id = v_challenge_id;

	return query
	select
		case when v_owned then v_new_id else null::uuid end,
		p.challenge_id,
		p.challenge_date,
		p.course_seed,
		p.course_version,
		p.physics_version,
		p.as_of,
		p.as_of_unix,
		p.resets_at,
		p.resets_unix,
		v_owned,
		not v_owned,
		v_replay,
		v_finalized,
		v_used,
		greatest(0, 3 - v_used),
		v_best,
		true,
		v_reason
	from public.reefrun_publish_today() as p
	limit 1;
end;
$fn$;

-- Old clients. After the cutover publishes :lv5, this inserts nothing.
create function public.claim_daily_attempt(p_idempotency_key uuid)
returns table (
	attempt_id uuid,
	challenge_id text,
	challenge_date date,
	course_seed bigint,
	course_version integer,
	physics_version integer,
	as_of timestamptz,
	as_of_unix bigint,
	resets_at timestamptz,
	resets_unix bigint,
	claimed boolean,
	already_used boolean,
	idempotent_replay boolean,
	finalized boolean,
	attempts_used integer,
	attempts_remaining integer,
	best_score integer,
	compatible boolean,
	reason text
)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
	v_challenge_id text;
begin
	perform public.reefrun_require_user();
	select p.challenge_id
	into v_challenge_id
	from public.reefrun_publish_today() as p
	limit 1;
	if v_challenge_id like '%:lv5' then
		return query
		select
			null::uuid,
			p.challenge_id,
			p.challenge_date,
			p.course_seed,
			p.course_version,
			p.physics_version,
			p.as_of,
			p.as_of_unix,
			p.resets_at,
			p.resets_unix,
			false,
			false,
			false,
			false,
			0,
			3,
			0,
			false,
			'client_incompatible'
		from public.reefrun_publish_today() as p
		limit 1;
		return;
	end if;
	return query
	select *
	from public.claim_daily_attempt(p_idempotency_key, 5, true);
end;
$fn$;

create function public.get_daily_attempt_status(p_idempotency_key uuid default null)
returns table (
	challenge_id text,
	challenge_date date,
	course_seed bigint,
	course_version integer,
	physics_version integer,
	as_of timestamptz,
	as_of_unix bigint,
	resets_at timestamptz,
	resets_unix bigint,
	attempted boolean,
	recoverable boolean,
	attempts_used integer,
	attempts_remaining integer,
	best_score integer
)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
	uid uuid;
	v_challenge_id text;
	v_day date;
	v_used integer := 0;
	v_recoverable boolean := false;
	v_best integer := 0;
begin
	uid := public.reefrun_require_user();
	select p.challenge_id, p.challenge_date
	into v_challenge_id, v_day
	from public.reefrun_publish_today() as p
	limit 1;
	select count(*)
	into v_used
	from public.daily_attempts as a
	join public.daily_challenges as c on c.challenge_id = a.challenge_id
	where a.player_id = uid
		and c.challenge_date = v_day
		and a.started_at is not null;
	v_recoverable := p_idempotency_key is not null and exists (
		select 1
		from public.daily_attempts as a
		where a.player_id = uid
			and a.challenge_id = v_challenge_id
			and a.idempotency_key = p_idempotency_key
			and a.started_at is null
			and a.finalized_at is null
	);
	select coalesce(max(s.score), 0)
	into v_best
	from public.leaderboard_scores as s
	where s.player_id = uid
		and s.period = 'daily'
		and s.challenge_id = v_challenge_id;
	return query
	select
		p.challenge_id,
		p.challenge_date,
		p.course_seed,
		p.course_version,
		p.physics_version,
		p.as_of,
		p.as_of_unix,
		p.resets_at,
		p.resets_unix,
		v_used >= 1 and not v_recoverable,
		v_recoverable,
		v_used,
		greatest(0, 3 - v_used),
		v_best
	from public.reefrun_publish_today() as p
	limit 1;
end;
$fn$;

create function public.start_daily_attempt(p_attempt_id uuid)
returns table (
	attempt_id uuid,
	started boolean,
	already_started boolean,
	attempts_used integer,
	attempts_remaining integer,
	reason text
)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
	uid uuid;
	v_started timestamptz;
	v_finalized timestamptz;
	v_challenge_id text;
	v_day date;
	v_current text;
	v_used integer := 0;
begin
	uid := public.reefrun_require_user();
	if p_attempt_id is null then
		raise exception 'missing attempt';
	end if;

	select a.challenge_id, c.challenge_date
	into v_challenge_id, v_day
	from public.daily_attempts as a
	join public.daily_challenges as c on c.challenge_id = a.challenge_id
	where a.id = p_attempt_id
		and a.player_id = uid;

	if v_challenge_id is null then
		raise exception 'attempt not found';
	end if;

	perform pg_catalog.pg_advisory_xact_lock(
		pg_catalog.hashtext('reefrun-daily'),
		pg_catalog.hashtext(uid::text || ':' || v_day::text)
	);

	select a.started_at, a.finalized_at
	into v_started, v_finalized
	from public.daily_attempts as a
	where a.id = p_attempt_id
		and a.player_id = uid
	for update;

	if not found then
		raise exception 'attempt not found';
	end if;

	select count(*)
	into v_used
	from public.daily_attempts as a
	join public.daily_challenges as c on c.challenge_id = a.challenge_id
	where a.player_id = uid
		and c.challenge_date = v_day
		and a.started_at is not null;

	-- Already started, including a historical attempt: recover it. Do not
	-- move started_at and do not consume another life.
	if v_started is not null or v_finalized is not null then
		return query
		select p_attempt_id, false, true, v_used, greatest(0, 3 - v_used), 'recover'::text;
		return;
	end if;

	select p.challenge_id
	into v_current
	from public.reefrun_publish_today() as p
	limit 1;

	-- An unstarted attempt for an older challenge id is not a life and is not started.
	if v_challenge_id is distinct from v_current then
		return query
		select p_attempt_id, false, false, v_used, greatest(0, 3 - v_used), 'obsolete_unstarted'::text;
		return;
	end if;

	if v_used >= 3 then
		return query
		select p_attempt_id, false, false, v_used, 0, 'lives_used'::text;
		return;
	end if;

	update public.daily_attempts as d
	set started_at = pg_catalog.now()
	where d.id = p_attempt_id
		and d.player_id = uid
		and d.challenge_id = v_current
		and d.started_at is null
		and d.finalized_at is null;

	if not found then
		return query
		select p_attempt_id, false, true, v_used, greatest(0, 3 - v_used), 'recover'::text;
		return;
	end if;

	v_used := v_used + 1;
	return query
	select p_attempt_id, true, false, v_used, greatest(0, 3 - v_used), 'started'::text;
end;
$fn$;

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
language plpgsql
security definer
set search_path = ''
as $fn$
declare
	uid uuid;
	v_challenge_id text;
	v_day date;
	v_existing_score integer;
	v_finalized timestamptz;
	v_started timestamptz;
	clean_name text;
	v_best integer := 0;
	v_elapsed numeric;
	v_cap bigint;
begin
	uid := public.reefrun_require_user();
	if p_attempt_id is null then
		raise exception 'missing attempt';
	end if;
	if p_score is null or p_score < 0 then
		raise exception 'invalid score';
	end if;

	select a.challenge_id, c.challenge_date
	into v_challenge_id, v_day
	from public.daily_attempts as a
	join public.daily_challenges as c on c.challenge_id = a.challenge_id
	where a.id = p_attempt_id
		and a.player_id = uid;

	if v_challenge_id is null then
		raise exception 'attempt not found';
	end if;

	perform pg_catalog.pg_advisory_xact_lock(
		pg_catalog.hashtext('reefrun-daily'),
		pg_catalog.hashtext(uid::text || ':' || v_day::text)
	);

	select a.score, a.finalized_at, a.started_at
	into v_existing_score, v_finalized, v_started
	from public.daily_attempts as a
	where a.id = p_attempt_id
		and a.player_id = uid
	for update;

	if v_finalized is null and v_started is null then
		raise exception 'attempt not started';
	end if;

	-- A stored finalize is returned as-is. The cap is not applied again.
	if v_finalized is not null then
		select coalesce(max(s.score), 0)
		into v_best
		from public.leaderboard_scores as s
		where s.player_id = uid
			and s.period = 'daily'
			and s.challenge_id = v_challenge_id;
		return query
		select p_attempt_id, coalesce(v_existing_score, 0), false, true, v_best;
		return;
	end if;

	if v_started is null then
		raise exception 'attempt not started';
	end if;

	v_elapsed := extract(epoch from (pg_catalog.now() - v_started));
	if v_elapsed is null or v_elapsed < 0 then
		raise exception 'invalid elapsed time';
	end if;
	if v_elapsed > 1000000000 then
		raise exception 'elapsed out of range';
	end if;
	v_cap := floor(v_elapsed / 1.5)::bigint + 1;
	if v_cap > 2147483647 then
		raise exception 'score cap out of range';
	end if;
	if p_score > v_cap then
		raise exception 'score exceeds cap';
	end if;

	update public.daily_attempts as d
	set score = p_score,
		finalized_at = pg_catalog.now()
	where d.id = p_attempt_id
		and d.player_id = uid
		and d.started_at is not null
		and d.finalized_at is null;

	if not found then
		select a.score
		into v_existing_score
		from public.daily_attempts as a
		where a.id = p_attempt_id
			and a.player_id = uid;
		select coalesce(max(s.score), 0)
		into v_best
		from public.leaderboard_scores as s
		where s.player_id = uid
			and s.period = 'daily'
			and s.challenge_id = v_challenge_id;
		return query
		select p_attempt_id, coalesce(v_existing_score, 0), false, true, v_best;
		return;
	end if;

	if p_score > 0 then
		insert into public.profiles (id, display_name)
		values (uid, 'YOU')
		on conflict (id) do nothing;

		clean_name := pg_catalog.left(pg_catalog.btrim(coalesce(p_display_name, '')), 7);
		if clean_name = '' then
			clean_name := 'YOU';
		end if;

		insert into public.leaderboard_scores (
			player_id, display_name, score, period, period_key, challenge_id
		) values (
			uid, clean_name, p_score, 'daily', pg_catalog.to_char(v_day, 'YYYY-MM-DD'), v_challenge_id
		)
		on conflict (player_id, period, period_key, challenge_id) where challenge_id is not null
		do update set
			display_name = excluded.display_name,
			score = greatest(public.leaderboard_scores.score, excluded.score)
		where excluded.score > public.leaderboard_scores.score;
	end if;

	select coalesce(max(s.score), 0)
	into v_best
	from public.leaderboard_scores as s
	where s.player_id = uid
		and s.period = 'daily'
		and s.challenge_id = v_challenge_id;

	return query
	select p_attempt_id, p_score, true, false, v_best;
end;
$fn$;

-- Unlimited boards stay UTC week and UTC month. There is no server start
-- clock, and this does not create one: a run must remain playable offline.
--
-- Supported competitive window: 86,400 seconds of swim scroll. The pipe
-- interval is 1.5 seconds, so the pipe ceiling is floor(86400 / 1.5) + 1
-- = 57,601. That is the same one-pipe slack used for a Daily elapsed time
-- of one day. Deep Dive pauses the scroll, so dive time cannot justify a
-- higher score. Client-reported seconds are not read.
--
-- A score of 20,000 or less that names a run id must match an accepted row
-- in daily_mission_run_log. The mission recorder already rejects more than
-- 20,000 pipes, so a longer legitimate swim has no mission row and is
-- accepted only inside the 57,601 ceiling. A missing run id keeps the
-- two-argument call working for a score already queued offline.
--
-- A modified client can still submit any score from 20,001 through 57,601
-- without a mission row, or any score through 20,000 by also submitting a
-- mission payload the recorder accepts. Omitting p_run_id leaves only the
-- 57,601 ceiling. Weekly and monthly keys and conflict targets are unchanged.
drop function if exists public.submit_leaderboard_score(integer, text);
drop function if exists public.submit_leaderboard_score(integer, text, text);

create function public.submit_leaderboard_score(
	p_score integer,
	p_display_name text,
	p_run_id text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
	uid uuid;
	clean_name text;
	week_key text;
	month_key text;
	v_run text := pg_catalog.btrim(coalesce(p_run_id, ''));
	v_recorded integer;
begin
	uid := public.reefrun_require_user();
	if p_score is null or p_score <= 0 then
		return;
	end if;
	if p_score > 57601 then
		raise exception 'score out of range';
	end if;
	if v_run <> '' then
		if pg_catalog.length(v_run) > 160 then
			raise exception 'score out of range';
		end if;
		select l.pipes
		into v_recorded
		from public.daily_mission_run_log as l
		where l.player_id = uid
			and l.run_id = v_run;
		if v_recorded is not null and p_score > v_recorded then
			raise exception 'score exceeds recorded run';
		end if;
		-- 20000 is daily_mission_run_log's pipe cap. At or below it, a named
		-- run that has not been accepted yet stays queued on the client.
		if v_recorded is null and p_score <= 20000 then
			raise exception 'mission run not recorded';
		end if;
	end if;
	if not public.reefrun_rate_allow(uid, 'submit_leaderboard_score', 40, interval '1 hour') then
		raise exception 'rate limited';
	end if;

	insert into public.profiles (id, display_name)
	values (uid, 'YOU')
	on conflict (id) do nothing;

	clean_name := pg_catalog.left(pg_catalog.btrim(coalesce(p_display_name, '')), 7);
	if clean_name = '' then
		clean_name := 'YOU';
	end if;

	week_key := pg_catalog.to_char(
		pg_catalog.date_trunc('week', pg_catalog.timezone('utc', pg_catalog.now())),
		'YYYY-MM-DD'
	);
	month_key := pg_catalog.to_char(pg_catalog.timezone('utc', pg_catalog.now()), 'YYYY-MM');

	insert into public.leaderboard_scores (player_id, display_name, score, period, period_key)
	values (uid, clean_name, p_score, 'weekly', week_key)
	on conflict (player_id, period, period_key) where challenge_id is null
	do update set
		display_name = excluded.display_name,
		score = greatest(public.leaderboard_scores.score, excluded.score);
	insert into public.leaderboard_scores (player_id, display_name, score, period, period_key)
	values (uid, clean_name, p_score, 'monthly', month_key)
	on conflict (player_id, period, period_key) where challenge_id is null
	do update set
		display_name = excluded.display_name,
		score = greatest(public.leaderboard_scores.score, excluded.score);
end;
$fn$;

create or replace function public.get_leaderboard(p_period text)
returns table (display_name text, score integer)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
	v_day date := public.reefrun_eastern_date();
	v_daily_id text := public.reefrun_challenge_id_for(v_day);
	v_key text;
begin
	if p_period = 'daily' then
		v_key := pg_catalog.to_char(v_day, 'YYYY-MM-DD');
	elsif p_period = 'weekly' then
		v_key := pg_catalog.to_char(
			pg_catalog.date_trunc('week', pg_catalog.timezone('utc', pg_catalog.now())),
			'YYYY-MM-DD'
		);
	elsif p_period = 'monthly' then
		v_key := pg_catalog.to_char(pg_catalog.timezone('utc', pg_catalog.now()), 'YYYY-MM');
	else
		return;
	end if;

	return query
	select pg_catalog.left(pg_catalog.btrim(ls.display_name), 7)::text,
		ls.score::integer
	from public.leaderboard_scores as ls
	where ls.period = p_period
		and ls.period_key = v_key
		and (
			(p_period = 'daily' and ls.challenge_id = v_daily_id)
			or (p_period in ('weekly', 'monthly') and ls.challenge_id is null)
		)
	order by ls.score desc, ls.created_at asc
	limit 10;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Ghosts. Swim-flap replays only. Direct table writes are closed.
-- ---------------------------------------------------------------------------

create table if not exists public.ghost_runs (
	id uuid primary key default gen_random_uuid(),
	player_id uuid not null references public.profiles (id) on delete cascade,
	client_run_id text not null,
	challenge_id text not null,
	course_seed bigint not null,
	course_version integer not null,
	physics_version integer not null,
	layout_version integer not null,
	display_name text not null,
	fish_id integer not null,
	hat_id integer not null,
	flap_ticks integer[] not null,
	death_tick integer not null,
	score integer not null,
	payload_hash text not null,
	created_at timestamptz not null default pg_catalog.now(),
	constraint ghost_runs_player_run unique (player_id, client_run_id)
);

alter table public.ghost_runs enable row level security;
revoke all on table public.ghost_runs from public, anon, authenticated;

create or replace function public.submit_ghost_run(
	p_client_run_id text,
	p_challenge_id text,
	p_course_seed bigint,
	p_course_version integer,
	p_physics_version integer,
	p_layout_version integer,
	p_display_name text,
	p_fish_id integer,
	p_hat_id integer,
	p_flap_ticks integer[],
	p_death_tick integer,
	p_score integer
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
	uid uuid;
	v_date text;
	v_hash text;
	v_existing text;
	v_id uuid;
	v_tick integer;
	v_prev integer := -1;
	v_count integer;
	clean_name text;
begin
	uid := public.reefrun_require_user();
	if p_client_run_id is null or p_client_run_id !~ '^[A-Za-z0-9_.:-]{8,160}$' then
		return pg_catalog.jsonb_build_object('ok', false, 'reason', 'payload_conflict');
	end if;
	if p_challenge_id is null
		or p_challenge_id !~ '^daily:[0-9]{4}-[0-9]{2}-[0-9]{2}:cv1:pv1(:lv5)?$' then
		return pg_catalog.jsonb_build_object('ok', false, 'reason', 'payload_conflict');
	end if;
	v_date := split_part(p_challenge_id, ':', 2);
	if p_course_seed is distinct from public.reefrun_daily_seed(v_date, 1) then
		return pg_catalog.jsonb_build_object('ok', false, 'reason', 'payload_conflict');
	end if;
	if p_course_version is distinct from 1
		or p_physics_version is distinct from 1
		or p_layout_version not in (0, 5)
		or (p_challenge_id like '%:lv5' and p_layout_version is distinct from 5)
		or (p_challenge_id not like '%:lv5' and p_layout_version is distinct from 0) then
		return pg_catalog.jsonb_build_object('ok', false, 'reason', 'payload_conflict');
	end if;
	if p_fish_id is null or p_fish_id < 0 or p_fish_id > 69
		or p_hat_id is null or p_hat_id < -1 or p_hat_id > 87
		or p_death_tick is null or p_death_tick < 0 or p_death_tick > 2000000000
		or p_score is null or p_score < 0 or p_score > 2000000000
		or p_flap_ticks is null then
		return pg_catalog.jsonb_build_object('ok', false, 'reason', 'payload_conflict');
	end if;
	v_count := coalesce(cardinality(p_flap_ticks), 0);
	if v_count > 100000 then
		return pg_catalog.jsonb_build_object('ok', false, 'reason', 'payload_conflict');
	end if;
	foreach v_tick in array p_flap_ticks loop
		if v_tick is null or v_tick < v_prev or v_tick > p_death_tick then
			return pg_catalog.jsonb_build_object('ok', false, 'reason', 'payload_conflict');
		end if;
		v_prev := v_tick;
	end loop;

	clean_name := pg_catalog.left(pg_catalog.btrim(coalesce(p_display_name, '')), 7);
	if clean_name = '' then
		clean_name := 'YOU';
	end if;
	v_hash := public.reefrun_sha256_hex(
		p_client_run_id || '|' || p_challenge_id || '|' || p_course_seed::text
		|| '|' || p_course_version::text || '|' || p_physics_version::text
		|| '|' || p_layout_version::text || '|' || clean_name
		|| '|' || p_fish_id::text || '|' || p_hat_id::text
		|| '|' || p_death_tick::text || '|' || p_score::text
		|| '|' || p_flap_ticks::text
	);

	select g.payload_hash, g.id
	into v_existing, v_id
	from public.ghost_runs as g
	where g.player_id = uid
		and g.client_run_id = p_client_run_id;
	if v_existing is not null then
		if v_existing is distinct from v_hash then
			return pg_catalog.jsonb_build_object('ok', false, 'reason', 'payload_conflict');
		end if;
		return pg_catalog.jsonb_build_object('ok', true, 'duplicate', true, 'id', v_id);
	end if;

	if not public.reefrun_rate_allow(uid, 'submit_ghost_run', 30, interval '1 hour') then
		return pg_catalog.jsonb_build_object('ok', false, 'reason', 'rate_limited');
	end if;

	insert into public.profiles (id, display_name)
	values (uid, 'YOU')
	on conflict (id) do nothing;

	insert into public.ghost_runs as g (
		player_id, client_run_id, challenge_id, course_seed, course_version,
		physics_version, layout_version, display_name, fish_id, hat_id,
		flap_ticks, death_tick, score, payload_hash
	) values (
		uid, p_client_run_id, p_challenge_id, p_course_seed, p_course_version,
		p_physics_version, p_layout_version, clean_name, p_fish_id, p_hat_id,
		p_flap_ticks, p_death_tick, p_score, v_hash
	)
	on conflict (player_id, client_run_id) do nothing
	returning g.id into v_id;

	if v_id is null then
		select g.payload_hash, g.id
		into v_existing, v_id
		from public.ghost_runs as g
		where g.player_id = uid
			and g.client_run_id = p_client_run_id;
		if v_existing is distinct from v_hash then
			return pg_catalog.jsonb_build_object('ok', false, 'reason', 'payload_conflict');
		end if;
		return pg_catalog.jsonb_build_object('ok', true, 'duplicate', true, 'id', v_id);
	end if;
	return pg_catalog.jsonb_build_object('ok', true, 'duplicate', false, 'id', v_id);
end;
$fn$;

create or replace function public.get_ghost_runs(
	p_challenge_id text,
	p_course_seed bigint,
	p_course_version integer,
	p_physics_version integer,
	p_layout_version integer
) returns table (
	id uuid,
	player_id uuid,
	challenge_id text,
	course_seed bigint,
	display_name text,
	fish_id integer,
	hat_id integer,
	flap_ticks integer[],
	death_tick integer,
	score integer,
	physics_version integer,
	course_version integer,
	layout_version integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
	select
		g.id, g.player_id, g.challenge_id, g.course_seed, g.display_name,
		g.fish_id, g.hat_id, g.flap_ticks, g.death_tick, g.score,
		g.physics_version, g.course_version, g.layout_version
	from public.ghost_runs as g
	where g.challenge_id = p_challenge_id
		and g.course_seed = p_course_seed
		and g.course_version = p_course_version
		and g.physics_version = p_physics_version
		and g.layout_version = p_layout_version
		and g.player_id is distinct from auth.uid()
		and exists (select 1 from auth.users as u where u.id = auth.uid())
	order by g.created_at desc
	limit 12;
$fn$;

-- ---------------------------------------------------------------------------
-- Deletion receipts. The raw receipt is not stored. Service role only.
-- user_id is kept only until the deletion is confirmed, then cleared.
-- A confirmed hash is kept for 180 days so an expired token can still finish
-- the local wipe after a confirmed response. A missing hash does not clear
-- the device. Unconfirmed rows are not deleted on a timer.
-- ---------------------------------------------------------------------------

create table if not exists public.account_deletion_receipts (
	receipt_hash text primary key,
	user_id uuid,
	confirmed_at timestamptz,
	created_at timestamptz not null default pg_catalog.now(),
	constraint account_deletion_receipts_hash check (receipt_hash ~ '^[0-9a-f]{64}$'),
	constraint account_deletion_receipts_open check (confirmed_at is not null or user_id is not null)
);

alter table public.account_deletion_receipts enable row level security;
revoke all on table public.account_deletion_receipts from public, anon, authenticated;

-- Hosted Supabase already has service_role, and that role bypasses row level
-- security. This migration does not create the role and does not change its
-- attributes. A disposable database without the role skips the grant; the
-- isolated test creates a stand-in before this file runs.
do $receipt_grants$
begin
	if exists (select 1 from pg_roles where rolname = 'service_role') then
		grant select, insert, update, delete on table public.account_deletion_receipts to service_role;
	end if;
end
$receipt_grants$;

-- ---------------------------------------------------------------------------
-- daily_challenges writes. Authenticated select stays.
-- ---------------------------------------------------------------------------

revoke all on table public.daily_challenges from public, anon, authenticated;
grant select on table public.daily_challenges to authenticated;

do $columns$
declare
	v_column text;
begin
	for v_column in
		select column_name
		from information_schema.columns
		where table_schema = 'public'
			and table_name = 'daily_challenges'
	loop
		execute format(
			'revoke insert (%1$I), update (%1$I), references (%1$I) on table public.daily_challenges from public, anon, authenticated',
			v_column
		);
	end loop;
end
$columns$;

-- Stale-token guard on player writes. Service-role sessions have a null uid
-- and are not blocked. A deleted user's leftover JWT is blocked.
do $triggers$
declare
	v_table text;
begin
	for v_table in
		select c.relname
		from pg_class as c
		join pg_namespace as n on n.oid = c.relnamespace
		where n.nspname = 'public'
			and c.relkind = 'r'
			and (
				c.relname = 'profiles'
				or exists (
					select 1
					from pg_attribute as a
					where a.attrelid = c.oid
						and a.attname = 'player_id'
						and a.attnum > 0
						and not a.attisdropped
				)
			)
	loop
		execute format('drop trigger if exists reefrun_reject_deleted_account on public.%I', v_table);
		execute format(
			'create trigger reefrun_reject_deleted_account before insert or update or delete on public.%I for each row execute function public.reefrun_reject_deleted_account()',
			v_table
		);
	end loop;
end
$triggers$;

-- Close obsolete client entry points that are not the approved signatures.
do $revoke_old$
declare
	v_proc regprocedure;
	v_name text;
	v_args text;
begin
	for v_proc, v_name, v_args in
		select p.oid::regprocedure, p.proname::text, pg_get_function_identity_arguments(p.oid)
		from pg_proc as p
		join pg_namespace as n on n.oid = p.pronamespace
		where n.nspname = 'public'
			and p.prokind = 'f'
			and p.proname in (
				'claim_daily_attempt',
				'start_daily_attempt',
				'finalize_daily_attempt',
				'submit_leaderboard_score',
				'submit_ghost_run',
				'get_ghost_runs'
			)
	loop
		if (v_name = 'claim_daily_attempt' and v_args in ('p_idempotency_key uuid', 'p_idempotency_key uuid, p_layout_version integer, p_legacy boolean'))
			or (v_name = 'start_daily_attempt' and v_args = 'p_attempt_id uuid')
			or (v_name = 'finalize_daily_attempt' and v_args = 'p_attempt_id uuid, p_score integer, p_display_name text')
			or (v_name = 'submit_leaderboard_score' and v_args = 'p_score integer, p_display_name text, p_run_id text')
			or (v_name = 'submit_ghost_run' and v_args like 'p_client_run_id text%')
			or (v_name = 'get_ghost_runs' and v_args like 'p_challenge_id text%') then
			continue;
		end if;
		execute format('revoke all on function %s from public, anon, authenticated', v_proc);
	end loop;
end
$revoke_old$;

grant execute on function public.claim_daily_attempt(uuid, integer, boolean) to authenticated;
grant execute on function public.claim_daily_attempt(uuid) to authenticated;
grant execute on function public.get_daily_attempt_status(uuid) to authenticated;
grant execute on function public.start_daily_attempt(uuid) to authenticated;
grant execute on function public.finalize_daily_attempt(uuid, integer, text) to authenticated;
grant execute on function public.submit_leaderboard_score(integer, text, text) to authenticated;
grant execute on function public.get_leaderboard(text) to authenticated;
grant execute on function public.submit_ghost_run(text, text, bigint, integer, integer, integer, text, integer, integer, integer[], integer, integer) to authenticated;
grant execute on function public.get_ghost_runs(text, bigint, integer, integer, integer) to authenticated;

revoke all on function public.claim_daily_attempt(uuid, integer, boolean) from public, anon;
revoke all on function public.claim_daily_attempt(uuid) from public, anon;
revoke all on function public.get_daily_attempt_status(uuid) from public, anon;
revoke all on function public.start_daily_attempt(uuid) from public, anon;
revoke all on function public.finalize_daily_attempt(uuid, integer, text) from public, anon;
revoke all on function public.submit_leaderboard_score(integer, text, text) from public, anon;
revoke all on function public.get_leaderboard(text) from public, anon;
revoke all on function public.submit_ghost_run(text, text, bigint, integer, integer, integer, text, integer, integer, integer[], integer, integer) from public, anon;
revoke all on function public.get_ghost_runs(text, bigint, integer, integer, integer) from public, anon;

commit;

notify pgrst, 'reload schema';
