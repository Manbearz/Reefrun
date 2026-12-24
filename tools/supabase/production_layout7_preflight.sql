-- Read-only snapshot for the layout 7 compatibility migrations.
-- One result row. Aggregates only. No player ids, names, or tokens.

select jsonb_build_object(
	'server_version', current_setting('server_version'),
	'release_config', (select to_jsonb(cfg) from public.reefrun_release_config as cfg where cfg.id = 1),
	'today_challenges', (
		select coalesce(jsonb_agg(jsonb_build_object(
			'challenge_id', challenge_id,
			'course_seed', course_seed,
			'course_version', course_version,
			'physics_version', physics_version
		) order by challenge_id), '[]'::jsonb)
		from public.daily_challenges
		where challenge_date = (timezone('America/New_York', now()))::date
	),
	'published', (
		select jsonb_build_object(
			'total', count(*),
			'lv5', count(*) filter (where challenge_id like '%:lv5'),
			'lv6', count(*) filter (where challenge_id like '%:lv6'),
			'lv7', count(*) filter (where challenge_id like '%:lv7'),
			'unversioned', count(*) filter (where challenge_id not like '%:lv%')
		)
		from public.daily_challenges
	),
	'attempts', (select count(*) from public.daily_attempts),
	'profiles', (
		select jsonb_build_object(
			'count', count(*),
			'mission_reward_coins', coalesce(sum(mission_reward_coins), 0),
			'share_reward_coins', coalesce(sum(share_reward_coins), 0)
		)
		from public.profiles
	),
	'missions', (
		select jsonb_build_object(
			'definitions', count(*),
			'enabled', count(*) filter (where enabled),
			'missions_1_90', count(*) filter (where id between 1 and 90),
			'missions_91_131', count(*) filter (where id between 91 and 131),
			'reward_5', count(*) filter (where reward = 5),
			'reward_10', count(*) filter (where reward = 10),
			'reward_20', count(*) filter (where reward = 20),
			'other_reward', count(*) filter (where reward not in (5, 10, 20)),
			'fingerprint_1_90', (
				select md5(string_agg(id::text || ':' || reward::text || ':' || enabled::text || ':' || goal::text || ':' || rule, ',' order by id))
				from public.mission_definitions
				where id between 1 and 90
			)
		)
		from public.mission_definitions
	),
	'mission_progress_rows', (select count(*) from public.daily_mission_progress),
	'mission_claims', (select count(*) from public.daily_mission_claims),
	'mission_runs', (select count(*) from public.daily_mission_run_log),
	'today_mission_set', (
		select jsonb_build_object('easy_id', easy_id, 'medium_id', medium_id, 'hard_id', hard_id)
		from public.daily_mission_sets
		where mission_date = (timezone('America/New_York', now()))::date
	),
	'leaderboard', (
		select jsonb_build_object(
			'rows', count(*),
			'unlimited_weekly', count(*) filter (where challenge_id is null and period = 'weekly'),
			'unlimited_monthly', count(*) filter (where challenge_id is null and period = 'monthly'),
			'daily_rows', count(*) filter (where challenge_id is not null),
			'score_sum', coalesce(sum(score), 0)
		)
		from public.leaderboard_scores
	),
	'duplicate_unlimited_keys', (
		select count(*)
		from (
			select player_id, period, period_key
			from public.leaderboard_scores
			where challenge_id is null
			group by player_id, period, period_key
			having count(*) > 1
		) as d
	),
	'ghosts', (
		select jsonb_build_object(
			'rows', count(*),
			'course_1', count(*) filter (where course_version = 1),
			'course_25', count(*) filter (where course_version = 25),
			'course_26', count(*) filter (where course_version = 26)
		)
		from public.ghost_runs
	),
	'functions', (
		select coalesce(jsonb_agg(jsonb_build_object(
			'name', p.proname,
			'args', pg_get_function_identity_arguments(p.oid)
		) order by p.proname, pg_get_function_identity_arguments(p.oid)), '[]'::jsonb)
		from pg_proc as p
		join pg_namespace as n on n.oid = p.pronamespace
		where n.nspname = 'public'
			and p.proname in (
				'claim_daily_attempt',
				'record_unlimited_mission_run',
				'submit_leaderboard_score',
				'get_leaderboard',
				'submit_ghost_run',
				'get_ghost_runs',
				'submit_event_ghost_run',
				'get_event_ghost_runs',
				'finalize_daily_attempt'
			)
	),
	'columns', (
		select coalesce(jsonb_agg(table_name || '.' || column_name order by table_name, column_name), '[]'::jsonb)
		from information_schema.columns
		where table_schema = 'public'
			and table_name in ('leaderboard_scores', 'daily_mission_run_log', 'ghost_runs', 'reefrun_release_config')
			and column_name in (
				'layout_version', 'course_version', 'hold_spans', 'corals_started',
				'events_cutover_date', 'unlimited_course_cutover_at', 'layout_cutover_date'
			)
	),
	'leaderboard_indexes', (
		select coalesce(jsonb_agg(indexname order by indexname), '[]'::jsonb)
		from pg_indexes
		where schemaname = 'public' and tablename = 'leaderboard_scores'
	)
) as snapshot;
