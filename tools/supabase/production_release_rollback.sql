-- Index rollback only. This file is not a complete recovery.
-- Read tools/supabase/production_release_recovery.md before running it.
-- Run this only before the layout cutover, and only when no player has two
-- daily rows for the same Eastern period_key.
-- It does not restore function bodies, grants, or triggers, and it does not
-- drop ghost_runs, account_deletion_receipts, or reefrun_release_config.

begin;

do $check$
begin
	if exists (
		select 1
		from public.leaderboard_scores
		where period = 'daily'
			and challenge_id is not null
		group by player_id, period, period_key
		having count(*) > 1
	) then
		raise exception 'rollback refused: two daily challenge ids already share an Eastern date';
	end if;
end
$check$;

create unique index if not exists leaderboard_scores_daily_period
	on public.leaderboard_scores (player_id, period, period_key)
	where challenge_id is not null;

drop index if exists public.leaderboard_scores_daily_challenge;

commit;
