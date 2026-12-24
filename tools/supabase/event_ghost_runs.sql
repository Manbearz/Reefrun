-- Real-player ghosts for the four-event course. NOT APPLIED. Review first.
--
-- Why: submit_ghost_run accepts only course_version 1 with layout 0 or 5, and
-- ghost_runs has nowhere to store the hold input Coral Caverns needs.
-- Layout 6 recordings use course version 25. Layout 7 recordings use the wider
-- pipe openings, course version 26, and a :lv7 challenge id.
-- Do not apply this file to production from this workspace.
--
-- Additive and safe to rerun. One new column, one new index, two new functions.
-- submit_ghost_run, get_ghost_runs and existing rows are not touched, so builds
-- already installed behave exactly as before.

begin;

alter table public.ghost_runs
	add column if not exists hold_spans integer[] not null default '{}';

create index if not exists ghost_runs_replay_idx
	on public.ghost_runs (challenge_id, course_seed, created_at desc);

create or replace function public.submit_event_ghost_run(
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
	p_hold_spans integer[],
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
	v_prev integer;
	clean_name text;
	bad constant jsonb := pg_catalog.jsonb_build_object('ok', false, 'reason', 'payload_conflict');
begin
	uid := public.reefrun_require_user();
	if p_client_run_id is null or p_client_run_id !~ '^[A-Za-z0-9_.:-]{8,160}$' then
		return bad;
	end if;
	if p_challenge_id is null
		or p_challenge_id !~ '^daily:[0-9]{4}-[0-9]{2}-[0-9]{2}:cv1:pv1(:lv6|:lv7)$' then
		return bad;
	end if;
	v_date := pg_catalog.split_part(p_challenge_id, ':', 2);
	if p_course_seed is distinct from public.reefrun_daily_seed(v_date, 1) then
		return bad;
	end if;
	-- The event course version moves as event physics changes. get_event_ghost_runs
	-- matches it exactly, so a newer version never reaches an older build.
	-- Layout 6 stays on course version 25. Layout 7 is the wide-pipe course
	-- and stays on course version 26. Layout 5 recordings keep using
	-- submit_ghost_run and get_ghost_runs.
	if p_physics_version is distinct from 1
		or not (
			(p_challenge_id like '%:lv6' and p_layout_version is not distinct from 6 and p_course_version is not distinct from 25)
			or (p_challenge_id like '%:lv7' and p_layout_version is not distinct from 7 and p_course_version is not distinct from 26)
		) then
		return bad;
	end if;
	if p_fish_id is null or p_fish_id < 0 or p_fish_id > 69
		or p_hat_id is null or p_hat_id < -1 or p_hat_id > 87
		or p_death_tick is null or p_death_tick < 0 or p_death_tick > 2000000000
		or p_score is null or p_score < 0 or p_score > 2000000000
		or p_flap_ticks is null or p_hold_spans is null then
		return bad;
	end if;
	if coalesce(pg_catalog.cardinality(p_flap_ticks), 0) > 100000
		or coalesce(pg_catalog.cardinality(p_hold_spans), 0) > 20000
		or coalesce(pg_catalog.cardinality(p_hold_spans), 0) % 2 <> 0 then
		return bad;
	end if;
	-- A tap taken on the last frame is stamped with the step after it.
	v_prev := 0;
	foreach v_tick in array p_flap_ticks loop
		if v_tick is null or v_tick < v_prev or v_tick > p_death_tick + 1 then
			return bad;
		end if;
		v_prev := v_tick;
	end loop;
	v_prev := 0;
	foreach v_tick in array p_hold_spans loop
		if v_tick is null or v_tick < v_prev or v_tick > p_death_tick + 1 then
			return bad;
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
		|| '|' || p_flap_ticks::text || '|' || p_hold_spans::text
	);

	select g.payload_hash, g.id
	into v_existing, v_id
	from public.ghost_runs as g
	where g.player_id = uid
		and g.client_run_id = p_client_run_id;
	if v_existing is not null then
		if v_existing is distinct from v_hash then
			return bad;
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
		flap_ticks, hold_spans, death_tick, score, payload_hash
	) values (
		uid, p_client_run_id, p_challenge_id, p_course_seed, p_course_version,
		p_physics_version, p_layout_version, clean_name, p_fish_id, p_hat_id,
		p_flap_ticks, p_hold_spans, p_death_tick, p_score, v_hash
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
			return bad;
		end if;
		return pg_catalog.jsonb_build_object('ok', true, 'duplicate', true, 'id', v_id);
	end if;
	return pg_catalog.jsonb_build_object('ok', true, 'duplicate', false, 'id', v_id);
end;
$fn$;

create or replace function public.get_event_ghost_runs(
	p_challenge_id text,
	p_course_seed bigint,
	p_course_version integer,
	p_physics_version integer
) returns table (
	id uuid,
	player_id uuid,
	challenge_id text,
	course_seed bigint,
	display_name text,
	fish_id integer,
	hat_id integer,
	flap_ticks integer[],
	hold_spans integer[],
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
		g.fish_id, g.hat_id, g.flap_ticks, g.hold_spans, g.death_tick, g.score,
		g.physics_version, g.course_version, g.layout_version
	from public.ghost_runs as g
	where g.challenge_id = p_challenge_id
		and g.course_seed = p_course_seed
		and g.course_version = p_course_version
		and g.physics_version = p_physics_version
		and g.layout_version = case
			when p_challenge_id like '%:lv7' then 7
			when p_challenge_id like '%:lv6' then 6
			else -1
		end
		and (
			(p_challenge_id like '%:lv7' and p_course_version = 26)
			or (p_challenge_id like '%:lv6' and p_course_version = 25)
		)
		and g.player_id is distinct from auth.uid()
		and exists (select 1 from auth.users as u where u.id = auth.uid())
	order by g.created_at desc
	limit 12;
$fn$;

revoke all on function public.submit_event_ghost_run(text, text, bigint, integer, integer, integer, text, integer, integer, integer[], integer[], integer, integer) from public, anon;
revoke all on function public.get_event_ghost_runs(text, bigint, integer, integer) from public, anon;
grant execute on function public.submit_event_ghost_run(text, text, bigint, integer, integer, integer, text, integer, integer, integer[], integer[], integer, integer) to authenticated;
grant execute on function public.get_event_ghost_runs(text, bigint, integer, integer) to authenticated;

commit;
