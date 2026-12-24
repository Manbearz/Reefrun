-- NOT APPLIED. Needs approval before it runs against production.
--
-- Why: Coral Caverns adds up to 8 score points that are not pipes
-- (EventRotation.CORAL_SCORE_POINTS). submit_leaderboard_score compares the
-- score with the pipes in daily_mission_run_log, so every Unlimited run that
-- reaches a cavern is refused with "score exceeds recorded run", and the client
-- then drops that weekly and monthly score.
--
-- Change: allow 8 extra points for each cavern the recorded run started.
-- Nothing else in the function, its grants, or any table or row changes.

begin;

create or replace function public.submit_leaderboard_score(p_score integer, p_display_name text, p_run_id text default null::text)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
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
$function$;

commit;
