# ReefRun App Store listing draft

The privacy URL, support URL, contact email, and audience are recorded below. The copyright line is still blank. Do not paste this into App Store Connect until that line is filled in. The text below uses features that are in the game. It does not claim real-time multiplayer or chat. The production delete-account function is deployed. Layout 5 cutover is not approved.

## Name

ReefRun

## Subtitle

Swim the reef. Last one up.

## Promotional text

Tap to climb the reef. Drop into a twenty-second Deep Dive, spend three tries on the daily course, and keep the fish and hat you earn. Rewarded ads are optional.

## Description

ReefRun is a one-hand swimming game in portrait.

Tap to swim up through the reef. The current keeps moving, and the gaps keep coming. Coins picked up along the way stay on your device and can be spent on a fish or a hat.

A run can drop into a Deep Dive: five lanes, twenty seconds, and a different set of obstacles. When the dive ends, the swim continues.

The Daily Challenge is one course for the day and three attempts. Daily Missions record what happened in a run, including pipes, coins, and time underwater. Leaderboards show daily, weekly, and monthly scores under the display name you choose.

Swim ghosts can play back another player's swim taps on the same course. They do not replay Deep Dive taps. Ghost upload depends on server storage. The production inventory returned so far did not list a ghost table, so do not promise that other players' replays are available until that storage is confirmed.

You can play offline. Scores, missions, and ghosts need a connection to upload.

There is no real-time multiplayer and no chat. An anonymous account is created when online features are used. You do not choose a password.

Rewarded ads are optional. Watching one can add coins on the device. A consent form appears when Google's User Messaging Platform says one is required, and Ad Privacy appears on the home screen when privacy options are required.

## Keywords

swim,fish,reef,arcade,one hand,daily,leaderboard,ocean

## Category

Primary: Games. Secondary is your choice between Casual and Arcade.

## Copyright

[YOU SUPPLY THE COPYRIGHT LINE. This draft does not invent a year or a legal name.]

## Reviewer notes

ReefRun creates an anonymous account when online features are used. There is no password and no email login.

Rewarded ads are optional. They are not required to play, to finish a run, or to keep coins already earned. The production iOS ad units are the AdMob units in the shipping configuration. A diagnostic build, if you install one, uses Google's test rewarded units. Do not expect a production ad fill on a diagnostic build.

The home screen has an Account control. Privacy Policy opens https://lunarent.gg/privacy and Support opens https://lunarent.gg/support. Both rows use the system browser through `OS.shell_open` on iOS, Android, and web. The production delete-account function is deployed. In-app deletion is the account-deletion path for review. The support email is lunarentertainment@lunarent.gg and is not the only deletion path.

The game is portrait. It currently targets iPhone and iPad. Safe areas come from the system display insets.

There is no real-time multiplayer. Leaderboards and swim-ghost playback are stored scores and replays.

## Screenshot capture checklist

Capture portrait screenshots from a release-like build. Do not include the Godot editor, the DAILY TEST button, debug text, or a diagnostic ad overlay.

Required sizes while iPad remains enabled:

- iPhone 6.7-inch display, portrait. Use a current 6.7-inch or 6.9-inch iPhone screenshot size accepted by App Store Connect.
- iPhone 6.1-inch display, portrait, if App Store Connect still asks for that slot.
- iPad 13-inch display, portrait. Apple requires an iPad screenshot set when the app runs on iPad. The export targets both iPhone and iPad (`targeted_device_family` 2).

Capture these screens, in this order:

1. A normal swim, with the fish in a gap and the score visible.
2. The Daily Challenge entry, showing three attempts.
3. A Deep Dive, showing the five lanes.
4. The fish and hat choice, with a cosmetic the player owns.
5. A leaderboard for the current day, with display names and scores.
6. The home screen, including Account, then the Account sheet with Privacy Policy and Support visible.

Check that the notch and the home indicator do not cover the score, the pause control, or the Account control.

## Suggested captions

- Tap to swim.
- Three tries. One daily reef.
- Twenty seconds under.
- Your fish. Your hat.
- Today's board.

## Privacy questionnaire

Match the answers to the build you submit. The current iOS export declares tracking.

Collected and linked to the user, not used for tracking:

- Gameplay content. Purpose: app functionality. Scores, daily attempts, mission progress, and the display name.
- User ID. Purpose: app functionality. The anonymous account identifier.

Collected and used for tracking:

- Device ID.
- Product interaction.
- Advertising data.

The export lists the Google ad domains `googleads.g.doubleclick.net`, `googleadservices.com`, and `googlesyndication.com`.

The rewarded request asks for a non-personalized ad. Do not answer that the app does not track. Google's description of non-personalized ads still allows a mobile advertising identifier for frequency capping and aggregated reporting, and the Google Mobile Ads SDK declares tracking in its own privacy manifest.

Not collected by the current project: name in the legal sense, email, phone, location, contacts, photos, audio, payment information, health, or browsing history. The display name is gameplay content the player types, not a legal name. The game does not sell data. Confirm that sentence yourself before you submit it.

Privacy Policy URL: https://lunarent.gg/privacy. Support URL: https://lunarent.gg/support. Both are set in `scripts/public_links.gd` and shown on the Account sheet.

## Age rating questionnaire

Do not invent a rating. Answer from the features below and the audience you choose.

- No realistic violence, no sexual content, no gambling, no unrestricted web view, and no chat.
- Display names are typed by players and shown on leaderboards. The game stores a short name and draws it with the sprite font. There is no profanity filter, no block control, and no report control. Answer the user-generated-content questions to match that.
- Rewarded ads are optional and are served by Google. Answer the advertising questions to match the live AdMob configuration, including whether an IDFA message is published.
- The app does not ask for a birth date. `tag_for_under_age_of_consent` is false. ReefRun is intended for a general audience and is not specifically directed toward children under 13. AdMob configuration was not changed for that statement.

## iPad

iPad support is enabled. Submission needs an iPad screenshot set, and the build must remain usable on iPad in portrait. Safe-area insets are read from the display. If you would rather ship iPhone only, change the targeted device family before the build you submit and drop the iPad screenshot requirement with it.

## Asset licensing inventory

- Game art, the Lunar splash, the app icon, and `assets/sfx` have no license file in the repository. You need a record that Lunar Entertainment can ship them.
- Godot Engine is MIT.
- The Poing AdMob plugin headers included in the repository are Apache-style. The Google Mobile Ads SDK is pulled by the iOS export and is subject to Google's terms.
- The plugin sample font NotoSansSC and `music.ogg` are sample files. They must not be shipped as game content.
- `node_modules` contains MIT, BSD, LGPL, and GPL audio-decoder packages. The iOS, Android, and web export filters now exclude `node_modules`, and a `.gdignore` file is already there. The next iOS workflow run fails if an exported project still contains that directory. This draft does not claim an IPA was opened.
