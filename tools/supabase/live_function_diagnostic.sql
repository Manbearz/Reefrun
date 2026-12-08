-- ReefRun focused live diagnostic. Read-only.
-- Run each section by itself. Return every grid.
-- Privilege words inside quotes are catalog labels, not statements.
-- This file does not change rows, functions, policies, or privileges.
-- It does not read player rows, sessions, or keys.

-- ---------------------------------------------------------------------------
-- Section 1. Any ghost-like relation, in any non-system schema
-- ---------------------------------------------------------------------------
select
	n.nspname as schema_name,
	c.relname as relation_name,
	c.relkind as kind,
	c.relrowsecurity as rls_enabled
from pg_class as c
join pg_namespace as n on n.oid = c.relnamespace
where c.relkind in ('r', 'p', 'v', 'm', 'f')
	and n.nspname not in ('pg_catalog', 'information_schema')
	and (
		c.relname ilike '%ghost%'
		or c.relname ilike '%replay%'
		or c.relname ilike '%flap%'
	)
order by n.nspname, c.relname;

-- ---------------------------------------------------------------------------
-- Section 2. Columns that would belong to a ghost replay, any schema
-- ---------------------------------------------------------------------------
select
	c.table_schema,
	c.table_name,
	c.column_name,
	c.data_type
from information_schema.columns as c
where c.table_schema not in ('pg_catalog', 'information_schema')
	and c.column_name in ('flap_ticks', 'death_tick', 'client_run_id', 'run_id')
order by c.table_schema, c.table_name, c.column_name;

-- ---------------------------------------------------------------------------
-- Section 3. Mission run identity, primary keys and unique constraints
-- ---------------------------------------------------------------------------
select
	n.nspname as schema_name,
	r.relname as table_name,
	con.conname as constraint_name,
	case con.contype
		when 'p' then 'primary'
		when 'u' then 'unique'
		else con.contype::text
	end as constraint_type,
	pg_get_constraintdef(con.oid) as definition
from pg_constraint as con
join pg_class as r on r.oid = con.conrelid
join pg_namespace as n on n.oid = r.relnamespace
where n.nspname not in ('pg_catalog', 'information_schema')
	and con.contype in ('p', 'u')
	and pg_get_constraintdef(con.oid) ilike '%run_id%'
order by n.nspname, r.relname, con.conname;

-- ---------------------------------------------------------------------------
-- Section 4. Effective table privileges for the daily course and ghost names
-- has_*_privilege is effective access. is_grantable is only the grant option.
-- ---------------------------------------------------------------------------
select
	n.nspname as schema_name,
	c.relname as table_name,
	role_name,
	has_table_privilege(role_name, c.oid, 'select') as effective_select,
	has_table_privilege(role_name, c.oid, 'insert') as effective_insert,
	has_table_privilege(role_name, c.oid, 'update') as effective_update,
	has_table_privilege(role_name, c.oid, 'delete') as effective_delete
from pg_class as c
join pg_namespace as n on n.oid = c.relnamespace
cross join (values ('public'), ('anon'), ('authenticated')) as roles(role_name)
where c.relkind in ('r', 'p', 'v', 'm')
	and n.nspname = 'public'
	and c.relname in ('daily_challenges', 'daily_attempts', 'leaderboard_scores', 'ghost_runs', 'profiles')
order by c.relname, role_name;

-- ---------------------------------------------------------------------------
-- Section 5. daily_challenges column access, separate from the grant option
-- ---------------------------------------------------------------------------
select
	a.attname as column_name,
	role_name,
	has_column_privilege(role_name, a.attrelid, a.attnum, 'select') as effective_select,
	has_column_privilege(role_name, a.attrelid, a.attnum, 'insert') as effective_insert,
	has_column_privilege(role_name, a.attrelid, a.attnum, 'update') as effective_update,
	exists (
		select 1
		from information_schema.column_privileges as g
		where g.table_schema = 'public'
			and g.table_name = 'daily_challenges'
			and g.column_name = a.attname
			and g.grantee = role_name
			and g.is_grantable = 'YES'
	) as grant_option
from pg_attribute as a
cross join (values ('public'), ('anon'), ('authenticated')) as roles(role_name)
where a.attrelid = 'public.daily_challenges'::regclass
	and a.attnum > 0
	and not a.attisdropped
order by a.attnum, role_name;

-- ---------------------------------------------------------------------------
-- Section 6. Policies on daily_challenges
-- ---------------------------------------------------------------------------
select
	pol.policyname as policy_name,
	pol.cmd as command,
	pol.roles as roles,
	pol.qual as using_expression,
	pol.with_check as check_expression
from pg_policies as pol
where pol.schemaname = 'public'
	and pol.tablename = 'daily_challenges'
order by pol.policyname;

-- ---------------------------------------------------------------------------
-- Section 7. Leaderboard indexes
-- ---------------------------------------------------------------------------
select
	i.indexname as index_name,
	i.indexdef as definition
from pg_indexes as i
where i.schemaname = 'public'
	and i.tablename = 'leaderboard_scores'
order by i.indexname;

-- ---------------------------------------------------------------------------
-- Section 8. Foreign keys that reference auth.users or public.profiles
-- ---------------------------------------------------------------------------
select
	n.nspname as schema_name,
	r.relname as table_name,
	con.conname as constraint_name,
	pg_get_constraintdef(con.oid) as definition
from pg_constraint as con
join pg_class as r on r.oid = con.conrelid
join pg_namespace as n on n.oid = r.relnamespace
where con.contype = 'f'
	and (
		pg_get_constraintdef(con.oid) ilike '%auth.users%'
		or pg_get_constraintdef(con.oid) ilike '%public.profiles%'
		or pg_get_constraintdef(con.oid) ilike '%profiles%'
	)
order by n.nspname, r.relname, con.conname;

-- ---------------------------------------------------------------------------
-- Section 9. Storage catalog columns, no stored files
-- ---------------------------------------------------------------------------
select
	n.nspname as schema_name,
	c.relname as relation_name,
	a.attname as column_name,
	format_type(a.atttypid, a.atttypmod) as data_type
from pg_attribute as a
join pg_class as c on c.oid = a.attrelid
join pg_namespace as n on n.oid = c.relnamespace
where n.nspname = 'storage'
	and c.relname in ('objects', 'buckets')
	and a.attnum > 0
	and not a.attisdropped
order by c.relname, a.attnum;

-- ---------------------------------------------------------------------------
-- Section 10. Installed scheduler and network extensions
-- ---------------------------------------------------------------------------
select
	e.extname as extension_name,
	e.extversion as version,
	n.nspname as schema_name
from pg_extension as e
join pg_namespace as n on n.oid = e.extnamespace
where e.extname in ('pg_cron', 'pg_net')
order by e.extname;

-- ---------------------------------------------------------------------------
-- Section 11. Scheduler relations, if a cron schema exists
-- ---------------------------------------------------------------------------
select
	n.nspname as schema_name,
	c.relname as relation_name,
	c.relkind as kind
from pg_class as c
join pg_namespace as n on n.oid = c.relnamespace
where n.nspname = 'cron'
order by c.relname;

-- ---------------------------------------------------------------------------
-- Section 12. Triggers on public tables and auth.users
-- ---------------------------------------------------------------------------
select
	n.nspname as schema_name,
	c.relname as table_name,
	t.tgname as trigger_name,
	not t.tgisinternal as user_trigger,
	pg_get_triggerdef(t.oid) as definition
from pg_trigger as t
join pg_class as c on c.oid = t.tgrelid
join pg_namespace as n on n.oid = c.relnamespace
where not t.tgisinternal
	and (
		n.nspname = 'public'
		or (n.nspname = 'auth' and c.relname = 'users')
	)
order by n.nspname, c.relname, t.tgname;

-- ---------------------------------------------------------------------------
-- Section 13. Relevant function security and effective execute rights
-- ---------------------------------------------------------------------------
select
	p.proname as function_name,
	pg_get_function_identity_arguments(p.oid) as arguments,
	pg_get_userbyid(p.proowner) as owner,
	p.prosecdef as security_definer,
	coalesce(array_to_string(p.proconfig, ', '), '') as config,
	has_function_privilege('public', p.oid, 'execute') as public_execute,
	has_function_privilege('anon', p.oid, 'execute') as anon_execute,
	has_function_privilege('authenticated', p.oid, 'execute') as authenticated_execute,
	coalesce(p.proacl::text, 'default') as acl
from pg_proc as p
join pg_namespace as n on n.oid = p.pronamespace
where n.nspname = 'public'
	and p.prokind = 'f'
	and (
		p.proname in (
			'reefrun_publish_today',
			'get_daily_challenge',
			'claim_daily_attempt',
			'start_daily_attempt',
			'finalize_daily_attempt',
			'get_daily_attempt_status',
			'reefrun_limit_daily_attempts',
			'submit_leaderboard_score',
			'get_leaderboard',
			'record_unlimited_mission_run',
			'claim_daily_mission',
			'get_daily_missions',
			'reefrun_daily_mission_board',
			'reefrun_mission_snapshot',
			'reefrun_ensure_daily_mission_set',
			'handle_new_user',
			'set_updated_at',
			'ensure_referral_code',
			'sync_share_progress',
			'get_share_reward_status'
		)
		or p.proname ilike '%ghost%'
		or p.proname ilike '%referral%'
		or p.proname ilike '%share_reward%'
	)
order by p.proname, arguments;

-- ---------------------------------------------------------------------------
-- Section 14. Definitions for those same functions
-- Return this grid. It is the review the migration is waiting on.
-- ---------------------------------------------------------------------------
select
	p.proname as function_name,
	pg_get_function_identity_arguments(p.oid) as arguments,
	pg_get_functiondef(p.oid) as definition
from pg_proc as p
join pg_namespace as n on n.oid = p.pronamespace
where n.nspname = 'public'
	and p.prokind = 'f'
	and (
		p.proname in (
			'reefrun_publish_today',
			'get_daily_challenge',
			'claim_daily_attempt',
			'start_daily_attempt',
			'finalize_daily_attempt',
			'get_daily_attempt_status',
			'reefrun_limit_daily_attempts',
			'submit_leaderboard_score',
			'get_leaderboard',
			'record_unlimited_mission_run',
			'claim_daily_mission',
			'get_daily_missions',
			'reefrun_daily_mission_board',
			'reefrun_mission_snapshot',
			'reefrun_ensure_daily_mission_set',
			'handle_new_user',
			'set_updated_at',
			'ensure_referral_code',
			'sync_share_progress',
			'get_share_reward_status'
		)
		or p.proname ilike '%ghost%'
		or p.proname ilike '%referral%'
		or p.proname ilike '%share_reward%'
	)
order by p.proname, arguments;

-- ---------------------------------------------------------------------------
-- Section 15. Scheduled jobs
-- Run this only when section 10 shows pg_cron.
-- If the extension is absent, skip this section.
-- A missing relation here changes nothing.
-- ---------------------------------------------------------------------------
select
	jobid,
	schedule,
	jobname,
	command
from cron.job
order by jobid;
