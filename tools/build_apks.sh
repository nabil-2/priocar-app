#!/usr/bin/env bash
# Build in sequence. Both invocations write to Flutter's app-release.apk.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
stage=$(mktemp -d build/priocar.XXXXXXXX)
trap 'rm -rf -- "$stage"' EXIT

build() {
    local name=$1
    shift
    flutter build apk --release --no-pub "$@"
    cp build/app/outputs/flutter-apk/app-release.apk "$stage/PrioCar-$name.apk"
}

# Leave the default (full) APK in Flutter's usual output directory.
build Lite --dart-define=PRIOCAR_LITE=true
build Full
python3 tools/verify_buildings.py "$stage/PrioCar-Lite.apk" "$stage/PrioCar-Full.apk"
mkdir -p build/priocar
mv "$stage"/PrioCar-{Lite,Full}.apk build/priocar/
echo "Both APKs are in build/priocar/"
if [[ ! -f android/key.properties ]]; then
    echo "Unsigned builds. Sign both with the same private key before installation."
fi
