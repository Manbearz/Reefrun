# Production recovery

This is the recovery procedure for `production_release_migration.sql`. It is not a second migration and it has not been applied. Do not run `production_release_rollback.sql` by itself and expect the database to return to its previous behavior.

Take the backup before the migration, while the current functions are still the live ones.

```sql
-- Schema, functions, grants, triggers, and data. Run from a trusted machine.
-- pg_dump --schema=public --schema=auth --no-owner --file=reefrun-pre-release.dump
```

The Supabase dashboard backup is the other copy. Keep both until the new client has been in players' hands and a later backup exists. Function bodies cannot be reconstructed from the rollback file.

## Before the layout cutover

The cutover date is still null. The published challenge id is still `daily:YYYY-MM-DD:cv1:pv1`. New tables may contain ghost rows and deletion-receipt hashes.

1. Stop deploying the Edge Function and stop shipping a client that calls `submit_ghost_run` or sends `p_run_id`, if those calls are not already in the field.
2. Restore the replaced function bodies from the pre-migration dump. That is `reefrun_publish_today`, `claim_daily_attempt`, `start_daily_attempt`, `get_daily_attempt_status`, `finalize_daily_attempt`, `submit_leaderboard_score`, and `get_leaderboard`. Do not restore `record_unlimited_mission_run`; the migration does not replace it.
3. Restore grants from that same dump. In particular, `daily_challenges` keeps `SELECT` for `authenticated` and must not gain `INSERT`, `UPDATE`, or `DELETE` for `anon` or `authenticated` unless the dump shows that those writes were previously revoked on purpose. The migration's end state is select-only.
4. Drop the trigger `reefrun_reject_deleted_account` from each table that has it. Leaving it in place is safe: a null `auth.uid()` is allowed through, and a live user is allowed through. Drop it only when restoring the pre-migration security model.
5. Run `production_release_rollback.sql` only when this query returns no rows:

```sql
select player_id, period_key, count(*)
from public.leaderboard_scores
where period = 'daily' and challenge_id is not null
group by player_id, period, period_key
having count(*) > 1;
```

If it returns rows, two challenge ids already share an Eastern date. Restoring the old three-column unique index would fail or would require deleting a score. Do not delete a score. Leave `leaderboard_scores_daily_challenge` in place and fix forward.

6. Do not drop `ghost_runs`, `account_deletion_receipts`, `reefrun_release_config`, or `reefrun_write_log` if any of them contains a row. Ghost rows and receipt hashes are player data. An empty table can be dropped after the restored client no longer calls it. Dropping a receipt hash leaves a device that still holds the raw receipt unable to prove the deletion. The function clears `user_id` when a deletion is confirmed and deletes only confirmed hashes older than 180 days. Unconfirmed rows are not deleted on a timer. A missing receipt never clears the device by itself. The player can retry, or explicitly reset the device, and that reset does not claim the server account was deleted. Do not shorten the hash window by deleting rows by hand.

Pending Daily finalizations stay on `daily_attempts`. Restoring the previous `finalize_daily_attempt` makes the next retry use the old rules. Do not delete the attempt row. A score the new function rejected as `score exceeds cap` is still unfinalized and can be finalized by the restored function.

`reefrun_release_config.layout_cutover_date` stays null. No challenge id is rewritten.

An old client keeps calling the two-argument score function. After the function is restored to two arguments, a newer client that also sends `p_run_id` gets a missing-function error and keeps the score queued. That is a reason to fix forward once that client is installed, rather than to restore the old function.

## After the layout cutover

Do not run the index rollback. The `:lv5` challenge id and the unversioned id for the same Eastern date are different boards. Putting them back under the old unique index collapses one of the scores.

Do not republish or edit historical `daily_challenges` rows. The publisher inserts the new id and leaves the old row.

Forward fix:

- Keep `leaderboard_scores_daily_challenge`.
- Keep the current claim, start, finalize, and publisher functions. A defect in one of them is a new migration that replaces that function, not a restore of the pre-cutover body.
- Keep ghost rows. A bad ghost payload is a forward correction to `submit_ghost_run`. Do not truncate the table.
- Keep receipt hashes. A deletion bug is a forward correction in the Edge Function.
- Old clients already receive `compatible = false` from the one-argument claim and do not insert a life. Leave that behavior in place. Reverting it would let an old layout write onto the layout 5 board.
- Pending finalizations for an unversioned attempt still belong to that attempt. Finalize them with the current function. Do not move them onto the `:lv5` id.

The Edge Function requires the receipt table. If the function is deployed and the table is later dropped, deletion calls fail closed and the device stays in the unresolved phase. Leave the table.

The new client requires `submit_ghost_run`, `get_ghost_runs`, and `submit_leaderboard_score(integer, text, text)`. Rolling those signatures back after the client is installed strands queued uploads. Replace the function body in a forward migration and keep the signature.

Existing `profiles`, `daily_attempts`, `leaderboard_scores`, and mission rows are not deleted by the migration or by this procedure.
