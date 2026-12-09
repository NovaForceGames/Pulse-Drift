# Pulse Drift Premium (Android) — Muse handoff

Base: `android-production-1.1.2-ads` at `0842be9d599ea264d3c334a45735cac1822de7ba`. Branch: `android-premium-annual`. Scope is Android native only; existing game inputs, closed test, iOS and signing/publishing workflows are unchanged. The QA bundle retains the base version 112/1.1.2; allocate a higher available version code on the owner-approved Play distribution pass, not by publishing this QA bundle.

## Configure in Play Console (Muse only)

- Create subscription `games.novaforce.pulsedrift.premium.yearly`, “Premium,” with one available auto-renewing **yearly** base plan and USD **$1.99/year** in the US. The app uses a single-phase, non-promotional base plan with a P1Y recurring interval and displays the storefront’s localized price; no price or offer token is embedded.
- Prepare a Play license tester and approved matching build for end-to-end QA. The app never purchases automatically; subscribe launches the official Play purchase UI. Restore rechecks current purchases for the device's Play account. A cancelled renewal remains entitled during the already-paid period; purchase pending, suspended or expired does not grant entitlement. Do not use a real payment method for QA.
- The app asks Google Play on resume, after billing events, on manual restore, and periodically in the foreground. Unknown, unavailable or unverified state does not request ads. A successful active result immediately discards existing AdMob placements/preloads. A successful inactive result can serve permitted ads at the original safe placements. Keep UMP consent and Privacy choices available to Premium users. The Android host has no rewarded placement.
- Play client state is the device-side source for this scoped implementation; no local flag, API key, backend, RTDN, or distribution signing comes with it. For authoritative anti-tamper verification and cross-platform access, a separately scoped backend and the appropriate Store APIs are needed. Neither store activates the other platform.

## Checks

Local/CI (no signing, no app store uploads):

```sh
PULSE_SIGN_RELEASE=0 gradle --no-daemon -p android-production :app:testReleaseUnitTest :app:bundleRelease
node scripts/android-production/test-ad-screen.cjs
python3 scripts/android-production/verify-bundle.py android-production/app/build/outputs/bundle/release/app-release.aab --bundletool /absolute/path/bundletool.jar --premium
```

On a Google Play license-test device, record screenshots of **menu card**, **store price and annual renewal** and **Premium active**. Check approved test purchase, pending, cancelled checkout, restore after reinstall with same account, cancel renewal before expiration (still ad-free), expiration or suspension (ads may return if UMP permits), Play offline (no ads), UMP choices while Premium, and no ad requests even from an old async preload. Store-side states and real device screenshots are not verified by the host CI. See [Google Play Billing testing](https://developer.android.com/google/play/billing/test).
