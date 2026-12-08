# Pulse Drift iOS 1.1 — AdMob handoff

Baseline: iOS Build 14, branch v1.1-offline-assets, commit 21b997340768ca60a80a8915e26e7f73f7f64283.
The two game HTML documents, music, and other gameplay assets are unchanged. Only the bundled iOS privacy policy text changes in the game folder. Android, submitted 1.0 (4), upload/sign workflows and App Store records are not touched. This is an unsigned source candidate, not a distribution package. Allocate the next unused build number when preparing an authorized distribution candidate.

## Set these three production values

All values are in ios/PulseDrift/Ads.xcconfig and can be overridden on the xcodebuild invocation in one line:
    PULSE_ADMOB_APP_ID=... PULSE_ADMOB_BANNER_ID=... PULSE_ADMOB_INTERSTITIAL_ID=...

Use the existing account's **iOS** AdMob app ID (tilde), a banner unit (slash), and an interstitial unit (slash). One banner unit serves menu and result surfaces. The checked-in defaults are official Google sample IDs only. Do not ship any sample IDs. Configure the app's UMP privacy messages in AdMob before release; use the native ATT prompt in this branch and do not configure a duplicate UMP IDFA prompt. The SDK is pinned to Google Mobile Ads 13.12.0 and UMP 3.1.0. No mediation adapter or publisher-provided user IDs are configured.

## App Privacy review (not submitted)

According to [Google's SDK 13.12.0 disclosures](https://developers.google.com/admob/ios/privacy/data-disclosure), the SDK may process:
- **Coarse Location**: approximate location including IP-derived location (the app does not request location permission).
- **Device ID**: IDFA when authorized, as well as app-/developer-scoped IDs as applicable.
- **Advertising Data**: impressions and ads seen or related events.
- **Product Interaction / Other Usage Data as applicable**: launches, taps and video/ad interactions.
- **Diagnostics**: crash and performance data (launch time, hangs, energy usage) and related diagnostics.

Compare the signed candidate's combined Apple privacy report and actual AdMob configuration against existing App Privacy answers; do not reuse a blanket “no data collected” or “no tracking” declaration for this ads branch. Purposes include third-party advertising, measurement, analytics and SDK diagnostics, depending on type. ATT denial does not mean the SDK collects zero data. The ATT-denied path requests non-personalized ads only after UMP permits requests. UMP decisions may make inventory further restricted or unavailable. No player account, precise GPS, player high score or audio setting is sent by this integration. Keep the future public policy consistent with the bundled iOS policy at review time; no public policy URL was changed by this branch.

## Verify with Google test units first

1. Fresh install: launch in UMP-required and not-required test geographies. No ad loading before successful consent update, any required form, and ATT completion. Declined ATT, blocked tracking, declined/withdrawn UMP, offline and no-fill do not block gameplay. If UMP disallows ads, test that neither placement loads. If one is permitted, inspect the request configuration for non-personalized behavior with ATT denied.
2. Menu and completed game/debrief screens show a non-overlapping test banner when filled; active flight, pause, and the pre-debrief cinematic have none. Check both orientations, including smallest supported iPhone.
3. Test a finished Level 1 run, Carrier debrief, restart and returning to menu. Fullscreen test ads may appear only at safe session transitions, not the first cold menu or delayed after a new game begins. Rapid repeats and relaunch within 180 seconds cannot show a second fullscreen ad.
4. Use Privacy Choices when required: prior loaded ads are discarded and requests use the updated consent state. Check ATT allowed and denied; UMP sample app may not provide all geo forms, so use the existing production app ID with Google's test units for form QA if needed, not live ad units.
5. Use the existing unsigned iOS build and simulator smoke checks. Run the placement contract tests with "node --test ios/tests/placement-bridge.test.cjs". No signing or upload for QA.
