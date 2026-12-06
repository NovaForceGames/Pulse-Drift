#!/usr/bin/env bash
# An isolated Linux GitHub runner and fresh API 35 AVD only; never a personal device.
set -euo pipefail
bundle="$1"
bundletool="$2"
[[ "$GITHUB_ACTIONS" == true && "$RUNNER_OS" == Linux ]]
[[ -w /dev/kvm ]]
sdk="${ANDROID_HOME:?}"
sdkmanager="$(find "$sdk/cmdline-tools" -type f -name sdkmanager | sort -V | tail -n 1)"
test -x "$sdkmanager"
"$sdkmanager" --sdk_root="$sdk" --install 'emulator' 'platform-tools' 'system-images;android-35;google_apis;x86_64'
export PATH="$sdk/platform-tools:$sdk/emulator:$PATH"
scratch=$(mktemp -d "$RUNNER_TEMP/pulse-device-qa.XXXXXX")
export ANDROID_AVD_HOME="$scratch/avd"
mkdir -p "$ANDROID_AVD_HOME"
cleanup(){
  rc=$?
  if ((rc)); then
    adb devices -l || true
    if [[ -f "$scratch/emulator.log" ]]; then tail -90 "$scratch/emulator.log"; fi
  fi
  adb -s emulator-5574 emu kill >/dev/null 2>&1 || true
  rm -rf -- "$scratch"
}
trap cleanup EXIT
printf 'no\n' | "$(dirname "$sdkmanager")/avdmanager" create avd --name pulse-drift-qa   --package 'system-images;android-35;google_apis;x86_64' --device pixel_2 --force
emulator @pulse-drift-qa -port 5574 -no-window -no-snapshot -no-boot-anim -noaudio   -gpu software -feature -Vulkan -accel on -cores 2 -memory 3072 >"$scratch/emulator.log" 2>&1 &
device=emulator-5574
adb_device(){ adb -s "$device" "$@"; }
timeout 120 adb -s "$device" wait-for-device
for i in $(seq 1 120); do
  [[ "$(adb_device shell getprop sys.boot_completed | tr -d '\r')" == 1 ]] && break
  sleep 2
done
[[ "$(adb_device shell getprop sys.boot_completed | tr -d '\r')" == 1 ]] || { tail -60 "$scratch/emulator.log"; exit 1; }
adb_device shell settings put global device_provisioned 1
adb_device shell settings put secure user_setup_complete 1
adb_device shell settings put global window_animation_scale 0
adb_device shell settings put global transition_animation_scale 0
adb_device shell settings put global animator_duration_scale 0
adb_device shell input keyevent KEYCODE_WAKEUP
adb_device shell wm dismiss-keyguard
adb_device shell input keyevent KEYCODE_MENU
adb_device shell settings put system screen_off_timeout 1800000
adb_device shell cmd connectivity airplane-mode enable
adb_device shell svc wifi disable
[[ "$(adb_device shell settings get global airplane_mode_on | tr -d '\r')" == 1 ]]
# Ephemeral emulator signature only. Never the Play upload key; no APK artifact is retained.
keytool -genkeypair -noprompt -alias pulse-emulator-only -keyalg RSA -keysize 2048   -keystore "$scratch/qa.p12" -storetype PKCS12 -storepass pulse-local-fixture   -dname 'CN=Pulse Drift emulator smoke only' -validity 2 >/dev/null 2>&1
java -jar "$bundletool" build-apks --mode=universal --bundle="$bundle" --output="$scratch/qa.apks"   --ks="$scratch/qa.p12" --ks-key-alias=pulse-emulator-only --ks-pass=pass:pulse-local-fixture --key-pass=pass:pulse-local-fixture
unzip -p "$scratch/qa.apks" universal.apk >"$scratch/qa.apk"
adb_device install "$scratch/qa.apk"
export PULSE_QA_ANDROID_SERIAL="$device"
python3 scripts/android-production/verify-emulator-ui.py
