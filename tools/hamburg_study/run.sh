#!/bin/bash
# Freeze the campaign directory (including binaries and catalogue) on shared
# storage before submission. The scheduled job never builds or updates an app.
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin TZ=Europe/Berlin OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=2
root=$(cd "$(dirname "$0")" && pwd)
out=${1:?output directory}
start=${2:?scheduled epoch}
kind=${3:?day class}
mkdir -p "$out"
cd "$root"
sha256sum --quiet -c SHA256SUMS
py=/usr/bin/python3.13
seed=$((start / 60))
printf '%s\t%s\t%s\n' "$start" "$(date +%s)" "$kind" > "$out/start.tsv"
"$py" tools/hamburg_study/capture.py "$out" --streams 250 --limit 320 --seed "$seed"
"$root/replay" "$out"
read -r intercept slope brake < "$root/queue.tsv"
"$py" tools/hamburg_sim/fleet.py --input "$out" --output "$out/fleet.json" \
    --binary "$root/fleet" --seed "$seed" --replicas 4 --cycles 24 \
    --prior "$intercept" "$slope" "$brake" --records "$out/episodes.txt"
gzip "$out/episodes.txt"
cp SHA256SUMS "$out/campaign.sha256"
printf '%s\n' "$(date +%s)" > "$out/completed"
