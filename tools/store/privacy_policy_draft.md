# ReefRun Privacy Policy

The published policy is https://lunarent.gg/privacy. Effective date on that page: 10 December 2026. Contact: lunarentertainment@lunarent.gg. ReefRun is intended for a general audience and is not specifically directed toward children under 13. The production delete-account function is deployed. This file is the earlier draft. Do not replace the published page with it.

Last updated: [YOU SUPPLY THE PUBLICATION DATE]

This policy describes ReefRun, published by Lunar Entertainment. It covers the iOS app and the data the app sends to our game service. It is written for the release we intend to ship. Where a feature is not in the current build, the draft says so.

## Who we are

Lunar Entertainment publishes ReefRun.

Contact for privacy requests: [YOU SUPPLY A SUPPORT EMAIL OR A CONTACT FORM URL]

Postal address: [YOU SUPPLY ONLY IF YOU WANT IT IN THE POLICY. This draft does not invent one.]

## Who the game is for

[YOU SUPPLY THE INTENDED AUDIENCE. The app does not ask for a birth date. The advertising setup does not label the player as a child. If ReefRun is directed at children, or you want a minimum age, that choice changes this section, the App Store age rating, and the advertising setup. Do not publish a children's claim until you decide.]

## Information the game uses

### Account

When online features are used, the app creates an anonymous account with our game-service provider, Supabase. You do not enter an email address or a password. The account has an identifier created by that service. A session is stored on your device so the same account can be used again.

The current source has an Account control that asks for confirmation before deleting the anonymous account. The server function that performs the delete is written and not deployed. Do not publish the deletion section below until that function is deployed and the control is in the build you submit.

### Name you choose

You can choose a display name. That name is stored with your account and can appear on leaderboards and on ghost replays that other players download. It is a name you type. The game does not ask for your legal name.

### Gameplay stored on the server

For the signed-in account, the game can store:

- Scores for the daily, weekly, and monthly leaderboards.
- Daily Challenge attempts, including when an attempt starts and finishes and the score for that attempt.
- Daily Mission progress, including pipes passed, time, coins collected in a run, and Deep Dive activity such as dives entered, time underwater, lane changes, and obstacles passed.
- Ghost replays, which the app is built to store as the timing of swim taps, the score, the course seed, the course and physics versions, the display name, and the fish and hat shown on that replay. Deep Dive taps are not included. The current production inventory did not show a ghost table, so other players cannot download a replay until that storage exists. Offline copies can still stay on the device.
- A referral code if you use the share card. The share message can include your score and a link that begins with `https://lunarent.gg/?ref=` followed by that code.

The game does not send your contacts, photos, precise location, or a microphone recording.

### Information kept on your device

The app stores a local save. That save can include coins, owned cosmetics, settings, your best scores, unfinished uploads, and the anonymous session. Cosmetics and the coin balance are kept on the device. A modified local save does not change another player's score.

Uninstalling the app removes the local save. It does not, by itself, delete the anonymous account or the rows stored on the server.

### Advertising

ReefRun uses Google AdMob to show rewarded advertisements. Watching an ad is optional and can grant coins on the device. The app asks Google's User Messaging Platform to check whether a consent form is required, and it shows that form when Google says one is available. When Google says privacy options are required, the home screen shows an Ad Privacy control that opens those options.

Every rewarded request asks Google for a non-personalized ad. The Poing plugin passes that signal through to the Google Mobile Ads SDK. Google's description of non-personalized ads says those requests can still use a mobile advertising identifier for frequency capping and aggregated reporting. The Google Mobile Ads SDK ships its own privacy manifest with tracking enabled. This draft therefore does not call the current build non-tracking.

The iOS export declares tracking. Its tracking-usage text says Google may use the identifier to measure rewarded ads and limit how often they appear, and that ads are not personalized. The privacy manifest is generated with tracking enabled and the Google ad domains used by AdMob. The game does not call Apple's tracking prompt itself. Google's consent form presents that prompt only when an IDFA message is published in AdMob and the system has not already asked. Refusing that prompt, when it appears, limits the identifier Apple provides. It does not remove the SDK's tracking declaration.

[YOU CONFIRM BEFORE RELEASE: that an IDFA message is published in AdMob. The App Store privacy answers for this build should say the app tracks, matching the export and the SDK.]

AdMob and its partners process advertising data under Google's policies. The app does not receive your advertising identifier in its own logs. We do not run a separate analytics or crash-reporting service in the current project.

The advertising request is made only after the consent check allows it. A consent failure does not count as permission.

### Sharing

You can open the system share sheet with an image card. The message can include a score and the referral link. Whatever you send through that sheet is handled by the app you choose, such as Messages or Mail.

## How we use this information

We use the account and gameplay data to run leaderboards, Daily Challenges, Daily Missions, ghost replays, and referral rewards. We use advertising data to show and measure rewarded ads, subject to the consent and tracking choices above.

We do not sell your information. [YOU CONFIRM THIS SENTENCE. It matches the current project, which has no sale of data, but it is your legal statement.]

## Who receives it

- Supabase, which hosts the account and the game database. [YOU SUPPLY THE SUPABASE PROJECT REGION IF YOU WANT IT NAMED.]
- Google, through AdMob and the User Messaging Platform, when ads or consent forms are requested.
- Other ReefRun players, who can see a display name and score on a leaderboard and can download a ghost replay for a shared course.
- Apple, when the app uses system features such as the share sheet or a tracking prompt.
- A person you pick in the share sheet, if you choose to send the card.

## How long we keep it

Server data for an account is kept until that account is deleted, except where the law requires a longer or shorter period. [YOU SUPPLY ANY SPECIFIC RETENTION PERIOD YOU ARE LEGALLY REQUIRED TO STATE. This draft does not invent one.]

Local data remains on the device until you delete the app, clear the save, or the in-app delete control finishes a confirmed server deletion and then clears the save. A failed or unconfirmed delete leaves the local save in place.

An access token that was already issued can remain usable until it expires even after an account is deleted. Supabase documents that deleting the user removes the refresh session, and that an already issued access token lasts until its expiry.

## Deletion

Do not publish this section as a live feature until the server delete function is deployed and the submitted build contains the Account control.

The current source has an Account control. It explains that deletion is permanent, and it asks you to cancel or confirm. While the request is in progress, the control shows that it is deleting the account. After the server confirms deletion, the app clears the local save and the session on that device. If the connection fails, or the response does not confirm deletion, the local save stays and the app does not start a replacement online account. A generic sign-in failure is not treated as a completed deletion. Confirming again is safe if the account was already removed.

The server function is written and not deployed. It deletes only the account identified by that device's sign-in token. It does not accept an account id from the request body. The privileged server key stays on the server.

When the function is deployed, deletion is meant to remove that account and the leaderboard, mission, profile, and Daily Challenge rows tied to it by the live foreign keys. Ghost storage is not in the production inventory that was returned, so this draft does not claim a ghost row is deleted until that inventory says the table exists. Coins, cosmetics, and local progress on the device are cleared only after the server confirms deletion.

Until the function is deployed, email [YOU SUPPLY THE SAME CONTACT] to ask for deletion. Apple's current guideline says a general entertainment app should not require an email as the only way to delete an account. The email option is a temporary manual path, not the App Store solution.

## Your choices

- You can play without watching an ad.
- You can dismiss or decline a consent form. Ads that need consent are not requested when consent is missing.
- When the Ad Privacy control is visible, you can reopen Google's privacy options.
- You can refuse Apple's tracking prompt if it is shown. Rewarded ads can still be requested when the consent check allows them. Those requests ask for non-personalized ads. That refusal does not make the advertising setup non-tracking.
- You can choose not to set a display name, not to share a card, and not to use online features. Offline play keeps the local save and does not update the leaderboards.
- After the server delete function is deployed, you can delete the anonymous account from the Account control. Until then, this choice is not available in a live game.

## Children

[YOU SUPPLY THIS SECTION AFTER YOU CHOOSE THE AUDIENCE. If the game is not directed at children, say the intended audience you chose and say that you do not knowingly collect personal information from children. If it is directed at children, this draft is not sufficient: the advertising configuration and this policy both have to change.]

## Changes

We will update the date at the top when this policy changes. The current copy will be on [YOU SUPPLY THE PUBLIC PRIVACY POLICY URL].

## This draft and the store form

The App Store privacy questionnaire must match the build you submit. The current export marks gameplay content and a user id as collected and linked to the user, and it marks a device id, product interaction, and advertising data as used for tracking. Change those answers if you decide the released app does not track.
