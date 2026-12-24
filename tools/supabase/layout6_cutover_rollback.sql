-- Roll the layout 7 preparation back to the layout 5 publisher.
-- Layout 6 is not published by that preparation. Refuse if any layout 6 or
-- layout 7 challenge has already been published.
-- Does not delete player rows, attempts, scores, ghosts, coins, or missions.

begin;

do $guard$
begin
	if exists (
		select 1 from public.daily_challenges where challenge_id like '%:lv6' or challenge_id like '%:lv7'
	) then
		raise exception 'rollback refused: a layout 6 or layout 7 challenge is already published';
	end if;
end
$guard$;

update public.reefrun_release_config
set events_cutover_date = null,
	layout_version = 5
where id = 1;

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

-- Restore the layout 5 claim rule: only layout 5 may insert, and only on :lv5.
create or replace function public.claim_daily_attempt(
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

create or replace function public.claim_daily_attempt(p_idempotency_key uuid)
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

drop function if exists public.reefrun_approve_events_cutover(date);
drop function if exists public.reefrun_events_cutover_active(date);
drop function if exists public.reefrun_published_layout(text);

alter table public.reefrun_release_config
	drop constraint if exists reefrun_release_config_versions;
alter table public.reefrun_release_config
	add constraint reefrun_release_config_versions check (
		layout_version = 5 and course_version = 1 and physics_version = 1
	);
alter table public.reefrun_release_config
	drop column if exists events_cutover_date;

commit;
