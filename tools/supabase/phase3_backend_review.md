# Phase 3 backend review carryover

Unresolved items for the upcoming backend review. None of these are implemented in the Phase 2 client. Do not treat this note as a migration, and do not change production Supabase from it.

## Ghost upload server-side idempotency

`ghost_runs` has no client run id and no unique replay key. The insert body is the replay itself. A second insert of the same swim can create a second row. The client therefore refuses to repeat an insert whose response was lost.

## Ambiguous ghost upload acknowledgement recovery

A timeout, an HTTP 408, an HTTP 429, or a 5xx is stored on the device as unacked. The local replay file stays. The queue does not post that row again, because the server may already have stored it. Transport failures that never connected are still retried. Recovery of an unacked row needs an idempotency key the server will honor.

## Original Eastern mission date preservation

The client stamps `mission_date` on the pending row from the device clock, using the Eastern challenge date, and keeps that stamp across retries. `record_unlimited_mission_run` stamps the server's Eastern date and is idempotent on `(player_id, run_id)`. A retry after midnight cannot move the run onto the previous day. The original device date is not what the server stores.

## Legacy mission RPC limitations

The client sends the twelve-field body, including Deep Dive facts, when that RPC form exists. If the live function is still the shorter form, a run that entered a dive stays pending so those fields are not dropped. A pipe-only run may fall back to the shorter call with the same run id. The shorter function still rejects runs above 80 pipes, and those rows stay pending. Deep Dive mission cards are not live until definitions 46–90 are inserted on purpose.

## Mission queue capacity and refused overflow

The device keeps 40 active mission rows and 40 extra rows. A further valid run is refused, counted, and reported. Older unsubmitted runs are not deleted to make room. The server never sees a refused run. Capacity and overflow need a server decision before the client policy changes.

## Server-side score and ghost validation

Daily scores, Unlimited mission facts, and ghost replays are accepted from the authenticated client. The client checks shape and size before sending. The server does not replay the physics or prove that a score matches a course. A matching course seed is not proof that a score is legitimate.

## Leaderboard cheating prevention

The Daily board keeps the highest finalized score for the account and day. Weekly and Monthly read those stored scores. Nothing in this client release adds server-side replay verification, rate limits beyond the existing RPCs, or a review path for impossible scores.

## Authentication and RLS security

The client keeps the Supabase session, retries refresh, and refuses to submit a pending Daily finalize, mission run, or ghost upload under a different non-local account. Row visibility and write permission still depend on the live RLS policies and the RPC `security definer` settings. Those policies need their own review. The service-role key is not in the client.

## Client-trusted reward and mission operations

The rewarded-ad bonus is applied on the device by `GameSession.add_coins` after the SDK earned callback. It is not a Supabase RPC, and a killed process can lose a bonus that was only in memory. Mission progress is the pipes, seconds, coins, and dive counts the client sends. Mission claim amounts come back from the server. Both the local ad bonus and the client-supplied mission facts remain trusted client operations.

## Native rewarded-ad UID limitations

The Poing rewarded listener delivers a `RewardedItem` and drops the plugin uid before ReefRun sees it. The reward dictionary has no response id. The client binds the earned callback to the session that called `show`, and it keeps the `RewardedAd` object so a late callback is not dropped on dismiss. There is no native response id to reconcile an earned callback after the process dies.

## Intermittent Windows engine access violation

One headless run of `test_loading_progress` exited with Windows code `-1073741819` and no script error. Isolated reruns of that script passed, including the final 59-script regression. No crash dump was saved in the repo. The loading screen was left unchanged.

## Daily course split between the previous TestFlight build and this client

Layout version stays 5. Course version stays 1. Physics version stays 1. The previous TestFlight build and this corrected build therefore still share a Daily challenge id, the same pipe course, and flap-ghost acceptance. They do not share Deep Dive spacing. The corrected build places openings from a 300 ms reaction, 150 ms tap gap, and 100 ms traversal margin. Shipping both builds on one competitive Daily board mixes those layouts.

Phase 3 has to keep them off the same competitive Daily courses before production. That needs an explicit gate the client will accept: a minimum build, a layout version the server stores, or a server challenge version plus a migration. Do not rely on the unchanged course version. No production Supabase change is part of the current client pass.

## Synchronous save performance on physical iOS hardware

Active swimming still saves on a 2.5 second interval. Desktop measurements were acceptable, and the interval stayed there on purpose. Whether that synchronous write hitches on an iPhone is still a device measurement. It is the coin-save check in `testflight_validation.md`.
