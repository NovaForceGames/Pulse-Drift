# Android production 1.1.1 (111): iOS Build 14 game parity

- Successor branch: `android-production-1.1.1`, based on production 110 at `f1606b4ae6e29814500416dfe76140e351904887`. The older production branch, closed test, `main`, iOS branches and iOS project are untouched.
- Reference: `v1.1-offline-assets` HEAD `21b997340768ca60a80a8915e26e7f73f7f64283`. PR #7 merge `a14cd2a578303a847fb1026fc68dd80a663b3f7f` has the same `ios/PulseDrift/Game` tree, `8435a9ca5a673ee272440db037973dc9cbb87039`.
- Android source game files match that tree except for the Android-only `android-platform.js` and privacy replacement. At build time, SHA-checked Android overlays preserve locale, offline navigation and lifecycle handling. The packaged policy is a byte-for-byte copy of the repository-root `privacy.html` (Android AdMob/UMP disclosure), not the iOS policy.
- All six requested features are in that tree: Level 1 marking removal and tail-only Level 2 roundel; exclusive RETURN control layout; landed 360° camera and one-tap Normal View; small left Level 1 radio captions; the RETURN/approach/landing music behavior; and Build 14 RETURN entry input reset and music recovery changes.
- The isolated Android host retains its native soundtrack for Level 1 only and pauses it when leaving Level 1. Carrier Strike uses the exact Build 14 web playback path at the packaged local HTTPS origin; the iOS file/WKWebView audio condition is not true there. The existing Android foreground/pause/locale hooks remain.

## Reproduce the unsigned build

Use Java 17+, Gradle 8.13 and Android SDK platform 36 / build-tools 35.0.0.

```sh
PULSE_SIGN_RELEASE=0 gradle --no-daemon -p android-production :app:bundleRelease
python3 scripts/android-production/verify-bundle.py \
  android-production/app/build/outputs/bundle/release/app-release.aab \
  --bundletool /path/to/bundletool-all-1.18.3.jar
```

Expected package `games.novaforce.pulsedrift`, code `111`, name `1.1.1`, minSdk `24`, targetSdk `36`, no requested permissions, and no upload signature. The verifier also compares the complete generated game asset set and the Android policy byte-for-byte against the AAB. Signing is separate, through the team's existing **android-distribution** flow using the approved commit and Play upload key; the closed-test track is out of scope. Device QA should cover the RETURN selection / sound / pause-resume, layout in both orientations and, opportunistically, Level 1 touch latency. Chromium and bundle validation do not measure physical phone touch latency.
