# ReefRun production deployment

The release migration is already applied on the live project `colawgtkeudrkwffvzyn`. Do not run it again. Layout 5 cutover is still not approved. Do not run `approve_layout_cutover.sql`, change AdMob configuration, upload a TestFlight build, or recreate the temporary project.

## Recorded production status

Recorded 12 December 2026. The database steps were completed by hand on the live project. The public pages were fetched and returned the published ReefRun policy and support text.

- Production database migration completed on PostgreSQL 17.11.
- Production preflight passed 12/12. Production postflight matched the expected rows. Layout 5 cutover remains not approved. The write-log foreign key uses `ON DELETE CASCADE`. Anonymous and authenticated receipt privileges are false. Service-role receipt privileges are true.
- All 15 planned hosted account deletion checks completed on temporary project `vrdljyrmqkeyyqnjzoco`. That temporary project was then deleted.
- The production `delete-account` Edge Function was deployed to `colawgtkeudrkwffvzyn`. `verify_jwt` stays false for that function only. Do not call it to delete a real player account.
- Privacy Policy is published at https://lunarent.gg/privacy.
- Support is published at https://lunarent.gg/support.
- Official contact email: lunarentertainment@lunarent.gg.
- ReefRun is intended for a general audience and is not specifically directed toward children under 13.

The sections below are the procedure that was followed. They are not a second deployment.

Use the steps in this order only when reading how the completed deployment was done.

The complete migration is `production_release_migration.sql`. Paste that file alone. Do not combine it with `eastern_daily_reset.sql`, `daily_three_attempts.sql`, `daily_missions.sql`, `leaderboard_split.sql`, or `release_migration_draft.sql`.

## Known Unlimited limits

The accepted ceiling is 57,601 pipes, `floor(86400 / 1.5) + 1`. This is not a redesign.

- Unlimited has no server-witnessed start. The server does not trust a client-reported duration.
- A score above 57,601 is rejected. The client marks that pending upload terminal.
- A score from 1 through 20,000 that names a run id must be no higher than the pipes on that player's `daily_mission_run_log` row. A missing row stays queued. The client sends the mission row before it retries the score.
- A score from 20,001 through 57,601 is accepted without a mission row, because the mission recorder cannot store more than 20,000 pipes.
- A missing run id is accepted inside the ceiling so an older queued score can still submit.
- A modified client can therefore submit 20,001–57,601 with no mission row, submit up to 20,000 together with a mission payload the recorder accepts, or omit the run id and use only the ceiling.
- Daily scores are a separate rule. They use the server `started_at` clock and are not part of this ceiling.

## 1. Database backup — manual

Do this while the current functions are still live, and before any migration SQL.

1. In the Supabase dashboard for `colawgtkeudrkwffvzyn`, open Database → Backups and confirm a backup exists for today. Download it if the plan allows a download.
2. From a trusted machine, with the database owner connection string, dump the schema and data:

```text
pg_dump --schema=public --schema=auth --no-owner --file=reefrun-pre-release.dump "postgresql://..."
```

Keep the dashboard backup and the dump until a later backup exists after the new client is in players' hands. Function bodies cannot be reconstructed from `production_release_rollback.sql`.

## 2. Read-only production preflight — manual

In the Supabase SQL editor, paste and run `production_release_preflight.sql`. It only selects.

The live project is PostgreSQL 17.11 (`server_version_num` 170011). The migration was executed on PostgreSQL 17.11 and does not use PostgreSQL 19-only syntax. `EXECUTE FUNCTION` on the stale-token trigger requires PostgreSQL 14 or newer. If a later preflight reports a major version other than 17, stop and re-run `tools/supabase/run_isolated_migration.ps1` with `REEFRUN_PG_BIN` pointed at that major version before applying the migration.

Every row of the second result must have `ok = true`. In particular `pgcrypto` and `extensions_present` must be true. This migration does not install pgcrypto, pg_cron, or pg_net.

The same file begins with this version query, which can be run by itself:

```sql
select current_setting('server_version') as server_version,
	current_setting('server_version_num') as server_version_num,
	current_setting('server_version_num')::integer / 10000 as major_version;
```

## 3. Production migration — manual, after the preflight passes

Paste the entire contents of `production_release_migration.sql` into the SQL editor and run it once.

The file is one transaction. Its own preflight aborts the transaction if a required table, the live daily index, the mission recorder, or pgcrypto digest is missing. It does not delete player rows. It leaves `layout_cutover_date` null. It does not install pg_cron or pg_net.

Do not run `approve_layout_cutover.sql` in this step.

## 4. Post-migration verification — manual

Paste and run `production_release_postflight.sql`. It is read-only.

The cutover row must say the date is not approved. `daily_challenges` must be select-only for `authenticated`. The ghost and receipt tables must exist. The `receipt privileges` rows for `anon` and `authenticated` must all be false. The `service_role` row must all be true. That hosted result is the verification of the hosted role. A disposable PostgreSQL run that prints `role absent`, or that uses the local stand-in created by `isolated_baseline.sql`, is not this check. Do not run the commented storage aggregate unless you need a bucket count, and do not select owner ids.

## 5. Account deletion Edge Function — deployed

The production function is already deployed. Do not deploy it again from this checklist.

`supabase/config.toml` sets `verify_jwt = false` for `delete-account` only. Leave it false. GoTrue `auth.getUser` is the cryptographic check. The gateway JWT check would reject an expired token and block receipt recovery. The service role key stays in the function environment. The game never receives it. A user id in the body is ignored.

The deploy command that was used:

```text
supabase functions deploy delete-account --project-ref colawgtkeudrkwffvzyn
```

In the dashboard, confirm the function's "Enforce JWT verification" control is off. Do not call the production function to delete a real account.

### Receipt retention

- The raw receipt stays on the device. The server stores its SHA-256.
- `user_id` is stored only until the deletion is confirmed, then cleared. A confirmed row is the hash and `confirmed_at`.
- Confirmed hashes older than 180 days are deleted. Unconfirmed rows are not deleted on a timer. Deleting an aged hash does not clear a device.
- An expired token still receives `200` while that confirmed hash exists, including after `user_id` is cleared. That `200` is the only response that lets the client wipe the local save and say the account is deleted.
- A verified-missing user with no receipt stays `401`. A generic missing user is not treated as deletion.
- A confirmed hash does not delete a different signed-in account.
- `401` with `receipt_absent` does not clear the local save, at any age. The account sheet says the deletion was not confirmed and the account may still exist. The player can try the server again, or choose Reset device and then confirm Reset now. That device reset clears only the local save. Its notice says the server did not confirm deletion. It is not the confirmed-deletion notice.

### Temporary project for the GoTrue tests — completed

All 15 planned hosted checks passed on temporary project `vrdljyrmqkeyyqnjzoco`. That project was deleted. Do not recreate it, and do not point these steps at `colawgtkeudrkwffvzyn`. The procedure below is the record of what was run. A new project has Auth, `anon`, `authenticated`, `service_role`, and pgcrypto. It does not have ReefRun tables or functions. Do not restore the production dump into it, and do not import production users.

1. Create a Supabase project in the dashboard. Copy its project ref. Do not reuse the production URL or keys.
2. In that project's SQL editor, paste and run `temporary_project_baseline.sql` once. It creates empty tables and the functions the release preflight requires. It inserts no player rows. Do not run `isolated_baseline.sql` or `schema.sql` here. The first replaces `auth.uid()` and is only for the disposable local cluster. The second creates an old `ghost_runs` table that makes the release migration abort.
3. In the same SQL editor, paste and run `production_release_migration.sql` once. Do not combine it with the older daily, mission, or leaderboard files.
4. Paste and run `production_release_postflight.sql`. `layout_cutover_date` must be `not approved`. `anon` and `authenticated` receipt privileges must all be false. `service_role` receipt privileges must all be true. This is the hosted check. The local stand-in role is not a substitute for this result.
5. Install the Supabase CLI, then `supabase login` and `supabase link --project-ref <the new ref>`.
6. Deploy with `supabase functions deploy delete-account --project-ref <the new ref>`. Confirm JWT verification is off.
7. In Authentication, create two disposable users, A and B. Do not import production users.
8. Sign in as A and call `POST /functions/v1/delete-account` with `{"receipt_key":"<64 lowercase hex>"}` and A's access token. Expect `200`, `deleted: true`. A's profile and player-owned rows that reference `profiles` on delete cascade must be gone. A's auth user must be gone.
9. Repeat the same receipt with the same token, or with an expired access token. Expect `200` and `already_deleted: true`. Drop the network after the first `200` and retry: the second response is still confirmation, and only then does the client wipe the local save.
10. Call with an expired token and a receipt that was never stored. Expect `401` and `reason: receipt_absent`. The client stays unresolved. It does not wipe. A local reset happens only after the player chooses Reset device and confirms it, and that result must not be reported as a deleted server account.
11. Send two concurrent requests for one new user and one new receipt. One deletion succeeds. The other is `200` already deleted, or `403` if it presents a different user's receipt. Neither response may delete a second account.
12. Send a 63-character receipt and a non-hex receipt. Expect `400`. Send a well-formed receipt that was never issued to that user and belongs to the other user. Expect `403`.
13. Sign in as B and present A's confirmed receipt. Expect `200` with no second deletion, or `403` if A's user id is still on the unconfirmed row. B's auth user must still exist.
14. After A's deletion, a request that still carries A's access token must not insert a profile or a score. The stale-token trigger raises `account deleted`.
15. On a device build pointed at this temporary project, confirm the local save is cleared only after the `200`. Then delete the temporary project in the dashboard.

## 6. Diagnostic TestFlight build — manual, do not upload yet

The workflow is `.github/workflows/ios-build.yml`. It runs only on `workflow_dispatch`. Leave `upload_testflight` false. Choose `ad_mode: diagnostic`. Do not change signing. A diagnostic build requests Google's rewarded test unit and must not be the build submitted to Apple.

Start the workflow from the Actions tab after this commit is on `origin/main`. Download the artifact. Do not upload it to TestFlight until you choose to. Competitive Daily on production stays paused for this client until the cutover date: a layout 5 claim does not enter the unversioned board, and the menu shows DAILY PAUSED.

## 7. Layout cutover approval — manual, do not run yet

Do not run `approve_layout_cutover.sql` with the migration.

When this client is the client players are running, edit the date in `approve_layout_cutover.sql` to a future `America/New_York` date and run that file by itself. The function rejects null and rejects a date that is today or earlier in New York.

Until that date, the publisher keeps `daily:YYYY-MM-DD:cv1:pv1`. Old one-argument clients still play that board. This layout 5 client does not insert on it. On the cutover date the publisher appends `:lv5` for new claims. Existing challenge rows are not rewritten. Historical scores stay on their challenge id. A started attempt can still be finalized. An unstarted historical attempt is not started. Three lives are counted across both challenge ids that share one Eastern date. The Eastern midnight reset is still the on-demand publisher. It does not use pg_cron.

Old clients receive `client_incompatible` on the `:lv5` board and insert nothing.

## 8. Recovery — manual, only if a step fails

Follow `production_release_recovery.md`.

Before the cutover date, restore replaced function bodies and grants from the pre-migration dump. Run `production_release_rollback.sql` only when the duplicate-daily query in that document returns no rows. Do not drop ghost rows or receipt hashes to make a rollback fit.

After the cutover date, do not restore the old daily index and do not move scores between the unversioned id and `:lv5`. Fix forward.
