-- ReefRun production preflight. Read only. Run this in the Supabase SQL editor
-- before the backup and before production_release_migration.sql.
-- It does not create, replace, grant, or delete anything.
-- Do not add a query that reads cron.job. That relation is not installed.

select current_setting('server_version') as server_version,
	current_setting('server_version_num') as server_version_num,
	current_setting('server_version_num')::integer / 10000 as major_version;

select check_name, ok, detail
from (
	values
		('tables',
			to_regclass('public.daily_challenges') is not null
				and to_regclass('public.daily_attempts') is not null
				and to_regclass('public.leaderboard_scores') is not null
				and to_regclass('public.profiles') is not null,
			'daily_challenges, daily_attempts, leaderboard_scores, profiles'),
		('profiles_cascade',
			exists (
				select 1
				from pg_constraint
				where conrelid = 'public.profiles'::regclass
					and contype = 'f'
					and confdeltype = 'c'
					and pg_get_constraintdef(oid) ilike '%auth.users%'
			),
			'profiles references auth.users on delete cascade'),
		('attempt_unique',
			exists (
				select 1
				from pg_constraint
				where conrelid = 'public.daily_attempts'::regclass
					and contype = 'u'
					and pg_get_constraintdef(oid) ilike '%player_id%'
					and pg_get_constraintdef(oid) ilike '%challenge_id%'
					and pg_get_constraintdef(oid) ilike '%idempotency_key%'
			),
			'(player_id, challenge_id, idempotency_key)'),
		('daily_index',
			to_regclass('public.leaderboard_scores_daily_period') is not null
				or to_regclass('public.leaderboard_scores_daily_challenge') is not null,
			coalesce(
				(select indexdef from pg_indexes where schemaname = 'public' and indexname = 'leaderboard_scores_daily_period'),
				(select indexdef from pg_indexes where schemaname = 'public' and indexname = 'leaderboard_scores_daily_challenge'),
				'missing'
			)),
		('unlimited_index',
			to_regclass('public.leaderboard_scores_unlimited_period') is not null,
			'leaderboard_scores_unlimited_period'),
		('mission_recorder',
			to_regprocedure('public.record_unlimited_mission_run(text, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer)') is not null
				and to_regclass('public.daily_mission_run_log') is not null,
			'twelve-argument recorder and daily_mission_run_log'),
		('live_functions',
			to_regprocedure('public.reefrun_daily_seed(text, integer)') is not null
				and to_regprocedure('public.reefrun_publish_today()') is not null
				and to_regprocedure('public.claim_daily_attempt(uuid)') is not null
				and to_regprocedure('public.finalize_daily_attempt(uuid, integer, text)') is not null,
			'seed, publish, one-argument claim, finalize'),
		('roles',
			exists (select 1 from pg_roles where rolname = 'anon')
				and exists (select 1 from pg_roles where rolname = 'authenticated'),
			'anon and authenticated'),
		('pgcrypto',
			to_regprocedure('extensions.digest(bytea, text)') is not null
				or to_regprocedure('public.digest(bytea, text)') is not null,
			coalesce(
				to_regprocedure('extensions.digest(bytea, text)')::text,
				to_regprocedure('public.digest(bytea, text)')::text,
				'missing'
			)),
		('extensions_present',
			exists (select 1 from pg_extension where extname = 'pgcrypto'),
			coalesce((select n.nspname::text from pg_extension e join pg_namespace n on n.oid = e.extnamespace where e.extname = 'pgcrypto'), 'not installed')),
		('no_cron',
			not exists (select 1 from pg_extension where extname in ('pg_cron', 'pg_net')),
			'pg_cron and pg_net stay uninstalled'),
		('ghost_shape',
			to_regclass('public.ghost_runs') is null
				or exists (
					select 1 from information_schema.columns
					where table_schema = 'public' and table_name = 'ghost_runs' and column_name = 'client_run_id'
				),
			'absent, or already has client_run_id')
) as checks(check_name, ok, detail)
order by check_name;
