# Pulse Drift: Warzone — isolated Android 1.1 candidate

- Production branch: **android-production-1.1**. Closed-test baseline at
  **10fa7d792afa983cda30c0067e44a2cd1f7b1b6a** is unchanged. Do not merge this
  branch into the closed-test source or update its release in Play Console.
- Source parity: **iOS 1.1 build 10**, reference **a0b7b529f8cb1ad182c87c1089f1c0d479a327c0**.
- Application ID: **games.novaforce.pulsedrift**; version name **1.1**;
  target Android API **36**; min **24**. Candidate version code **110** is
  not a claim about which codes are already used in Play Console.
- Android production Gradle project lives in **android-production/**. Its
  native host is isolated in **android/app/src/production/** and packaged
  game content in **android/production-game/**. The two large iOS-reference
  HTML files are stored unmodified and receive hash-checked Android overlays
  from **android-production/overlays/** at build time. Production does not include
  AdMob demo IDs, ads/consent SDKs, analytics, or a test continue label.
  Preserve the bundled provenance and software notices.

## Build and verify on an authorized workstation

With Java 17+, Python 3, GNU patch, Gradle 8.13 and Android SDK Platform 36 / Build Tools 35:

```sh
gradle --no-daemon -p android-production :app:bundleRelease
python3 scripts/android-production/verify-bundle.py \
  android-production/app/build/outputs/bundle/release/app-release.aab \
  --bundletool /approved/path/bundletool-all-1.18.3.jar
```

The default build is **unsigned**, suitable for QA and not for Play Console.
Before the approved signing build, Muse checks the highest version code across
all Play tracks (including closed test), and gets this app's **upload**
certificate SHA-256 and its existing key through the secure vault. Do not create
a new key or re-use any iOS credentials. Set local environment variables
PULSE_SIGN_RELEASE=1, PULSE_UPLOAD_KEYSTORE, PULSE_UPLOAD_STORE_PASSWORD,
PULSE_UPLOAD_KEY_ALIAS and PULSE_UPLOAD_KEY_PASSWORD. Do not commit or share
them. Build with an explicit approved version code above all Play tracks:

```sh
gradle --no-daemon -p android-production -PPULSE_VERSION_CODE=APPROVED_NUMBER :app:bundleRelease
python3 scripts/android-production/verify-bundle.py \
  android-production/app/build/outputs/bundle/release/app-release.aab \
  --bundletool /approved/path/bundletool-all-1.18.3.jar \
  --version-code APPROVED_NUMBER --upload-cert-sha256 VERIFIED_FINGERPRINT
```

Only Muse uploads the signed artifact to the production release after the
owner's approval. The isolated CI workflow compiles and validates the unsigned
candidate. The only short-lived workflow artifact is encrypted for private
handoff with a transport public certificate (not the Play signing key). It
contains no signing credentials or publishing step.

## QA before the production application

Isolated CI also installs a disposable test-signed APK in an Android API 35
emulator. With airplane mode active it checks English, Turkish, English
fallback, entry into Level 1 and returning to its pause screen. The emulator
APK is not retained or signed with the Play upload key. This check does not
replace physical Android audio, rendering or controls testing.

1. Install a local QA APK or approved bundletool APK set on a test device.
   Boot offline in Turkish, English and one unsupported locale (English
   fallback); switch locale and verify the menu, result screen, missions and
   Carrier Strike switch with it. Verify local progress does not reset.
2. Check Level 1 skins, fictional BOMBA gameplay, mini missions, the persistent
   15,000-point Level 2 unlock, and return navigation from Carrier Strike.
   Check touch layout in portrait and landscape on the target device.
3. Start on user gesture; listen to the included offline score and game radio;
   lock/unlock and switch apps to check pause/resume, no double music and
   repeatable back navigation. Verify no ads, consent prompts or draft labels.
4. Use the Android production [store copy](pulse-drift-android-store-copy.md)
   and a public privacy URL matching android/production-game/privacy.html.
   Existing closed-test web privacy should not be repurposed silently.
5. Do not infer production eligibility from CI. Muse verifies Play Console's
   actual production-access date and declarations, then checks the resulting
   build and upload key against this app.

Sources: [Google Play upload key](https://support.google.com/googleplay/android-developer/answer/9842756),
[app update version code](https://support.google.com/googleplay/android-developer/answer/9859350),
[Android bundletool](https://developer.android.com/tools/bundletool).
