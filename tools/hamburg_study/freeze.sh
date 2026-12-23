#!/bin/bash
# Run in the repo root. Keep the newly frozen version separate from live jobs.
set -euo pipefail
umask 077
root=${1:?destination}
test ! -e "$root/SHA256SUMS"
mkdir -p "$root"/{assets/drive,tools/{hamburg_sim,hamburg_study}}
cp tools/hamburg_study/run.sh "$root/"
cp tools/hamburg_study/capture.py "$root/tools/hamburg_study/"
cp tools/hamburg_sim/fleet.{cpp,py} "$root/tools/hamburg_sim/"
cp assets/drive/hamburg.json "$root/assets/drive/"
cp tools/hamburg_study/queue.tsv "$root/"
g++ -std=c++17 -O3 tools/hamburg_sim/fleet.cpp -o "$root/fleet"
dart compile exe tools/hamburg_study/replay.dart -o "$root/replay"
(cd "$root"; sha256sum run.sh assets/drive/hamburg.json tools/hamburg_study/capture.py tools/hamburg_sim/fleet.{cpp,py} queue.tsv replay fleet > SHA256SUMS)
