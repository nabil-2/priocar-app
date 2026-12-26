#!/usr/bin/env bash
# Only for the disposable PrioSolo emulator with a matching release build installed.
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd)
sdk=${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK}
keystore=${PRIOCAR_TEST_KEYSTORE:?Set PRIOCAR_TEST_KEYSTORE to the app signing keystore}
password_file=${PRIOCAR_TEST_PASSWORD_FILE:?Set PRIOCAR_TEST_PASSWORD_FILE to the keystore password file}
tools="$sdk/build-tools/36.0.0"
jar="$sdk/platforms/android-36/android.jar"
case "$#:$*" in
    0:|1:--build-only|1:--trip|"2:--trip --shade") ;;
    *) echo "Usage: $0 [--build-only | --trip [--shade]]" >&2; exit 2 ;;
esac
mkdir -p "$here/../../build/auto_test"
out=$(mktemp -d "$(cd "$here/../../build/auto_test" && pwd)/run.XXXXXXXX")
echo "Test output $out"
mkdir "$out/classes"
javac --release 8 -encoding UTF-8 -cp "$jar" -d "$out/classes" "$here/PanelCheck.java" "$here/TripCheck.java"
jar cf "$out/test.jar" -C "$out/classes" .
"$tools/d8" --min-api 26 --lib "$jar" --output "$out" "$out/test.jar"
"$tools/aapt2" link -I "$jar" --manifest "$here/AndroidManifest.xml" -o "$out/test.apk"
zip -j -q "$out/test.apk" "$out/classes.dex"
"$tools/zipalign" 4 "$out/test.apk" "$out/runner.apk"
"$tools/apksigner" sign --ks "$keystore" --ks-pass "file:$password_file" \
    --v4-signing-enabled false "$out/runner.apk"
"$tools/apksigner" verify "$out/runner.apk"
if [[ ${1:-} == --build-only ]]; then exit 0; fi

# Override inherited adb selectors. Check the AVD name before any install or test.
export ADB_SERVER_SOCKET=tcp:localhost:15039 ANDROID_ADB_SERVER_PORT=15039
export ANDROID_SERIAL=emulator-5592
device() { "$sdk/platform-tools/adb" -s "$ANDROID_SERIAL" "$@"; }
prop() { device shell getprop "$1" | tr -d '\r'; }
if [[ $(prop ro.boot.qemu.avd_name) != PrioSolo ]] ||
   [[ $(prop ro.boot.qemu) != 1 && $(prop ro.kernel.qemu) != 1 ]]; then
    echo "Expected the PrioSolo AVD on emulator-5592. Aborting." >&2
    exit 1
fi
if [[ ${1:-} == --trip && $(prop ro.build.version.sdk) -lt 33 ]]; then
    echo "TripCheck requires API 33+" >&2
    exit 1
fi
device shell pm path de.nabil.priocar | grep '^package:'
device install -r -t "$out/runner.apk"
if [[ ${1:-} == --trip ]]; then
    shade=false
    if [[ ${2:-} == --shade ]]; then
        shade=true
        trap 'device shell cmd statusbar collapse </dev/null >/dev/null || true' EXIT
        device shell cmd statusbar collapse
    fi
    for permission in ACCESS_COARSE_LOCATION ACCESS_FINE_LOCATION POST_NOTIFICATIONS; do
        device shell pm grant de.nabil.priocar "android.permission.$permission"
    done
    device shell am instrument -w -e shade "$shade" local.priocar.autotest/.TripCheck |
        tee "$out/status.log" |
        while IFS= read -r line; do
            line=${line%$'\r'}
            printf '%s\n' "$line"
            if [[ $shade == true && $line =~ ^@SHADE\ (basic|estimate|media|paused|expired)$ ]]; then
                stage=${BASH_REMATCH[1]}
                device shell cmd statusbar expand-notifications </dev/null
                sleep 2
                device exec-out screencap -p </dev/null > "$out/shade-$stage.png"
                # SystemUI sometimes filters a posted notification even though
                # NotificationManager still lists it. Check what is on screen.
                case "$stage" in
                    basic|media) title="Grün in 18" ;;
                    estimate) title="Grün in ≈160s" ;;
                    paused) title="Rot in 14" ;;
                    expired) title="Fahrtanzeige aktiv" ;;
                esac
                layout=$(device exec-out uiautomator dump /dev/tty </dev/null)
                device shell cmd statusbar collapse </dev/null
                if [[ $layout != *"$title"* ]]; then
                    echo "Missing visible SystemUI title after $stage: $title" >&2
                    touch "$out/missing-$stage"
                else
                    echo "Visible in SystemUI: $title"
                fi
            fi
        done
    grep -q '^PRIOCAR_TRIP_PASSED' "$out/status.log" || exit 1
    if [[ $shade == true ]]; then
        for stage in basic estimate media paused expired; do
            [[ ! -e "$out/missing-$stage" ]] || exit 1
            [[ -s "$out/shade-$stage.png" ]] || { echo "Missing capture $stage" >&2; exit 1; }
        done
    fi
    exit 0
fi
device shell am instrument -w local.priocar.autotest/.PanelCheck > "$out/status.log"
python3 "$here/artwork.py" "$out/status.log"
echo "Captured artwork in $out"
