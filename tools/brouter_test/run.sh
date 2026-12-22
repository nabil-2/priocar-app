#!/usr/bin/env bash
# Offline JVM check, JDK 17. Pass a directory containing both Hamburg RD5s.
# Defaults to the verified source archive produced by the Android build.
set -euo pipefail
umask 077
root="$(cd "$(dirname "$0")/../.." && pwd)"
pin="$root/android/brouter.gradle"
revision="$(sed -n "s/^def revision = '\([^']*\)'$/\1/p" "$pin")"
digest="$(sed -n "s/^def sha256 = '\([^']*\)'$/\1/p" "$pin")"
archive="${BROUTER_SOURCE_ZIP:-$root/build/app/brouter/$revision.zip}"
segments="${1:?Pass the directory containing E5_N50.rd5 and E10_N50.rd5}"
printf '%s  %s\n' "$digest" "$archive" | sha256sum --check
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
unzip -q "$archive" -d "$tmp"
src="$tmp/brouter-$revision"
find "$src"/brouter-{codec,core,expressions,mapaccess,util}/src/main/java -name '*.java' -print0 \
    | xargs -0 javac --release 17 -encoding UTF-8 -d "$tmp/classes" \
        "$root/android/app/src/main/java/btools/router/PrioCarRouting.java" \
        "$root/tools/brouter_test/BRouterCheck.java"
mkdir "$tmp/empty"
java -ea -cp "$tmp/classes" btools.router.BRouterCheck \
    "$segments" "$src/misc/profiles2/car-vario.brf" "$tmp/empty"
