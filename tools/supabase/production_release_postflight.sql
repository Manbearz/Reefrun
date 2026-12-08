-- Read-only checks after production_release_migration.sql has committed.
-- This file does not insert, update, or delete rows.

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
select 'ghost table',
	'public.ghost_runs',
	case when to_regclass('public.ghost_runs') is null then 'absent' else 'present' end
union all
select 'receipt table',
	'public.account_deletion_receipts',
	case when to_regclass('public.account_deletion_receipts') is null then 'absent' else 'present' end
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
