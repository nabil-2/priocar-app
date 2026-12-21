#!/usr/bin/env bash
# Only for the disposable PrioSolo emulator with a matching release build installed.
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd)
sdk=${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK}
keys=${DASH_DIR:?Set DASH_DIR to the private signing directory}/keys
tools="$sdk/build-tools/36.0.0"
jar="$sdk/platforms/android-36/android.jar"
case "${1:-}" in
    ""|--build-only) ;;
    *) echo "Usage: $0 [--build-only]" >&2; exit 2 ;;
esac
mkdir -p "$here/../../build/auto_test"
out=$(mktemp -d "$(cd "$here/../../build/auto_test" && pwd)/run.XXXXXXXX")
echo "Test output $out"
mkdir "$out/classes"
javac --release 8 -encoding UTF-8 -cp "$jar" -d "$out/classes" "$here/PanelCheck.java"
jar cf "$out/test.jar" -C "$out/classes" .
"$tools/d8" --min-api 26 --lib "$jar" --output "$out" "$out/test.jar"
"$tools/aapt2" link -I "$jar" --manifest "$here/AndroidManifest.xml" -o "$out/test.apk"
zip -j -q "$out/test.apk" "$out/classes.dex"
"$tools/zipalign" 4 "$out/test.apk" "$out/runner.apk"
"$tools/apksigner" sign --ks "$keys/dash.p12" --ks-pass "file:$keys/dash.pass" \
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
device shell pm path de.nabil.priocar | grep '^package:'
device install -r -t "$out/runner.apk"
device shell am instrument -w local.priocar.autotest/.PanelCheck > "$out/status.log"
python3 "$here/artwork.py" "$out/status.log"
echo "Captured artwork in $out"
