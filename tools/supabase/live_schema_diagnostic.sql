-- ReefRun live schema diagnostic. Read-only.
-- Run each numbered section by itself in the Supabase SQL Editor.
-- The editor usually shows only the last result of a selection.
-- Return the result grid for every section. Do not include player rows.
-- This file does not change data, policies, privileges, or functions.

-- ---------------------------------------------------------------------------
-- Section 1. Server clock and Eastern date
-- ---------------------------------------------------------------------------
select
	current_setting('TimeZone') as database_timezone,
	now() as utc_now,
	timezone('America/New_York', now()) as eastern_now,
	(timezone('America/New_York', now()))::date as eastern_date;

-- ---------------------------------------------------------------------------
-- Section 2. Who can create objects in public
-- ---------------------------------------------------------------------------
select
	role_name,
	has_schema_privilege(role_name, 'public', 'create') as can_create_in_public
from (values ('public'), ('anon'), ('authenticated')) as roles(role_name)
order by role_name;

-- ---------------------------------------------------------------------------
-- Section 3. Public tables and row level security
-- ---------------------------------------------------------------------------
select
	c.relname as table_name,
	c.relrowsecurity as rls_enabled,
	c.relforcerowsecurity as rls_forced
from pg_class as c
join pg_namespace as n on n.oid = c.relnamespace
where n.nspname = 'public'
	and c.relkind = 'r'
order by c.relname;

-- ---------------------------------------------------------------------------
-- Section 4. Public columns
-- ---------------------------------------------------------------------------
select
	c.table_name,
	c.column_name,
	c.data_type,
	c.is_nullable,
	c.column_default
from information_schema.columns as c
where c.table_schema = 'public'
order by c.table_name, c.ordinal_position;

-- ---------------------------------------------------------------------------
-- Section 5. Constraints
-- ---------------------------------------------------------------------------
select
	r.relname as table_name,
	con.conname as constraint_name,
	case con.contype
		when 'p' then 'primary'
		when 'u' then 'unique'
		when 'f' then 'foreign'
		when 'c' then 'check'
		else con.contype::text
	end as constraint_type,
	pg_get_constraintdef(con.oid) as definition
from pg_constraint as con
join pg_class as r on r.oid = con.conrelid
join pg_namespace as n on n.oid = r.relnamespace
where n.nspname = 'public'
order by r.relname, con.conname;

-- ---------------------------------------------------------------------------
-- Section 6. Indexes
-- ---------------------------------------------------------------------------
select
	i.tablename as table_name,
	i.indexname as index_name,
	i.indexdef as definition
from pg_indexes as i
where i.schemaname = 'public'
order by i.tablename, i.indexname;

-- ---------------------------------------------------------------------------
-- Section 7. Row level security policies
-- ---------------------------------------------------------------------------
select
	pol.tablename as table_name,
	pol.policyname as policy_name,
	pol.cmd as command,
	pol.roles as roles,
	pol.qual as using_expression,
	pol.with_check as check_expression
from pg_policies as pol
where pol.schemaname = 'public'
order by pol.tablename, pol.policyname;

-- ---------------------------------------------------------------------------
-- Section 8. Table privileges for public, anon, and authenticated
-- ---------------------------------------------------------------------------
select
	g.table_name,
	g.grantee,
	g.privilege_type,
	g.is_grantable
from information_schema.role_table_grants as g
where g.table_schema = 'public'
	and g.grantee in ('public', 'anon', 'authenticated')
order by g.table_name, g.grantee, g.privilege_type;

-- ---------------------------------------------------------------------------
-- Section 9. Column privileges for public, anon, and authenticated
-- ---------------------------------------------------------------------------
select
	g.table_name,
	g.column_name,
	g.grantee,
	g.privilege_type
from information_schema.column_privileges as g
where g.table_schema = 'public'
	and g.grantee in ('public', 'anon', 'authenticated')
order by g.table_name, g.column_name, g.grantee, g.privilege_type;

-- ---------------------------------------------------------------------------
-- Section 10. Release decision checks
-- ---------------------------------------------------------------------------
select 'daily_layout_column' as check_name,
	case
		when exists (
			select 1
			from information_schema.columns as c
			where c.table_schema = 'public'
				and c.table_name = 'daily_challenges'
				and c.column_name in ('dive_layout_version', 'layout_version')
		) then 'present'
		else 'absent'
	end as status,
	'absent is expected before a layout split' as detail
union all
select 'daily_attempt_unique',
	coalesce((
		select string_agg(pg_get_constraintdef(con.oid), ' | ')
		from pg_constraint as con
		join pg_class as r on r.oid = con.conrelid
		join pg_namespace as n on n.oid = r.relnamespace
		where n.nspname = 'public'
			and r.relname = 'daily_attempts'
			and con.contype in ('u', 'p')
	), 'none'),
	'compare with player_id, challenge_id, idempotency_key'
union all
select 'ghost_relations',
	coalesce((
		select string_agg(n.nspname || '.' || c.relname || ' kind=' || c.relkind::text, ' | ' order by n.nspname, c.relname)
		from pg_class as c
		join pg_namespace as n on n.oid = c.relnamespace
		where c.relkind in ('r', 'p', 'v', 'm', 'f')
			and n.nspname not in ('pg_catalog', 'information_schema')
			and c.relname ilike '%ghost%'
	), 'none'),
	'none means no ghost relation outside the system catalogs'
union all
select 'mission_run_unique',
	coalesce((
		select string_agg(
			r.relname || ' ' ||
			case con.contype when 'p' then 'primary' when 'u' then 'unique' else con.contype::text end ||
			' ' || pg_get_constraintdef(con.oid),
			' | '
		)
		from pg_constraint as con
		join pg_class as r on r.oid = con.conrelid
		join pg_namespace as n on n.oid = r.relnamespace
		where n.nspname = 'public'
			and con.contype in ('p', 'u')
			and pg_get_constraintdef(con.oid) ilike '%player_id%'
			and pg_get_constraintdef(con.oid) ilike '%run_id%'
	), 'none'),
	'primary keys and unique constraints both count, including daily_mission_run_log'
union all
select 'daily_mission_run_log_key',
	coalesce((
		select string_agg(
			case con.contype when 'p' then 'primary' when 'u' then 'unique' else con.contype::text end ||
			' ' || pg_get_constraintdef(con.oid),
			' | '
		)
		from pg_constraint as con
		join pg_class as r on r.oid = con.conrelid
		join pg_namespace as n on n.oid = r.relnamespace
		where n.nspname = 'public'
			and r.relname = 'daily_mission_run_log'
			and con.contype in ('p', 'u')
	), 'none'),
	'expected primary key (player_id, run_id)'
union all
select 'record_mission_overloads',
	count(*)::text,
	coalesce(string_agg(pg_get_function_identity_arguments(p.oid), ' || '), 'none')
from pg_proc as p
join pg_namespace as n on n.oid = p.pronamespace
where n.nspname = 'public'
	and p.proname = 'record_unlimited_mission_run'
union all
select 'finalize_daily_overloads',
	count(*)::text,
	coalesce(string_agg(pg_get_function_identity_arguments(p.oid), ' || '), 'none')
from pg_proc as p
join pg_namespace as n on n.oid = p.pronamespace
where n.nspname = 'public'
	and p.proname = 'finalize_daily_attempt'
union all
select 'legacy_function_names',
	count(*)::text,
	coalesce(string_agg(p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')', ' | '), 'none')
from pg_proc as p
join pg_namespace as n on n.oid = p.pronamespace
where n.nspname = 'public'
	and (
		p.proname in ('submit_score', 'submit_daily_score', 'record_mission_run', 'record_daily_mission_run')
		or p.proname like '%_old'
		or p.proname like 'legacy_%'
	);

-- ---------------------------------------------------------------------------
-- Section 11. Function signatures, security, and execute rights
-- ---------------------------------------------------------------------------
select
	p.proname as function_name,
	pg_get_function_identity_arguments(p.oid) as arguments,
	p.prosecdef as security_definer,
	coalesce(array_to_string(p.proconfig, ', '), '') as config,
	has_function_privilege('public', p.oid, 'execute') as public_execute,
	has_function_privilege('anon', p.oid, 'execute') as anon_execute,
	has_function_privilege('authenticated', p.oid, 'execute') as authenticated_execute
from pg_proc as p
join pg_namespace as n on n.oid = p.pronamespace
where n.nspname = 'public'
	and p.prokind = 'f'
order by p.proname, arguments;

-- ---------------------------------------------------------------------------
-- Section 12. Function definitions
-- Return this section as well. It is the only way to compare live bodies
-- with the checked-in SQL. It contains no player data.
-- ---------------------------------------------------------------------------
select
	p.proname as function_name,
	pg_get_function_identity_arguments(p.oid) as arguments,
	pg_get_functiondef(p.oid) as definition
from pg_proc as p
join pg_namespace as n on n.oid = p.pronamespace
where n.nspname = 'public'
	and p.prokind = 'f'
order by p.proname, arguments;
