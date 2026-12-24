-- Isolated assertions for the layout 7 Daily cutover, event ghosts, and the
-- Unlimited course leaderboard. Not for production.

do $assert$
declare
	v_today date := public.reefrun_eastern_date();
	v_today_text text := pg_catalog.to_char(v_today, 'YYYY-MM-DD');
	v_tomorrow date := v_today + 1;
	v_id text;
	v_seed bigint;
	v_claim record;
	v_attempts integer;
	v_reason text;
	v_score integer;
	v_rows integer;
	v_ghost jsonb;
	v_holds integer[];
	v_layout integer;
	v_course integer;
	v_week text := pg_catalog.to_char(pg_catalog.date_trunc('week', pg_catalog.timezone('utc', pg_catalog.now())), 'YYYY-MM-DD');
	v_month text := pg_catalog.to_char(pg_catalog.timezone('utc', pg_catalog.now()), 'YYYY-MM');
	v_monday timestamptz;
begin
	-- Published layout 5 stays published, and its seed stays the deterministic seed.
	select c.challenge_id, c.course_seed
	into v_id, v_seed
	from public.daily_challenges as c
	where c.challenge_date = v_today;
	if v_id is distinct from ('daily:' || v_today_text || ':cv1:pv1:lv5') then
		raise exception 'today left layout 5: %', v_id;
	end if;
	if v_seed is distinct from public.reefrun_daily_seed(v_today_text, 1) then
		raise exception 'published seed changed';
	end if;
	if public.reefrun_challenge_id_for(v_tomorrow) like '%:lv6' then
		raise exception 'publisher emitted layout 6';
	end if;
	if public.reefrun_challenge_id_for(v_tomorrow) is distinct from ('daily:' || pg_catalog.to_char(v_tomorrow, 'YYYY-MM-DD') || ':cv1:pv1:lv5') then
		raise exception 'tomorrow left layout 5 before approval: %', public.reefrun_challenge_id_for(v_tomorrow);
	end if;

	perform set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', false);
	select * into v_claim from public.claim_daily_attempt('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1'::uuid, 7, false);
	if v_claim.reason is distinct from 'client_incompatible' or v_claim.attempt_id is not null then
		raise exception 'layout 7 claim was not rejected on the layout 5 board';
	end if;
	select count(*) into v_attempts
	from public.daily_attempts
	where player_id = '11111111-1111-4111-8111-111111111111';
	if v_attempts <> 0 then
		raise exception 'incompatible claim consumed an attempt';
	end if;

	select * into v_claim from public.claim_daily_attempt('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2'::uuid, 5, false);
	if v_claim.attempt_id is null or v_claim.challenge_id is distinct from v_id then
		raise exception 'layout 5 claim failed: %', v_claim.reason;
	end if;
	perform public.start_daily_attempt(v_claim.attempt_id);
	select * into v_claim from public.claim_daily_attempt('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3'::uuid, 5, false);
	perform public.start_daily_attempt(v_claim.attempt_id);
	select * into v_claim from public.claim_daily_attempt('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa4'::uuid, 5, false);
	perform public.start_daily_attempt(v_claim.attempt_id);
	select * into v_claim from public.claim_daily_attempt('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa5'::uuid, 5, false);
	if v_claim.attempt_id is not null then
		raise exception 'fourth Daily attempt was accepted';
	end if;
	select count(*) into v_attempts
	from public.daily_attempts as a
	where a.player_id = '11111111-1111-4111-8111-111111111111'
		and a.started_at is not null;
	if v_attempts <> 3 then
		raise exception 'started attempts %', v_attempts;
	end if;

	-- Approving a future date publishes layout 7 only for a day that is not already published.
	update public.reefrun_release_config
	set events_cutover_date = v_tomorrow,
		layout_version = 7
	where id = 1;
	if public.reefrun_challenge_id_for(v_tomorrow) is distinct from ('daily:' || pg_catalog.to_char(v_tomorrow, 'YYYY-MM-DD') || ':cv1:pv1:lv7') then
		raise exception 'approved publisher did not emit layout 7';
	end if;
	if public.reefrun_challenge_id_for(v_tomorrow) like '%:lv6' then
		raise exception 'approved publisher emitted layout 6';
	end if;
	select c.challenge_id into v_id
	from public.daily_challenges as c
	where c.challenge_date = v_today;
	if v_id is distinct from ('daily:' || v_today_text || ':cv1:pv1:lv5') then
		raise exception 'approval rewrote today';
	end if;

	-- Layout 5 ghosts still record and read back.
	perform set_config('reefrun.uid', '22222222-2222-4222-8222-222222222222', false);
	v_ghost := public.submit_ghost_run(
		'layout5-run-01',
		'daily:' || v_today_text || ':cv1:pv1:lv5',
		public.reefrun_daily_seed(v_today_text, 1),
		1, 1, 5, 'FIVE', 0, -1, array[0, 12, 30], 40, 2
	);
	if coalesce(v_ghost->>'ok', '') <> 'true' then
		raise exception 'layout 5 ghost rejected: %', v_ghost;
	end if;
	perform set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', false);
	select count(*) into v_rows
	from public.get_ghost_runs('daily:' || v_today_text || ':cv1:pv1:lv5', public.reefrun_daily_seed(v_today_text, 1), 1, 1, 5);
	if v_rows <> 1 then
		raise exception 'layout 5 ghost was not retrieved';
	end if;

	-- Layout 6 and layout 7 ghosts keep separate course versions and hold spans.
	perform set_config('reefrun.uid', '22222222-2222-4222-8222-222222222222', false);
	v_ghost := public.submit_event_ghost_run(
		'layout6-run-01',
		'daily:' || v_today_text || ':cv1:pv1:lv6',
		public.reefrun_daily_seed(v_today_text, 1),
		25, 1, 6, 'SIX', 1, -1, array[0, 14], array[4, 9], 50, 3
	);
	if coalesce(v_ghost->>'ok', '') <> 'true' then
		raise exception 'layout 6 ghost rejected: %', v_ghost;
	end if;
	v_ghost := public.submit_event_ghost_run(
		'layout7-run-01',
		'daily:' || v_today_text || ':cv1:pv1:lv7',
		public.reefrun_daily_seed(v_today_text, 1),
		26, 1, 7, 'SEVEN', 1, -1, array[0, 16], array[6, 11], 55, 4
	);
	if coalesce(v_ghost->>'ok', '') <> 'true' then
		raise exception 'layout 7 ghost rejected: %', v_ghost;
	end if;
	v_ghost := public.submit_event_ghost_run(
		'layout7-bad-01',
		'daily:' || v_today_text || ':cv1:pv1:lv7',
		public.reefrun_daily_seed(v_today_text, 1),
		25, 1, 7, 'SEVEN', 1, -1, array[0, 16], array[6, 11], 55, 4
	);
	if coalesce(v_ghost->>'ok', '') = 'true' then
		raise exception 'layout 7 accepted course version 25';
	end if;
	v_ghost := public.submit_event_ghost_run(
		'layout6-bad-01',
		'daily:' || v_today_text || ':cv1:pv1:lv6',
		public.reefrun_daily_seed(v_today_text, 1),
		26, 1, 6, 'SIX', 1, -1, array[0, 14], array[4, 9], 50, 3
	);
	if coalesce(v_ghost->>'ok', '') = 'true' then
		raise exception 'layout 6 accepted course version 26';
	end if;
	v_ghost := public.submit_ghost_run(
		'layout5-bad-01',
		'daily:' || v_today_text || ':cv1:pv1:lv7',
		public.reefrun_daily_seed(v_today_text, 1),
		1, 1, 5, 'FIVE', 0, -1, array[0, 12], 40, 2
	);
	if coalesce(v_ghost->>'ok', '') = 'true' then
		raise exception 'legacy ghost function accepted a layout 7 id';
	end if;

	perform set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', false);
	select g.hold_spans, g.layout_version, g.course_version
	into v_holds, v_layout, v_course
	from public.get_event_ghost_runs('daily:' || v_today_text || ':cv1:pv1:lv6', public.reefrun_daily_seed(v_today_text, 1), 25, 1) as g;
	if v_holds is distinct from array[4, 9] or v_layout <> 6 or v_course <> 25 then
		raise exception 'layout 6 hold spans did not round trip';
	end if;
	select count(*) into v_rows
	from public.get_event_ghost_runs('daily:' || v_today_text || ':cv1:pv1:lv6', public.reefrun_daily_seed(v_today_text, 1), 26, 1);
	if v_rows <> 0 then
		raise exception 'layout 6 fetch returned a version 26 row';
	end if;
	select g.hold_spans, g.layout_version, g.course_version
	into v_holds, v_layout, v_course
	from public.get_event_ghost_runs('daily:' || v_today_text || ':cv1:pv1:lv7', public.reefrun_daily_seed(v_today_text, 1), 26, 1) as g;
	if v_holds is distinct from array[6, 11] or v_layout <> 7 or v_course <> 26 then
		raise exception 'layout 7 hold spans did not round trip';
	end if;
	select count(*) into v_rows
	from public.get_event_ghost_runs('daily:' || v_today_text || ':cv1:pv1:lv7', public.reefrun_daily_seed(v_today_text, 1), 25, 1);
	if v_rows <> 0 then
		raise exception 'layout 7 fetch returned a version 25 row';
	end if;

	-- Unlimited board stays on legacy scores until the cutover instant.
	perform set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', false);
	insert into public.daily_mission_run_log (player_id, run_id, pipes, corals_started)
	values ('11111111-1111-4111-8111-111111111111', 'legacy-run', 10, 1);
	perform public.submit_leaderboard_score(18, 'LEGACY', 'legacy-run');
	begin
		perform public.submit_leaderboard_score(18, 'WIDE', 'legacy-run', 7, 26);
		raise exception 'wide score entered the legacy board';
	exception
		when others then
			if sqlerrm <> 'course pending' then
				raise;
			end if;
	end;
	select ls.score into v_score
	from public.get_leaderboard('weekly') as ls
	where ls.display_name = 'LEGACY';
	if v_score is distinct from 18 then
		raise exception 'legacy weekly score missing before cutover';
	end if;
	begin
		perform public.submit_leaderboard_score(19, 'LEGACY', 'legacy-run');
		raise exception 'coral allowance was not applied';
	exception
		when others then
			if sqlerrm <> 'score exceeds recorded run' then
				raise;
			end if;
	end;

	insert into public.leaderboard_scores (player_id, display_name, score, period, period_key)
	values ('22222222-2222-4222-8222-222222222222', 'HIST', 40, 'weekly', '2020-01-06');

	v_monday := pg_catalog.date_trunc('week', pg_catalog.timezone('utc', pg_catalog.now()) + interval '7 days') at time zone 'UTC';
	perform public.reefrun_approve_unlimited_course_cutover(v_monday);
	update public.reefrun_release_config
	set unlimited_course_cutover_at = pg_catalog.now() - interval '1 minute'
	where id = 1;

	begin
		perform public.submit_leaderboard_score(12, 'OLD', null);
		raise exception 'outdated client submitted after the cutover';
	exception
		when others then
			if sqlerrm <> 'client_incompatible' then
				raise;
			end if;
	end;
	perform set_config('reefrun.uid', '22222222-2222-4222-8222-222222222222', false);
	insert into public.daily_mission_run_log (player_id, run_id, pipes, corals_started)
	values ('22222222-2222-4222-8222-222222222222', 'wide-run', 9, 1);
	perform public.submit_leaderboard_score(17, 'WIDE', 'wide-run', 7, 26);
	select count(*) into v_rows from public.get_leaderboard('weekly') as ls where ls.display_name = 'LEGACY';
	if v_rows <> 0 then
		raise exception 'legacy score remained on the active weekly board';
	end if;
	select ls.score into v_score from public.get_leaderboard('weekly') as ls where ls.display_name = 'WIDE';
	if v_score is distinct from 17 then
		raise exception 'wide weekly score missing after cutover';
	end if;
	select count(*) into v_rows
	from public.leaderboard_scores
	where display_name = 'LEGACY' and period = 'weekly' and period_key = v_week and layout_version is null;
	if v_rows <> 1 then
		raise exception 'legacy weekly row was not preserved';
	end if;
	select count(*) into v_rows
	from public.leaderboard_scores
	where display_name = 'HIST' and period_key = '2020-01-06' and score = 40;
	if v_rows <> 1 then
		raise exception 'historical weekly row was not preserved';
	end if;
	select count(*) into v_rows
	from public.leaderboard_scores
	where display_name = 'WIDE' and period = 'monthly' and period_key = v_month and layout_version = 7 and course_version = 26;
	if v_rows <> 1 then
		raise exception 'wide monthly row missing';
	end if;
end
$assert$;

select 'ISOLATED LAYOUT7 PASSED' as result;
