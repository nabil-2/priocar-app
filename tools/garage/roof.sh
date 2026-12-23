#!/usr/bin/env bash
# Compile the 3:1 vector inscription to single-channel coverage. The blank
# margin absorbs mipmap filtering at the edges of the projected decal.
set -euo pipefail
cd "$(dirname "$0")"
out=../../android/app/src/main/assets/garage/lc70-roof.a8z
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
rsvg-convert -w 3840 -h 1284 shahada.svg |
  convert - -alpha extract -background black -gravity center -extent 4096x2048 \
    -filter Lanczos -resize 1024x512 -depth 8 gray:- > "$work/mask"
test "$(wc -c < "$work/mask")" -eq 524288
gzip -n -9 -c "$work/mask" > "$out"
