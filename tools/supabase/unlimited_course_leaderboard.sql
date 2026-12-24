-- Unlimited leaderboard course transition. NOT APPLIED.
-- Do not run this against production from this workspace.
--
-- Weekly and monthly boards currently mix every Unlimited score. Build 33
-- Unlimited uses the original pipe openings. Build 34 Unlimited uses the
-- wider openings, layout 7, and ghost course version 26. Those scores must
-- not share an active board.
--
-- Historical leaderboard_scores rows are kept. Existing Unlimited rows stay
-- on the legacy board, identified by a null layout and course version.
-- After unlimited_course_cutover_at, the active weekly and monthly boards
-- show only layout 7 and course version 26. The previous rows remain stored
-- and drop out of the active view. The next weekly and monthly resets then
-- contain only the new course, so the player base is not left on two active
-- boards.
--
-- Leave unlimited_course_cutover_at null until build 34 is available.
-- Approve a future UTC Monday 00:00, which is the weekly reset. A UTC month
-- start is also accepted when the weekly reset would split one month across
-- two course rules for only a few days and waiting is practical.
--
-- Old clients omit the course arguments. Before the cutover they keep writing
-- the legacy board. After the cutover those calls are rejected. Build 34 sends
-- layout 7 and course version 26. Before the cutover those calls are rejected
-- with course pending, so wide-pipe scores never enter the legacy board.
-- Coral Caverns still add 8 points per started cavern, and the existing score
-- ceiling, mission-run check, and rate limit stay in place.
--
-- Do not apply leaderboard_coral_points.sql after this file. This function
-- already includes that coral allowance.

begin;

alter table public.leaderboard_scores
	add column if not exists layout_version integer,
	add column if not exists course_version integer;

alter table public.daily_mission_run_log
	add column if not exists corals_started integer not null default 0;

alter table public.leaderboard_scores
	drop constraint if exists leaderboard_scores_unlimited_course;

alter table public.leaderboard_scores
	add constraint leaderboard_scores_unlimited_course check (
		challenge_id is not null
		or (
			(layout_version is null and course_version is null)
			or (layout_version = 7 and course_version = 26)
		)
	);

alter table public.leaderboard_scores
	add column if not exists unlimited_layout integer
		generated always as (coalesce(layout_version, 0)) stored,
	add column if not exists unlimited_course integer
		generated always as (coalesce(course_version, 0)) stored;

drop index if exists public.leaderboard_scores_unlimited_period;

create unique index if not exists leaderboard_scores_unlimited_course
	on public.leaderboard_scores (
		player_id, period, period_key, unlimited_layout, unlimited_course
	)
	where challenge_id is null;

alter table public.reefrun_release_config
	add column if not exists unlimited_course_cutover_at timestamptz;

create or replace function public.reefrun_unlimited_course_active()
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
			and cfg.unlimited_course_cutover_at is not null
			and pg_catalog.now() >= cfg.unlimited_course_cutover_at
	);
$fn$;

create or replace function public.reefrun_approve_unlimited_course_cutover(p_at timestamptz)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $fn$
declare
	v_utc timestamp := p_at at time zone 'UTC';
begin
	if p_at is null or p_at <= pg_catalog.now() then
		raise exception 'unlimited course cutover must be a future UTC instant';
	end if;
	if v_utc <> pg_catalog.date_trunc('day', v_utc) then
		raise exception 'unlimited course cutover must be 00:00 UTC';
	end if;
	if extract(isodow from v_utc) <> 1
		and v_utc <> pg_catalog.date_trunc('month', v_utc) then
		raise exception 'unlimited course cutover must be a UTC Monday or a UTC month start';
	end if;
	update public.reefrun_release_config
	set unlimited_course_cutover_at = p_at
	where id = 1;
	if not found then
		raise exception 'release config is missing';
	end if;
	return p_at;
end;
$fn$;

drop function if exists public.submit_leaderboard_score(integer, text);
drop function if exists public.submit_leaderboard_score(integer, text, text);
drop function if exists public.submit_leaderboard_score(integer, text, text, integer, integer);

create function public.submit_leaderboard_score(
	p_score integer,
	p_display_name text,
	p_run_id text default null,
	p_layout_version integer default null,
	p_course_version integer default null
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
	v_bonus integer := 0;
	v_active boolean := public.reefrun_unlimited_course_active();
	v_legacy boolean := p_layout_version is null and p_course_version is null;
	v_wide boolean := p_layout_version is not distinct from 7 and p_course_version is not distinct from 26;
begin
	uid := public.reefrun_require_user();
	if p_score is null or p_score <= 0 then
		return;
	end if;
	if v_active then
		if not v_wide then
			raise exception 'client_incompatible';
		end if;
	elsif not v_legacy then
		raise exception 'course pending';
	end if;
	if p_score > 57601 then
		raise exception 'score out of range';
	end if;
	if v_run <> '' then
		if pg_catalog.length(v_run) > 160 then
			raise exception 'score out of range';
		end if;
		select l.pipes, 8 * coalesce(l.corals_started, 0)
		into v_recorded, v_bonus
		from public.daily_mission_run_log as l
		where l.player_id = uid
			and l.run_id = v_run;
		if v_recorded is not null and p_score > v_recorded + v_bonus then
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

	insert into public.leaderboard_scores (
		player_id, display_name, score, period, period_key, layout_version, course_version
	)
	values (
		uid, clean_name, p_score, 'weekly', week_key,
		case when v_wide then 7 else null end,
		case when v_wide then 26 else null end
	)
	on conflict (player_id, period, period_key, unlimited_layout, unlimited_course)
		where challenge_id is null
	do update set
		display_name = excluded.display_name,
		score = greatest(public.leaderboard_scores.score, excluded.score);

	insert into public.leaderboard_scores (
		player_id, display_name, score, period, period_key, layout_version, course_version
	)
	values (
		uid, clean_name, p_score, 'monthly', month_key,
		case when v_wide then 7 else null end,
		case when v_wide then 26 else null end
	)
	on conflict (player_id, period, period_key, unlimited_layout, unlimited_course)
		where challenge_id is null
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
	v_active boolean := public.reefrun_unlimited_course_active();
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
			or (
				p_period in ('weekly', 'monthly')
				and ls.challenge_id is null
				and (
					(not v_active and ls.layout_version is null and ls.course_version is null)
					or (v_active and ls.layout_version = 7 and ls.course_version = 26)
				)
			)
		)
	order by ls.score desc, ls.created_at asc
	limit 10;
end;
$fn$;

revoke all on function public.reefrun_unlimited_course_active() from public, anon, authenticated;
revoke all on function public.reefrun_approve_unlimited_course_cutover(timestamptz) from public, anon, authenticated;
revoke all on function public.submit_leaderboard_score(integer, text, text, integer, integer) from public, anon;
grant execute on function public.submit_leaderboard_score(integer, text, text, integer, integer) to authenticated;
revoke all on function public.get_leaderboard(text) from public, anon;
grant execute on function public.get_leaderboard(text) to authenticated;

commit;
