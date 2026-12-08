# Pulse Drift Android 1.1.2 (112) — AdMob handoff

Base: `android-production-1.1.1` at `06c799fd0eaceafa41388ce7e6ef96ae2616caaa`. New branch: `android-production-1.1.2-ads`. Build 14 game files under `android/production-game` remain byte-identical. The Android staging script adds a small local screen observer and uses the updated Android privacy page. The closed test, iOS and main are not changed.

## Build / production IDs

From the repo root:

```sh
gradle --no-daemon -p android-production :app:testReleaseUnitTest :app:bundleRelease
node scripts/android-production/test-ad-screen.cjs
python3 scripts/android-production/verify-bundle.py android-production/app/build/outputs/bundle/release/app-release.aab --bundletool /path/to/bundletool.jar --admob
```

The default AAB is **unsigned with official Google sample IDs**. Test it with those IDs. Do not publish it. To generate the production candidate, prepare a properties file outside the checkout with these three entries from the same existing Android AdMob app:

- `APP_ID`: Android AdMob application ID (contains `~`), inserted into `com.google.android.gms.ads.APPLICATION_ID` in the manifest.
- `BANNER_UNIT_ID`: Android banner ad unit (contains `/`), inserted into `BuildConfig.BANNER_UNIT_ID`.
- `INTERSTITIAL_UNIT_ID`: Android interstitial ad unit (contains `/`), inserted into `BuildConfig.INTERSTITIAL_UNIT_ID`.

Supply all three together with a single Gradle argument: `-PPULSE_ADMOB_IDS_FILE=/absolute/path/pulse-admob.properties`. Do not sign the sample bundle. The existing owner-approved `android-distribution` signing job must build **this exact source commit** with the ID file, versionCode 112 (verify Console's current maximum first), and versionName 1.1.2. Existing signing workflows are not changed or dispatched by this branch. Do not change any closed-test track. Validate the exact signed production artifact separately; it has a different SHA from the QA AAB.

## Consent and placement QA

Use a fresh install with Google sample IDs. Test consent required, opt-out, no form required, offline/no network, and Privacy choices. No Mobile Ads initialization or requests until UMP resolves in the current run and permits requests. UMP supplies the region/consent signals, so personalized, non-personalized or limited ads follow Google's result; an unavailable result leaves ads off, with no cached-consent override. Configure and publish the actual region messages in the AdMob console before signing the live-ID build.

Ads use native layout, not the isolated game WebView. Banner space is reserved only while a loaded banner is visible on the main menu or a results screen. No paused/active gameplay ads. A ready interstitial can show at a newly completed run or at a deliberate exit from pause to the menu, never on first launch or to resume play; asynchronous load has no right to present one later. Check both levels in portrait and landscape, at least two terminal events within 180 seconds and one after, decline/revoke and relaunch, and verify no request before consent. Device SDK delivery, UMP region views, and Level 1 input response need real device QA.

## Android privacy / Google Play

The root `privacy.html` is the exact file copied into the AAB. It describes Android production ads in English and Turkish and distinguishes the prior web prototype. The branch does not publish the live policy URL. Verify the public Google Play privacy link points at the new wording before release.

[Google Play disclosure for Google Mobile Ads SDK (Legacy)](https://developers.google.com/admob/android/privacy/play-data-disclosure): Google automatically collects and shares IP address (can infer **approximate location**, no GPS permission requested for ads), **app and ad interactions** (launches, taps, video views), **crash logs and other performance diagnostics** (launch time, hangs, energy usage), and **device or other identifiers** (Android advertising ID, app set ID and, where applicable, account identifiers on the device). Purposes: advertising, analytics/measurement, and fraud prevention; Google says data are encrypted in transit. UMP processes the user's ad privacy choices. The game does not send its scores or audio settings to AdMob. No extra mediation or analytics SDK is integrated by the app code.

If Play still says “no ads” or “no data collected/shared,” that conflicts with this package. Review the current actual Play Data safety, Ads and advertising ID declarations and live privacy URL before upload. Account-side settings, saved Console answers and the live URL are not verified in this source handoff.

The merged SDK adds `ACCESS_ADSERVICES_AD_ID`, `ACCESS_ADSERVICES_ATTRIBUTION`, and `ACCESS_ADSERVICES_TOPICS` in addition to `INTERNET`, `ACCESS_NETWORK_STATE`, and Google Play services `AD_ID`. Ads SDK dependencies also merge `WAKE_LOCK`, `FOREGROUND_SERVICE`, and the package-local `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` guard. The installer does not ask users for a location or other dangerous runtime permission. Review actual AdMob account options before the final Data safety submission.
