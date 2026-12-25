#!/usr/bin/env bash
# Convert a complete set of Android captures. Verify lossless RGBA round trips
# before updating any files. Only the small browser thumbnails are lossy.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/small"
media=docs/gallery/media

rgba() {
  ffmpeg -loglevel error -threads 1 -filter_threads 1 -i "$1" -threads 1 \
    -f rawvideo -pix_fmt rgba - | sha256sum | cut -d' ' -f1
}

for image in "$media"/*.webp; do
  filename=$(basename "$image")
  name=$(basename "$image" .webp)
  png="$work/current.png"
  adb exec-out run-as de.nabil.priocar cat "cache/map-district-gallery-$name.png" > "$png"
  test "$(ffprobe -v error -show_entries stream=width,height -of csv=p=0:s=x "$png")" = 1920x1200
  ffmpeg -loglevel error -threads 1 -filter_threads 1 -i "$png" -c:v libwebp \
    -pix_fmt bgra -threads 1 -lossless 1 -compression_level 3 "$work/$filename"
  source_hash=$(rgba "$png")
  web_hash=$(rgba "$work/$filename")
  test "$source_hash" = "$web_hash"
  ffmpeg -loglevel error -threads 1 -filter_threads 1 -i "$png" -vf scale=320:200:flags=lanczos \
    -threads 1 -c:v libwebp -quality 83 -compression_level 4 "$work/small/$filename"
  echo "Verified $name"
done

cp "$work"/*.webp "$media/"
cp "$work/small"/*.webp "$media/small/"
cp docs/screens/hamburg-model-coverage.svg "$media/abdeckung.svg"
for image in docs/gallery/info/*.png; do
  cp "docs/screens/$(basename "$image")" "$image"
done
