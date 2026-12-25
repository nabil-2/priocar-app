#!/usr/bin/env bash
# Convert a complete set of Android captures. Verify lossless RGBA round trips
# before updating any files. Only the small browser thumbnails are lossy.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/small"
media=docs/gallery/media
if [[ $# -gt 1 || ($# -eq 1 && ! -d "$1") ]]; then
  echo "Usage: $0 [directory of original Android captures]" >&2
  exit 2
fi

# Read the same scene list as the browser. A new neighbourhood has no
# previous WebP file to enumerate on its first capture.
node --input-type=module > "$work/shots" <<'JS'
import {images} from "./docs/gallery/scenes.js";
const names = new Set();
for (const {id, hasFlat} of images) {
  if (!/^[a-z0-9-]+$/.test(id) || names.has(id)) throw Error("Invalid scene " + id);
  names.add(id);
  for (const mode of (hasFlat ? ["day","night","flat"] : ["day","night"])) {
    console.log(id + "-" + mode);
  }
}
JS
test -s "$work/shots"

rgba() {
  ffmpeg -loglevel error -threads 1 -filter_threads 1 -i "$1" -threads 1 \
    -f rawvideo -pix_fmt rgba - | sha256sum | cut -d' ' -f1
}

while IFS= read -r name <&3; do
  filename="$name.webp"
  source="map-district-gallery-$name.png"
  if [[ $# -eq 1 ]]; then
    png="$1/$source"
  else
    png="$work/current.png"
    adb exec-out run-as de.nabil.priocar cat "cache/$source" > "$png"
  fi
  test "$(ffprobe -v error -show_entries stream=width,height -of csv=p=0:s=x "$png")" = 1920x1200
  ffmpeg -loglevel error -threads 1 -filter_threads 1 -i "$png" -c:v libwebp \
    -pix_fmt bgra -threads 1 -lossless 1 -compression_level 3 "$work/$filename"
  source_hash=$(rgba "$png")
  web_hash=$(rgba "$work/$filename")
  test "$source_hash" = "$web_hash"
  ffmpeg -loglevel error -threads 1 -filter_threads 1 -i "$png" -vf scale=320:200:flags=lanczos \
    -threads 1 -c:v libwebp -quality 83 -compression_level 4 "$work/small/$filename"
  echo "Verified $name"
done 3< "$work/shots"

cp "$work"/*.webp "$media/"
cp "$work/small"/*.webp "$media/small/"
cp docs/screens/hamburg-model-coverage.svg "$media/abdeckung.svg"
for image in docs/gallery/info/*.png; do
  cp "docs/screens/$(basename "$image")" "$image"
done
