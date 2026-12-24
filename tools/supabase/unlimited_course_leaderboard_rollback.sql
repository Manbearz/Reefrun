-- Roll the Unlimited course leaderboard back to the pre-migration board.
-- NOT APPLIED. Do not run this against production unless the Unlimited
-- leaderboard migration must be undone.
--
-- Safe only while the Unlimited cutover is unset and every Unlimited row is
-- still on the legacy board, with a null layout and course version. The
-- rollback keeps every score row. It restores the three-argument submit that
-- allows 8 points per started Coral Cavern, the previous weekly and monthly
-- unique index, and the previous get_leaderboard filter.
--
-- Refuse if a layout 7 score exists or the cutover timestamp is set. Those
-- rows cannot share the old unique key with a legacy score for the same
-- player and period.

begin;

do $guard$
declare
	v_cutover boolean := false;
	v_wide boolean := false;
begin
	if exists (
		select 1
		from information_schema.columns
		where table_schema = 'public'
			and table_name = 'reefrun_release_config'
			and column_name = 'unlimited_course_cutover_at'
	) then
		execute 'select exists (select 1 from public.reefrun_release_config where id = 1 and unlimited_course_cutover_at is not null)'
			into v_cutover;
	end if;
	if v_cutover then
		raise exception 'rollback refused: unlimited course cutover is set';
	end if;
	if exists (
		select 1
		from information_schema.columns
		where table_schema = 'public'
			and table_name = 'leaderboard_scores'
			and column_name = 'layout_version'
	) then
		execute 'select exists (select 1 from public.leaderboard_scores where challenge_id is null and (layout_version is not null or course_version is not null))'
			into v_wide;
	end if;
	if v_wide then
		raise exception 'rollback refused: a layout 7 Unlimited score is stored';
	end if;
end
$guard$;

drop function if exists public.submit_leaderboard_score(integer, text, text, integer, integer);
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
	v_bonus integer := 0;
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

drop index if exists public.leaderboard_scores_unlimited_course;

create unique index if not exists leaderboard_scores_unlimited_period
	on public.leaderboard_scores (player_id, period, period_key)
	where challenge_id is null;

alter table public.leaderboard_scores
	drop constraint if exists leaderboard_scores_unlimited_course;

alter table public.leaderboard_scores
	drop column if exists unlimited_layout,
	drop column if exists unlimited_course,
	drop column if exists layout_version,
	drop column if exists course_version;

drop function if exists public.reefrun_approve_unlimited_course_cutover(timestamptz);
drop function if exists public.reefrun_unlimited_course_active();

alter table public.reefrun_release_config
	drop column if exists unlimited_course_cutover_at;

revoke all on function public.submit_leaderboard_score(integer, text, text) from public, anon;
grant execute on function public.submit_leaderboard_score(integer, text, text) to authenticated;
revoke all on function public.get_leaderboard(text) from public, anon;
grant execute on function public.get_leaderboard(text) to authenticated;

commit;
