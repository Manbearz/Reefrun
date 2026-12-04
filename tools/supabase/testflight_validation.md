# TestFlight validation

Run this only after `tools/supabase/production_postflight.sql` has no `FAIL` rows. Use a TestFlight account, not a public player's account. Do not use this list as a production SQL script.

The rewarded-ad coin bonus is added on the device by `GameSession.add_coins`. It is not a Supabase RPC. The migration does not change it. Daily Mission coins are separate: they are the 5 / 10 / 20 / 25 server rewards, not the ad bonus.

## Before playing

- Install the build that sends the twelve-field mission body and accepts long Unlimited runs.
- Sign in with the test account.
- Note the mission board: three cards, their progress, and the countdown.
- Note the spendable coin total on the device.

## Daily Challenge

1. Start one Daily Challenge. The swim should begin.
2. Finish it. The completion screen should show a score.
3. Try to start Daily Challenge again with the same account. A second swim that day should not start.
4. Open the Daily leaderboard. The score just finalized should be visible.
5. Open Weekly and Monthly. Existing scores should still be listed. This deploy does not rewrite them.

## Unlimited runs and Daily Missions

1. Die on a short Unlimited run that does not enter a dive. The mission board progress for a pipe, survival, coin, or run card should move, and the run should not stay pending.
2. Play one Unlimited run that enters a Deep Dive and dodges at least one obstacle. The client may store those facts. The current server cards are still the existing pipe, survival, coin, and run missions, because mission ids 46–90 are not inserted by this migration. The dive run should record rather than stay pending. Do not expect a Deep Dive card to appear.
3. If a pipe card reaches its goal, claim it once. The reward should be 5, 10, or 20 for that slot. Claim the same slot again. The balance should not increase a second time.
4. Confirm the mission countdown still points at the next Eastern midnight, not the next 00:00 UTC.

## Rewarded ad

The SDK earned callback is the authority. Airplane mode, a dropped connection, or leaving the results screen does not by itself decide the bonus. An updated coin total on screen shows the in-memory wallet only. It does not prove the bonus was written to the save.

1. On an Unlimited run, collect at least one coin and die while a rewarded ad is available. Note the coin total before Yes.
2. Interrupted before a reward. Close the ad before the SDK reports that the reward was earned, or lose connectivity before that callback. The bonus should not be added. Coins already collected during the swim stay.
3. Earned before connectivity is lost. Let the video finish and confirm the SDK earned callback. Then turn on airplane mode. The original run's bonus should be added once. A later retry of the same offer should not add it again.
4. In memory, not yet durable. If the total on screen increases but the app is killed before the save finishes, relaunch and check the total. A total that returns to the pre-bonus amount was not durably saved. The log line `bonus pending save` means the same thing.
5. Durably saved. After `bonus saved`, force-quit and relaunch. The total should still include that one bonus. A second copy of the same callback should not increase it.
6. Leave and come back. After the ad leaves, return to the menu or start another Unlimited run within 15 seconds of foreground time. A late earned callback should add the original run's coins, not the newer run's coins. Yes on the newer offer stays unavailable until that session is paid, fails, or those 15 foreground seconds end. Unlimited swimming and the menu stay available during that wait. They stay blocked only while the native ad is actually on screen.
7. Background. Send the app to the background during the 15-second wait. That time should not be consumed. Resume and the same callback should still pay inside the remaining foreground time.
8. No callback at all. Force-quit during the ad, before the earned callback. Relaunch. The bonus should not appear. There is no automatic makeup grant.
9. Do not treat the ad bonus as a Daily Mission claim. It should not change `mission_reward_coins`.
10. On a registered test device, the production iOS unit should still show Google's test-ad label.

## After the session

- Run `production_postflight.sql` again only if you need to confirm definitions 46–90 are still absent. Playing will increase attempt, score, and mission counts. That increase is expected and is not a migration failure.
- Watch the API logs for `PGRST202`, `PGRST203`, and mission replies with reason `rejected` on a normal short run.
