# TestFlight validation

Physical iPhone checks for the combined Phase 1 and Phase 2 build. Use a TestFlight account, not a public player's account. This list is not a production SQL script.

Install the build under test and sign in before the online checks. Note the spendable coin total, the equipped fish and hat, the Daily Challenge fish count, and the three Daily Mission cards.

The sections under "Player checks" are things a normal player can do on that install: play, switch modes, turn on airplane mode, leave the app, and force-quit. The exported game has no fault-injection switches. The last section lists cases that need a developer test harness. Do not add those controls to an exported build.

Two ad builds are distinct:

- Diagnostic: the workflow sets `ad_mode` to `diagnostic`. The phone requests Google's official rewarded test unit `ca-app-pub-3940256099942544/1712485313`. The served ad is labeled Test Ad. This build is for internal TestFlight only.
- Production: `ad_mode` stays `production` and the live iOS unit stays `ca-app-pub-5190108736982657/2549031818`. On an AdMob-registered test device the served ad still shows Google's test-ad label.

The rewarded-ad coin bonus is added on the device by `GameSession.add_coins`. It is not a Supabase RPC. Daily Mission coins are the separate 5 / 10 / 20 / 25 server rewards.

## Player checks

### Startup and offline startup

1. With a connection, cold-start the app. The splash should give way to the menu. A normal boot should not sit on the loading screen.
2. Force-quit, turn on airplane mode, and cold-start again. The menu should still open. The player should be able to start an Unlimited swim without waiting on the network.
3. Restore the connection and return to the menu. Sign-in, the mission board, and the leaderboards should recover without creating a second local profile.

### Gameplay responsiveness and frame pacing

1. Swim an Unlimited run for at least a minute, including flaps, coins, and a harpoon stretch. Taps should move the fish on the same rhythm as the editor build. The swim should not stutter on a regular beat.
2. Enter a Deep Dive and change lanes. One tap moves one lane. The transition in, the countdown, and the return to the pipe course should stay smooth.
3. Pause by leaving the app, then resume. The swim should continue from the paused state rather than jumping or starting a new run.

### Periodic coin-save performance

The active-swim save interval stays 2.5 seconds. This check is the physical measurement of that choice.

1. Start an Unlimited run, collect several coins, and keep swimming for more than three seconds. Force-quit and relaunch. Those coins should still be in the wallet.
2. During the swim, watch for a hitch about every 2.5 seconds. Record one if it is visible. The interval itself stays 2.5 seconds.
3. Collect a coin and force-quit in the same moment, before another couple of seconds of swimming. That last coin may be absent after relaunch. Coins from earlier in the run should remain.

### Deep Dive transitions and later formations

1. On Unlimited, pass the first dive entrance. The course should drop into the five-lane dive, count down, and return to pipes.
2. Survive long enough to enter a later dive. Openings should still be one lane wide, and a single tap should still move exactly one lane.
3. Die in a dive, return to the menu, and start another Unlimited run. The next run should start on the pipe course, not already inside a dive.

### Ghost replay behavior

1. Finish one Daily Challenge life. If another life remains, start Daily Challenge again. The course is the same seed, so the previous swim should be able to appear as a ghost beside any filled-in ghosts.
2. Turn on airplane mode before that first death, then start the next life of the same Daily course. The local replay should still appear. The upload can wait until the phone is online again.
3. Force-quit after the run has reached the results screen, relaunch, and play that same course again. The saved replay should still be there.

### Profile and cosmetic persistence

1. Change the display name, equip a different fish, and equip a different hat. Force-quit and relaunch. The name, fish, and hat should be the ones just chosen.
2. Spend coins on a cosmetic, wait a few seconds on the menu, then force-quit. Relaunch. The purchase and the reduced balance should both remain.
3. Turn on airplane mode and relaunch. The same profile should open. Restoring the network should not replace it with a different account.

### Daily Challenge three-life enforcement

Each account gets three Daily Challenge lives per Eastern day. Starting a run consumes one. The leaderboard keeps the highest finalized score.

1. Start the day with three fish. Start one Daily swim. One fish should be gone when you return to the menu, whether you die immediately or finish the course.
2. Use the second and third lives. After the third start, the Daily control should stop offering another swim and should show that the day is complete.
3. Force-quit and relaunch, including once with airplane mode on. A fourth swim that Eastern day should not start. Existing Weekly and Monthly scores should still be listed.

### Interrupted Daily Challenge start recovery

1. Tap Daily Challenge and force-quit while the start is still connecting, before the swim appears. Relaunch and open Daily Challenge again. That same life should resume, or the menu should still show the life if the start never landed. A second life must not be consumed for the one tap.
2. Repeat once with airplane mode turned on at the moment of the tap. Restoring the connection should finish that same start or return to the menu with the life still available.
3. After three lives are actually used, an interrupted tap must not create a fourth swim.

### Daily score persistence

1. Finish a Daily life with a score while online. Open the Daily leaderboard. That score should be listed, and a lower later life should not replace a higher one.
2. Finish another life in airplane mode. The results screen can show the score before the leaderboard does. Restore the connection and return to the menu. The score should be submitted without playing the course again, and the fish count should not drop a second time.
3. Force-quit on the results screen of an online Daily finish, then relaunch online. The score should still reach the Daily leaderboard.

### Daily Missions

1. Die on a short Unlimited run that does not enter a dive. A pipe, survival, coin, or run card should move, and the run should not stay pending once the phone is online.
2. Play one Unlimited run that enters a Deep Dive and dodges at least one obstacle. The current cards are still the pipe, survival, coin, and run missions. The dive run should record rather than sit forever. A Deep Dive card is not expected until those definitions exist on the server.
3. Reach a card goal and claim it once. The reward should be 5, 10, or 20 for that slot. Claim the same slot again. The balance should not increase a second time.
4. The mission countdown should point at the next Eastern midnight.
5. Finish a short Unlimited run in airplane mode, then restore the connection on the menu. Progress should catch up once. Playing the same run again should not be required, and the reward should not be applied twice.

### Leaderboards

1. After a finalized Daily score, open Daily, Weekly, and Monthly. The new Daily score should be on Daily. Weekly and Monthly should still list existing scores.
2. Change the display name, finalize another score, and confirm the new name is what the board shows for that score.
3. Open the boards once in airplane mode. They may show the last loaded list or a waiting state. Restoring the connection and opening them again should refresh them.

### Rewarded advertisement lifecycle

The SDK earned callback is the authority. Airplane mode, a dropped connection, or leaving the results screen does not by itself decide the bonus. An updated coin total on screen shows the in-memory wallet only. It does not prove the bonus was written to the save.

1. On an Unlimited run, collect at least one coin and die while a rewarded ad is available. Note the coin total before Yes.
2. Close the ad before the SDK reports that the reward was earned, or lose connectivity before that callback. The bonus should not be added. Coins already collected during the swim stay.
3. Let the video finish and confirm the reward was earned, then turn on airplane mode. The original run's bonus should be added once. A later retry of the same offer should not add it again.
4. If the total on screen increases but the app is killed before the save finishes, relaunch and check the total. A total that returns to the pre-bonus amount was not durably saved.
5. After the bonus has been saved, force-quit and relaunch. The total should still include that one bonus. A second copy of the same callback should not increase it.
6. On a diagnostic build, the ad should be Google's official rewarded test ad. On a production build installed on a registered test device, the live unit should still show the test-ad label.

### Reward persistence across scene transitions

1. Earn the rewarded bonus, then leave the results screen for the menu before the coin total has been on screen for long. The menu wallet should include that one bonus.
2. Earn the bonus and immediately start another Unlimited run. The new run's coin count should be its own coins. The bonus from the previous run should already be in the wallet, not added to the new run, and Yes on the new offer should stay unavailable until the previous session is paid, fails, or the foreground wait ends.
3. Force-quit during the ad, before the earned callback. Relaunch. The bonus should not appear. There is no automatic makeup grant.

### Background and resume

1. Send the app to the background during an Unlimited swim, wait several seconds, and resume. The run should still be the same run.
2. Send the app to the background during a Daily swim and resume. That should not consume an extra life.
3. After an earned ad, send the app to the background during the short foreground wait. That background time should not be consumed. On resume, the same callback should still pay inside the remaining foreground time.
4. Background the app on the menu and resume. Coins, cosmetics, mission progress, and the Daily fish count should be unchanged.

### Network queue recovery

1. Turn on airplane mode, finish a Daily life, and force-quit. Relaunch still offline. The fish count and the local score should be intact. Restore the connection and open the menu. The score should be submitted once.
2. Turn on airplane mode, finish a short Unlimited run, and leave the app. Restore the connection. Mission progress should submit once after the menu can reach the network.
3. Finish a Daily life online, then immediately turn on airplane mode and relaunch. When the connection returns, an already accepted score should not be submitted as a second score, and the life should not be spent again.

## Fault-injection cases

These cases are covered by the headless suite. They need a replaced HTTP client, a save fault, or a deliberate partial file write. A normal TestFlight install cannot produce them, and the export must not grow a control that does.

- A torn ghost-replay write, or a replace that fails after the temporary file is written. The previous replay file has to remain readable.
- A corrupt primary replay file with a good backup beside it.
- A ghost insert whose response is lost after the server may have stored the row. The client keeps that upload and does not post it again. Server-side idempotency is a Phase 3 item.
- Ghost HTTP 408, 429, and 5xx responses, a terminal 422, and an account mismatch that must not upload.
- A mission queue already holding 40 active runs and 40 held runs. A further valid run is refused and counted. Older unsubmitted runs stay.
- A mission `Retry-After` that waits out that one run without blocking the others, and a duplicate flush that must not post twice.
- A Daily finalize that comes back invalid, which stays stored and is not retried, and a finalize whose owner does not match the signed-in account.
- A profile save that fails mid-write and is retried without dropping the pending rows.

## After the session

Playing will increase attempt, score, and mission counts. That increase is expected. Run `production_postflight.sql` only to confirm definitions 46–90 are still absent. Watch the API logs for `PGRST202`, `PGRST203`, and mission replies with reason `rejected` on a normal short run.
