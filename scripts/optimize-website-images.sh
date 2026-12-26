#!/bin/bash
# Rebuild the website and README derivatives without modifying source images.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v cwebp >/dev/null
command -v ffmpeg >/dev/null
out=website/assets/optimized
version=v0.1.23
source_dir="${YOMIGOYOMI_CAPTURE_DIR:-}"
if [[ -z "$source_dir" || ! -d "$source_dir" ]]; then
  printf 'Set YOMIGOYOMI_CAPTURE_DIR to the archived %s screenshots.\n' "$version" >&2
  exit 1
fi
mkdir -p "$out"
cwebp -quiet -lossless -m 6 -metadata icc -resize 88 88 Assets/Logo.png -o "$out/logo-88.webp"
cwebp -quiet -lossless -m 6 -metadata icc -resize 208 208 Assets/Logo.png -o "$out/logo-208.webp"
out="$out/$version"
mkdir -p "$out"
for lang in en zh-Hans zh-Hant ja; do
  reader="$source_dir/reader-$lang.jpg"
  song="$source_dir/song-$lang.jpg"
  settings="$source_dir/settings-$lang.jpg"
  cwebp -quiet -lossless -m 6 -metadata icc -crop 90 0 1190 904 "$reader" -o "$out/reader-$lang.webp"
  cwebp -quiet -lossless -m 6 -metadata icc -crop 90 0 1190 904 -resize 720 0 "$reader" -o "$out/reader-$lang-720.webp"
  cwebp -quiet -lossless -m 6 -metadata icc -crop 90 0 1190 904 "$song" -o "$out/lyrics-$lang.webp"
  cwebp -quiet -lossless -m 6 -metadata icc -crop 110 247 1060 60 "$reader" -o "$out/reading-$lang.webp"
  cwebp -quiet -lossless -m 6 -metadata icc -crop 110 282 1060 104 "$song" -o "$out/song-$lang.webp"
  cwebp -quiet -lossless -m 6 -metadata icc -crop 240 270 808 87 "$settings" -o "$out/voice-$lang.webp"
  ffmpeg -hide_banner -loglevel error -y -i "$reader" -vf 'crop=1200:630:80:75' -frames:v 1 -q:v 1 -pix_fmt yuvj444p "website/assets/share-$version-$lang.jpg"
done
