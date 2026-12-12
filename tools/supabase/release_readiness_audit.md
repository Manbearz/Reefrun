# ReefRun release readiness audit

Date: 2026-12-08. Read-only. No migration was applied, no production database was contacted, and nothing was uploaded or submitted.

This file is the 8 December audit. It is not the current production record. The applied migration, the deployed delete-account function, and the published privacy and support pages are recorded in `production_deployment.md`.

The copy-paste SQL is `tools/supabase/live_schema_diagnostic.sql`. It is not embedded here.

Checked-in SQL is the source of the findings below. Several historical files redefine the same functions. The latest file is not proof of what production is running. Items marked "live check" stay open until that script is run in the Supabase SQL Editor.

## 1. Phase 2 checkpoint

The Deep Dive report has not been approved. The working tree is uncommitted. HEAD remains `a4d3c43`.

The gameplay source matches the tree that produced the saved regression. That run was not repeated.

`tools/output/regression/summary.txt` records `passed=61 failed=0 timeouts=0 scripts=61`. Every listed script exited 0, including `test_long_course`, `test_dive_reach`, `test_dive_warm`, `test_dive_passages`, `test_boot_splash`, and `test_loading_progress`. The summary has no timeout and no native-crash line. An earlier full run failed only `test_long_course` after a temporary dive-entry deferral. That deferral was removed before the clean run.

Confirmed in the current source:

| Check | Source |
| --- | --- |
| 300 ms reaction, 150 ms between taps, 100 ms margin | `DiveReach.REACTION_SEC` 0.30, `TAP_GAP_SEC` 0.15, `MARGIN_SEC` 0.10 |
| Scaled collision and visibility | `test_dive_reach` passed. Lead is measured from the opaque edge, 48 px onto the reference screen |
| Five lanes, 20 s, speed 786 | `DeepDiveConfig.LANE_COUNT` 5, `DURATION` 20, `DEEP_DIVE_SPEED` 786 |
| Layout 5, course 1, physics 1 | `DiveCourse.LAYOUT_VERSION`, `RR.COURSE_VERSION`, `RR.PHYSICS_VERSION` |
| Catalog warm before a real dive | `service_profile_warm` steps one profile per 60 Hz tick. `prepare_dive` returns false while the catalog is cold. `test_dive_warm` passed |
| Splash 12.5% smaller | `tools/render_splash_scale.gd` `SCALE` 0.875. `test_boot_splash` passed |
| 60 Hz physics, interpolation on | `project.godot` |
| Coin save 2500 ms | `GameSession.SWIM_SAVE_MSEC` |

Maximum-scale obstacles are still generated. The reach and passage tests cover them and passed. Five-lane tap movement and the 20 second duration were not retuned.

Protected systems listed in section 6 were not edited by this audit.

## 2. Diagnostic TestFlight readiness

The gameplay build is ready to export after the Phase 2 commit is approved. It was not uploaded.

Before that export:

- Commit only the Phase 2 list in section 13. Leave this audit uncommitted until the implementation plan is approved.
- iOS export is `export_project_only=true`. Team id and signing identities in `export_presets.cfg` are empty. Signing happens in Xcode.
- `AdBuildMode.IOS_MODE` is `production`. A build of this tree requests the live iOS rewarded unit `ca-app-pub-5190108736982657/2549031818`. The diagnostic prep script can switch the checkout to Google's test unit without changing the production unit constants. Do not commit that switch. Do not request or click a live ad to verify it.
- Android mode stays on Google's test unit.
- Marketing version `1.0.0`, build string `14`, bundle `com.lunarentertainment.reefrun`.

This is diagnostic-build readiness, not App Store approval.

## 3. Backend security findings

Client calls use the publishable key in `scripts/backend/supabase_config.gd` (`sb_publishable_…`). The client rejects logs that contain a service-role JWT or `sb_secret`. No service-role key is committed. The project URL is a public Supabase URL. The publishable key is not a privileged server credential. The key value is omitted here.

Anonymous sign-in becomes the `authenticated` role. The `anon` role is the signed-out role.

### A. Leaderboards

Confirmed in checked-in SQL:

- Daily, weekly, and monthly scores are client-supplied. `finalize_daily_attempt` accepts a score of zero or more and keeps `greatest`. `submit_leaderboard_score` accepts a score above zero. Neither function caps an impossible value.
- Writes go through `SECURITY DEFINER` RPCs that stamp `auth.uid()`. A modified client cannot write another account's row through those functions.
- Repeating a lower score does not reduce the stored score. Repeating a higher fabricated score replaces it. There is no replay nonce and no rate limit.
- Direct table writes are revoked from `anon` and `authenticated` in `leaderboard.sql`, with select granted back. Live grants are a live check.
- Client-side checks do not stop a modified client.

Strongest practical bound without a server simulation: reject a score that cannot fit the submitted duration and pipe count, with a hard upper cap. A modified client that lies consistently about score, pipes, and time still passes. Say that in any player-facing cheat claim.

Weekly and monthly use the same unbounded RPC. Daily is not stricter except that the attempt must exist, belong to the caller, and be started.

### B. Daily Challenge lives

Confirmed in `tools/supabase/daily_three_attempts.sql`, pending the live function body:

- `start_daily_attempt` counts started rows for that player and challenge and rejects a fourth start.
- A before-insert trigger counts all rows for that pair, takes an advisory lock, and rejects a fourth insert. Concurrent claims serialize on that lock.
- Finalize requires the caller's started attempt, is idempotent once finalized, and keeps the greater score.
- The attempt key is `(player_id, challenge_id, idempotency_key)`.
- Table privileges are revoked from `anon` and `authenticated`. Execute is granted to `authenticated`.
- The challenge day is `America/New_York`.
- Ownership is `auth.uid()`. Cross-account finalize is rejected by the function, not by a client check.

Interrupted-start recovery is part of this contract. Do not replace it with a stricter "every claim is a consumed life" rule.

Live check: both `finalize_daily_attempt` overloads, the trigger, and the unique constraint. An older overload may still be executable.

### C. Daily course compatibility

See section 5. Confirmed defect for competitive fairness: layout 5 and a current TestFlight build share `daily:<date>:cv1:pv1` while generating different dive spacing. The pipe seed does not include the layout.

### D. Ghosts

Confirmed in the client and `schema.sql`:

- Upload is a direct insert to `ghost_runs`, not an RPC. Authenticated insert is granted, limited by RLS to `player_id = auth.uid()`.
- The table has no client run id. `Backend.classify_ghost_upload` quarantines a lost response as `unacked` because a retry can insert a second row.
- `flap_ticks` are the swim flaps from `legacy_flap_ticks()`. Dive taps are not in that array. A ghost is not a complete Deep Dive replay.
- The server does not check flap order, death tick, score, seed, or version. The client checks its own file before posting.
- Select is granted to every authenticated user. That is required for shared ghosts. It also means any signed-in client can read every stored replay.
- There is no rate limit and no size cap in the checked-in schema.

A modified client can insert a self-owned ghost that passes RLS and fails no server rule. That affects who appears as a rival. It does not change another account's score.

### E. Daily Missions

Confirmed in `eastern_daily_reset.sql`, pending the live overload list:

- The 12-argument `record_unlimited_mission_run` stamps the Eastern date from `now()`, ignores a client date, bounds pipes, seconds, coins, and dive fields, and does nothing on a repeated `(player_id, run_id)`.
- Runs over 80 pipes are accepted with a longer time ceiling, up to 20000 pipes. They are not hard-rejected by this version.
- The 4-argument wrapper forwards zeros for the dive fields. An old client therefore records a run with no dive progress.
- `claim_daily_mission` reads the reward on the server (5 / 10 / 20, bonus 25), checks the snapshot, inserts one claim per slot per day, and stops at 60 coins. The client does not choose the amount or the date.
- Rewards are credited to `profiles.mission_reward_coins` inside the definer function.

Live risk: if production still has the short recorder, dive metrics are dropped and a long run can be rejected. The client already holds those runs rather than discarding them. The diagnostic's `record_mission_overloads` row answers this.

Client queue: `MAX_PENDING_RUNS` 40 and `MAX_MISSION_HOLD` 40. A full queue keeps the unsubmitted runs locally and refuses further enqueue. Those refused runs never reach the server. That is device storage, not a server bypass.

Offline submit after Eastern midnight counts on the server's new day. Accepting an arbitrary client date would let a modified client fill past days. Keep the server date.

Mission definitions and reward amounts are unchanged by this recommendation.

### F. Authentication and database

Confirmed in checked-in SQL:

- RLS is enabled on the game tables in the latest scripts.
- Leaderboard and attempt writes are RPC-only in those scripts.
- Ghost and cosmetic inserts are direct and self-scoped.
- `claim_daily_mission` and the mission recorder use `search_path = public`. Score and attempt functions use `search_path = ''`. A non-empty search path is safe only while `authenticated` cannot create objects in `public`. The diagnostic prints that privilege.
- `handle_new_user` is `SECURITY DEFINER`. Confirm its search path and execute grants live.
- No in-repo account-deletion RPC. Deleting the auth user is the cascade path if the foreign keys use `on delete cascade`. The diagnostic lists those foreign keys. It does not delete anyone.
- Session refresh uses the local session file `user://supabase_session.cfg`. No session contents were read.
- Account-creation throttling and the anonymous-auth switch are dashboard settings. They are not in the SQL catalog this script can see.

`player_cosmetics` grants `select, insert` to `authenticated` with a self-row policy. There is no price check. A modified client can record a cosmetic it did not pay for. Later SQL does not revoke that insert.

`leaderboard.sql` revokes broad profile updates and leaves select on the caller's own row. Whether `coins` remains writable is a column-privilege row in the diagnostic. Do not assume the base `schema.sql` grants are still in force.

### G. Economy and rewarded ads

Local coins, local cosmetic ownership, and a rewritten save affect only that device. They do not change another player's leaderboard row.

Server mission coins are capped and claimed once per slot. They are not an advertisement grant.

Rewarded ads add local coins after the approved client lifecycle. There is no server-side AdMob verification. A modified client can grant itself those coins. That does not change competitive scores. Server-side ad verification can wait until after release.

Do not redesign the local cosmetic shop for release. The server cosmetic insert is a display-integrity issue for ghosts, not a score bug.

## 4. Diagnostic SQL

Run `tools/supabase/live_schema_diagnostic.sql` by hand.

Statement 1 is function security and full definitions. Statement 2 is tables, columns, constraints, indexes, RLS, privileges, Eastern time, and the decision checks. Neither statement reads player rows.

Review statement 2 first: `record_mission_overloads`, `finalize_daily_overloads`, `ghost_unique`, `daily_attempt_unique`, `ghost_runs` table privileges, and `public_create_authenticated`.

## 5. Daily layout recommendation

Do not bump `RR.COURSE_VERSION` or `RR.PHYSICS_VERSION`. The pipe seed and swim ghosts stay on version 1. Layout 5 is a dive-spacing change only.

Smallest safe split:

1. Add `dive_layout_version` to the daily challenge row.
2. Change the id to `daily:<eastern-date>:cv1:pv1:lv5`.
3. Leave the pipe seed as date plus course version, so the reef geometry stays shared.
4. Teach `DailyChallenge.from_server` to reject a layout other than `DiveCourse.LAYOUT_VERSION`.
5. Publish new challenge rows with the new id. Do not rewrite historical ids. Past days stay on their old boards.
6. Old clients compute the old id and reject the new server id, so they cannot submit onto the new board. New clients reject the old id. No minimum-build flag is required for that split.
7. A minimum client build is a weaker extra gate. Two allowed builds can still disagree on layout. Use it only as a store cutoff, not as the course identity.

Ghosts are stored by `challenge_id`, so they split with the board. That is correct. Old dive spacing must not compete against layout 5. Swim flap data remains comparable, but mixing it onto one board reintroduces the fairness bug.

Apply this only after the live diagnostic shows the current `daily_challenges` columns and `get_daily_challenge` body. Existing open boards should be left in place. The new id starts on the next challenge publication, or immediately for the current Eastern day if that day's board should be retired. Retiring the current day needs an explicit choice because current scores would remain visible on the old id and new clients would not add to them.

## 6. Ghost idempotency recommendation

Add a nullable `client_run_id` and a unique key on `(player_id, client_run_id)` where the id is not null. Old rows stay valid.

Add `insert_ghost_run(...)` as `SECURITY DEFINER`, `search_path = ''`, `auth.uid()` only:

- Require a non-empty run id.
- Conflict on `(player_id, client_run_id)` returns the existing row and does not insert another.
- Cap `flap_ticks` length. Require non-decreasing non-negative ticks.
- Require `death_tick` at or after the last flap, or the existing sentinel for an unfinished run.
- Require `score >= 0` and inside the same coarse pipe-and-time cap used for leaderboards.
- Require `course_version` and `physics_version` to match the supported pair, and require the challenge id's layout token to match layout 5 once section 5 exists.
- Revoke direct insert from `authenticated` after the RPC is granted, or a modified client bypasses the function.

The client already stores `run_id` on the queue. Send that id. Treat HTTP success and the conflict response as acked. Retry `unacked` with the same id. Keep local ghost files for offline playback.

Do not describe the stored flaps as a dive replay.

## 7. Daily Mission correction plan

1. Run the diagnostic. If the live recorder is already the 12-argument function plus the 4-argument wrapper, do not apply `eastern_daily_reset.sql` again.
2. If the live function is the short form, apply that checked-in replacement so dive fields persist and runs over 80 pipes are bounded rather than dropped.
3. Keep the Eastern server date. Do not add a client-selected mission date.
4. Document the midnight rule in the client result: a run uploaded after Eastern midnight counts on the new day. The local queue may still show the device day; the server day wins.
5. Leave definitions, the 5/10/20/25 rewards, the 60-coin claim cap, and the 40 + 40 local queue as they are.
6. A refused local overflow is not recovered by the server. Raising the cap is optional and can wait.

## 8. App Store compliance findings

These are source and export findings. Apple has not reviewed this build. Confirm the cited items against the current App Store Review Guidelines, App Privacy Details, and the Godot 4.7.2 iOS export notes before submission.

### Privacy and accounts

- No privacy-policy URL and no support URL are in the project. Both are required App Store Connect fields once the app collects data or shows ads. The export collects a user id, gameplay content, a device id, product interaction, and advertising data.
- The export sets `privacy/tracking_enabled=true`, tracking domains for Google ads, and `NSUserTrackingUsageDescription`.
- Collected-data flags: gameplay content and user id are linked to the user and not marked used for tracking. Device id, product interaction, and advertising data are marked used for tracking.
- There is no in-app account deletion and no server deletion RPC. Anonymous sign-in creates a Supabase auth user. Guideline 5.1.1(v) needs a current-document check. If it covers this account, deletion is a public-release blocker. It is not required to ship a diagnostic TestFlight.
- Local save deletion is not a substitute for deleting the auth user, scores, ghosts, attempts, and mission rows.
- Retention is whatever Supabase keeps until a user is deleted. There is no written retention schedule in the repo.

### Advertising

- Production iOS app id and rewarded unit are the `ca-app-pub-5190108736982657` values in `scripts/ads/ad_config.gd`. They were not changed.
- Diagnostic mode is a local checkout switch. Google's test rewarded units are the `ca-app-pub-3940256099942544` constants.
- UMP is requested before a rewarded load. A consent failure does not grant consent. Privacy options are shown when the UMP plugin says they are required.
- `AttAuthorization.ads_allowed` allows a non-tracking request when UMP allows it, including after a tracking denial.
- ReefRun does not call `ATTrackingManager` itself. Its tracking status variable stays `UNAVAILABLE`. Comments say UMP presents Apple's prompt only while a published consent form is showing. Whether that satisfies the current ATT rule, given the nutrition label says tracking, needs a device pass and the current Apple and Google UMP notes.
- No game privacy manifest file was found. The AdMob plugin and Godot exporter may add one at export time. Confirm `PrivacyInfo.xcprivacy` in the Xcode project.
- AdMob server verification is not required for this release. See section 3G.
- Linking the AdMob app to the store listing is an AdMob console step after the app exists. It was not done from here.

### iOS technical

- Bundle `com.lunarentertainment.reefrun`. Version `1.0.0`. Build `14` is a fixed string, not an automatic increment.
- Godot project features: 4.7. Export templates in the preset are empty, so the installed 4.7.2 templates are used. Confirm that Xcode and the iOS SDK match the Godot 4.7.2 export requirements.
- Minimum iOS in the preset: 15.0. `targeted_device_family=2` is Godot's iPhone and iPad value. Confirm the generated Xcode target.
- Handheld orientation in `project.godot` is portrait (`1`).
- Safe areas and the launch storyboard use the Lunar splash with aspect fill and a dark blue background. The in-game plate is additionally scaled to 0.875.
- App icon source and `icons/app_store_1024x1024` are set. The per-size iPhone and iPad slots are empty. Confirm Godot filled the asset catalog during export.
- Camera, microphone, and photo-library usage strings are empty, and those modules are off. Extra permission prompts should not appear.
- `tools/*` is excluded. `script_export_mode=2` exports compressed bytecode. The dive lab is editor-gated.
- `node_modules` is not excluded. It contains third-party audio decoders, including GPL and LGPL packages, and the game scenes do not reference them. Confirm the exported project does not copy that directory. Add an exclude if it does.
- Background and resume, offline start, and memory were not remeasured on a device in this pass. Existing loading and focus tests passed headless. `increased_memory_limit` is false. No memory figure is claimed.
- Share plugin is enabled. Game Center and push are off.

No technical item above is a confirmed export failure. The unsigned preset and the production ad mode are process gates for the person exporting.

### Store listing

| Item | In the repo |
| --- | --- |
| App name | Reefrun (`project.godot`) |
| Subtitle, description, keywords | Not written |
| Screenshots and preview video | Not in the repo |
| Age rating and category | Not selected |
| Copyright | Not written |
| Support URL and privacy URL | Missing |
| Review notes and reviewer steps | Not written |
| Advertising disclosure | Tracking string exists. A privacy policy does not |
| Age rating for ads | Must be answered in App Store Connect. Rewarded ads usually affect the rating questionnaire |

Do not treat any of these as approved or as already uploaded.

## 9. Licensing

| Asset | Finding |
| --- | --- |
| Game art, splash, icons | No license file. Treat as Lunar Entertainment work only if that is the actual authorship. A written note should exist before submission |
| Game SFX under `assets/sfx` | Wav and mp3 files, no license file. Authorship is unclear |
| Game music | No game music directory |
| UI font | No custom game font file. Godot's default font is the engine font |
| Godot 4.7 | Engine license is MIT. It is not vendored in this repo |
| AdMob plugin | Apache-style plugin headers. Plugin sample font `NotoSansSC` and `music.ogg` belong to the sample. Confirm they are not packed |
| `node_modules` audio decoders | MIT, BSD, LGPL, and GPL packages are present on disk. They must not be shipped accidentally |

Missing paperwork is not evidence that an asset is unlicensed. It is a hole in the release file.

## 10. Confirmed public-release blockers

1. Daily boards do not include the dive layout. Old and new clients compete on one id. Competitive fairness.
2. Leaderboard scores have no impossibility cap. A modified client can submit an extreme score for its own account. Competitive fairness.
3. No privacy policy URL and no support URL.
4. No account-deletion path, if the current Guideline 5.1.1(v) applies to anonymous Supabase accounts. Confirm before calling this certain.
5. Phase 2 is uncommitted, so a TestFlight built from HEAD does not contain the layout 5 corrections. This blocks a diagnostic build of the corrected game, not the store listing by itself.

Not blockers for a public release:

- Ghost duplicate rows. They affect reliability and rival display. They do not change scores.
- Mission midnight attribution. It moves a run to the next Eastern day. It does not grant a second reward for the same `run_id`.
- Local coin and cosmetic edits.
- AdMob server verification.
- Direct cosmetic insert.
- The 40 + 40 queue ceiling.

## 11. Implementation batches

Wait for approval. Do not start batch 2 until the live diagnostic is reviewed.

### Batch 1. Release gates that do not need the live schema

- Approve and commit the Phase 2 list. Push only if that approval includes `origin/main`.
- Export the diagnostic iOS project with the diagnostic ad checkout, sign in Xcode, and do not upload until asked.
- Write and host the privacy policy and support page. Match the nutrition labels to what the build actually collects.
- Confirm ATT behavior on a device against the current Apple rule. Do not click a live production ad.
- Confirm the exported icon catalog, `PrivacyInfo.xcprivacy`, and that `node_modules` is absent.
- Exclude `node_modules` from the iOS export if the Xcode project contains it.

No gameplay changes. No ad-unit edits.

### Batch 2. One competitive migration, after the diagnostic

Ship together so old clients fail closed on one day:

- Layout token in the challenge id and `dive_layout_version` column. Client rejects a mismatch. Historical rows stay.
- Coarse score cap on daily finalize and on weekly and monthly submit. Same cap the ghost RPC uses. Document that in-bound lies still pass.
- Ghost RPC, `client_run_id` unique key, direct-insert revoke, client retry of `unacked`.
- Mission recorder replacement only if the diagnostic shows the short overload is the one in production.

Device test: one daily attempt on the new id, one ghost retry, one mission claim, one over-cap score rejection. Headless tests for the client parser and the queue.

### Batch 3. Account deletion, if the guideline applies

- A definer RPC that deletes the caller's auth user, or an equivalent supported Supabase path, with cascading game rows.
- In-app confirmation, local save wipe, and a privacy-policy description of the delay.
- Device test with a disposable anonymous account. Confirm the leaderboard row is gone and a second device cannot keep using the refresh token.

Depends on the live foreign keys from the diagnostic. Does not change the three-life rules.

### After release

- Rate limits on sign-in, score submit, and ghost insert.
- AdMob server-side verification.
- `search_path = ''` on the mission functions, if authenticated cannot create in `public` this is hardening rather than a hole.
- Server cosmetic purchases. Not needed while cosmetics do not affect scores.
- Raising the mission queue.
- Automatic build numbers.
- A full authoritative replay. Out of scope for this release.

## 12. What can wait

Ghost display spoofing, local economy edits, advertisement coin grants, mission runs that land on the next Eastern day, queue overflow, search-path hardening, and rate limits. None of these let one player overwrite another player's score.

## 13. Files

This audit added:

- `tools/supabase/release_readiness_audit.md`
- `tools/supabase/live_schema_diagnostic.sql`

No gameplay file was edited. Nothing was committed.

Phase 2 files to commit after the Deep Dive report is approved:

- `.gitignore`
- `assets/ui/Lunar Entertainment Splash Screen.png`
- `scenes/boot/loading_screen.gd`
- `scenes/game/game.gd`
- `scenes/menu/main_menu.gd`
- `scripts/deep_dive/dive_course.gd`
- `scripts/deep_dive/dive_field.gd`
- `scripts/deep_dive/dive_obstacle.gd`
- `scripts/deep_dive/dive_reach.gd`
- `scripts/deep_dive/dive_reach.gd.uid`
- `tools/render_dive_reach.gd`
- `tools/render_splash_scale.gd`
- `tools/run_regression.ps1`
- `tools/supabase/phase3_backend_review.md`
- `tools/test_boot_splash.gd`
- `tools/test_dive_passages.gd`
- `tools/test_dive_reach.gd`
- `tools/test_dive_warm.gd`

Leave the two audit files out of that commit. `tools/output/` stays untracked because `.gitignore` ignores it.

## 14. Remaining uncertainties

- Live function bodies, grants, RLS, and unique keys. The diagnostic is the check.
- Whether the current Eastern day's board should be retired or left as a legacy id.
- Whether Guideline 5.1.1(v) applies to this anonymous account. Read the guideline in force on submission day.
- Whether UMP's consent form is the only ATT prompt, and whether US users are tracked. Needs a device and the current Apple and Google notes.
- Godot 4.7.2's required Xcode and SDK versions. Read the matching export documentation.
- Whether the empty per-size icon slots are filled at export.
- Whether `node_modules` is copied into the Xcode project.
- Written licenses for the game SFX and artwork.
- Dashboard settings for anonymous sign-in, captcha, and leaked-password protection. Not visible to the SQL script.
- Headless regression does not measure a physical phone's first-dive frame time or memory.

## Protected systems

This audit did not change swimming physics, the 60 Hz tick, interpolation, five-lane dives, obstacle art, reachability, the 20 second dive, the Lunar splash, the 2500 ms coin save, atomic persistence, account identity checks, the three-life rule, interrupted-start recovery, score persistence, the rewarded-ad lifecycle, network queues, ghost flap timing, cosmetic prices, mission reward amounts, or audio.
