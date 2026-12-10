-- Read-only checks after production_release_migration.sql has committed.
-- This file does not insert, update, or delete rows.
--
-- receipt privileges: anon and authenticated must be all false. On hosted
-- Supabase, service_role must be all true. "role absent" means this database
-- has no service_role role. The disposable PostgreSQL test creates a local
-- stand-in and is not a hosted Supabase check. Run this file in the hosted
-- SQL editor to verify the hosted role.

select 'daily index' as check_name,
	indexname as subject,
	indexdef as detail
from pg_indexes
where schemaname = 'public'
	and indexname in (
		'leaderboard_scores_daily_challenge',
		'leaderboard_scores_daily_period',
		'leaderboard_scores_unlimited_period'
	)
union all
select 'cutover',
	'layout_cutover_date',
	coalesce(layout_cutover_date::text, 'not approved')
from public.reefrun_release_config
where id = 1
union all
select 'daily_challenges privileges',
	r.role_name,
	jsonb_build_object(
		'select', has_table_privilege(r.role_name, 'public.daily_challenges', 'select'),
		'insert', has_table_privilege(r.role_name, 'public.daily_challenges', 'insert'),
		'update', has_table_privilege(r.role_name, 'public.daily_challenges', 'update'),
		'delete', has_table_privilege(r.role_name, 'public.daily_challenges', 'delete')
	)::text
from (values ('anon'), ('authenticated')) as r(role_name)
union all
select 'write log cascade',
	'public.reefrun_write_log.player_id',
	coalesce((
		select pg_get_constraintdef(c.oid)
		from pg_constraint as c
		where c.conrelid = to_regclass('public.reefrun_write_log')
			and c.contype = 'f'
			and c.confrelid = to_regclass('public.profiles')
			and c.confdeltype = 'c'
		limit 1
	), 'missing')
union all
select 'ghost table',
	'public.ghost_runs',
	case when to_regclass('public.ghost_runs') is null then 'absent' else 'present' end
union all
select 'receipt table',
	'public.account_deletion_receipts',
	case when to_regclass('public.account_deletion_receipts') is null then 'absent' else 'present' end
union all
select 'receipt privileges',
	r.role_name,
	case
		when not exists (select 1 from pg_roles where rolname = r.role_name) then 'role absent'
		else jsonb_build_object(
			'select', has_table_privilege(r.role_name, 'public.account_deletion_receipts', 'select'),
			'insert', has_table_privilege(r.role_name, 'public.account_deletion_receipts', 'insert'),
			'update', has_table_privilege(r.role_name, 'public.account_deletion_receipts', 'update'),
			'delete', has_table_privilege(r.role_name, 'public.account_deletion_receipts', 'delete')
		)::text
	end
from (values ('anon'), ('authenticated'), ('service_role')) as r(role_name)
union all
select 'storage.objects',
	'relation',
	case when to_regclass('storage.objects') is null then 'absent' else 'present' end;

-- Optional ownership aggregate. Do not add it to the statement above: a missing
-- grant on storage.objects would fail the whole postflight. Run it by hand,
-- read the counts, and do not delete objects from the result.
-- select bucket_id, count(*) as objects
-- from storage.objects
-- group by bucket_id
-- order by bucket_id;
