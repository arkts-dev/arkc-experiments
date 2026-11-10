#!/usr/bin/env bash
#
# Build, install, and launch the Gaze demo on Android.
#
# Usage:
#   run.sh device   first connected physical device (default)
#   run.sh emu      an emulator; boots $GAZE_EMU_AVD (default: first AVD
#                   found in ~/.android/avd) if none is running yet
#
# Environment:
#   GAZE_EMU_AVD        AVD name to boot when `emu` finds no running emulator
#   GAZE_EMU_HEADLESS=1 boot the emulator without a window (CI/remote)
#   ARKUI3_SDK_ROOT     ArkUI3 SDK root (default: repo-local arktsx/sdk)

set -euo pipefail

cd "$(dirname "$0")"   # arktsx/gaze/platforms/android

PKG=com.arkui3.gaze
ACTIVITY=com.arkui3.gaze.MainActivity
APK=app/build/outputs/apk/debug/app-debug.apk

ANDROID_SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/lib/android-sdk}}"
ADB="$ANDROID_SDK/platform-tools/adb"
EMULATOR="$ANDROID_SDK/emulator/emulator"

die() { echo "error: $*" >&2; exit 1; }

# The arkts.android Gradle plugin needs an SDK root at configuration time:
# local.properties (gitignored, per-machine) or ARKUI3_SDK_ROOT. Default to
# the repo-local SDK tree so a fresh checkout works without setup.
#   ../../../sdk -> arktsx/sdk
if [ ! -f local.properties ] && [ -z "${ARKUI3_SDK_ROOT:-}" ]; then
    echo "arkts.sdk=$(cd ../../../sdk && pwd)" > local.properties
fi

wait_for_boot() {   # $1 = serial
    echo "waiting for $1 to finish booting..."
    for _ in $(seq 1 180); do
        booted="$("$ADB" -s "$1" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')"
        [ "$booted" = "1" ] && return 0
        sleep 1
    done
    die "emulator $1 did not boot within 180s"
}

serial=""
case "${1:-device}" in
    emu)
        serial="$("$ADB" devices | awk '/^emulator-[0-9]+[[:space:]]+device[[:space:]]*$/{print $1; exit}')"
        if [ -z "$serial" ]; then
            [ -x "$EMULATOR" ] || die "no emulator running and $EMULATOR not found"
            avd="${GAZE_EMU_AVD:-}"
            if [ -z "$avd" ]; then
                avd="$(ls "$HOME/.android/avd"/*.ini 2>/dev/null | head -1 | xargs -r basename)"
                avd="${avd%.ini}"
            fi
            [ -n "$avd" ] || die "no AVD found in ~/.android/avd — set GAZE_EMU_AVD"
            extra=()
            [ "${GAZE_EMU_HEADLESS:-0}" = "1" ] && extra+=(-no-window)
            mkdir -p build
            echo "no emulator running — starting AVD '$avd' (log: build/emulator.log)"
            "$EMULATOR" -avd "$avd" "${extra[@]}" >build/emulator.log 2>&1 &
            for _ in $(seq 1 120); do
                serial="$("$ADB" devices | awk '/^emulator-[0-9]+[[:space:]]+device[[:space:]]*$/{print $1; exit}')"
                [ -n "$serial" ] && break
                sleep 1
            done
            [ -n "$serial" ] || die "emulator did not appear within 120s (see build/emulator.log)"
        fi
        wait_for_boot "$serial"
        ;;
    device)
        serial="$("$ADB" devices | awk '/^[A-Za-z0-9._-]+[[:space:]]+device[[:space:]]*$/ && $0 !~ /^emulator-/{print $1; exit}')"
        [ -n "$serial" ] || die "no Android device connected — run 'adb devices' to check"
        ;;
    *)
        die "usage: run.sh [device|emu]"
        ;;
esac

echo "target device: $serial"
./gradlew assembleDebug

echo "installing $APK on $serial..."
"$ADB" -s "$serial" install -r "$APK"

echo "launching $PKG..."
"$ADB" -s "$serial" shell am start -n "$PKG/$ACTIVITY"
echo "done — logs: $ADB -s $serial logcat --pid=\$($ADB -s $serial shell pidof $PKG)"
