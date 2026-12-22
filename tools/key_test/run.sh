#!/usr/bin/env bash
# Only for the disposable PrioSolo AVD with a matching, keyless install.
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd)
sdk=${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK}
keystore=${PRIOCAR_TEST_KEYSTORE:?Set PRIOCAR_TEST_KEYSTORE to the app signing keystore}
password_file=${PRIOCAR_TEST_PASSWORD_FILE:?Set PRIOCAR_TEST_PASSWORD_FILE to the keystore password file}
tools="$sdk/build-tools/36.0.0"
jar="$sdk/platforms/android-36/android.jar"
case "${1:-}" in
    ""|--build-only) ;;
    *) echo "Usage: $0 [--build-only]" >&2; exit 2 ;;
esac
mkdir -p "$here/../../build/key_test"
out=$(mktemp -d "$(cd "$here/../../build/key_test" && pwd)/run.XXXXXXXX")
echo "Test output $out"
mkdir "$out/classes"
javac --release 8 -encoding UTF-8 -cp "$jar" -d "$out/classes" "$here/KeyCheck.java"
jar cf "$out/test.jar" -C "$out/classes" .
"$tools/d8" --min-api 26 --lib "$jar" --output "$out" "$out/test.jar"
"$tools/aapt2" link -I "$jar" --manifest "$here/AndroidManifest.xml" -o "$out/test.apk"
zip -j -q "$out/test.apk" "$out/classes.dex"
"$tools/zipalign" 4 "$out/test.apk" "$out/runner.apk"
"$tools/apksigner" sign --ks "$keystore" --ks-pass "file:$password_file" \
    --v4-signing-enabled false "$out/runner.apk"
"$tools/apksigner" verify "$out/runner.apk"
if [[ ${1:-} == --build-only ]]; then exit 0; fi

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
device install -t "$out/runner.apk"
trap 'device uninstall local.priocar.keytest >/dev/null' EXIT
device shell am instrument -w local.priocar.keytest/.KeyCheck | tee "$out/status.log"
grep -q PRIOCAR_KEY_PASSED "$out/status.log"
