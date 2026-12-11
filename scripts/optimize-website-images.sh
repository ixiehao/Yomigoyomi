#!/bin/bash
# Rebuild the website and README derivatives without modifying source images.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v cwebp >/dev/null
out=website/assets/optimized
mkdir -p "$out"
cwebp -quiet -lossless -m 6 -metadata icc -resize 88 88 Assets/Logo.png -o "$out/logo-88.webp"
cwebp -quiet -lossless -m 6 -metadata icc -resize 208 208 Assets/Logo.png -o "$out/logo-208.webp"
for lang in en zh-Hans zh-Hant ja; do
  cwebp -quiet -lossless -m 6 -metadata icc "website/assets/reader-$lang.jpg" -o "$out/reader-$lang.webp"
  cwebp -quiet -lossless -m 6 -metadata icc -resize 720 0 "website/assets/reader-$lang.jpg" -o "$out/reader-$lang-720.webp"
  for shot in reading song voice; do
    if [[ "$lang" == ja ]]; then source="website/assets/$shot-$lang.jpg"; else source="Assets/screenshots/$shot-$lang.jpg"; fi
    cwebp -quiet -lossless -m 6 -metadata icc "$source" -o "$out/$shot-$lang.webp"
  done
done
for lang in en zh-Hans zh-Hant; do
  cwebp -quiet -lossless -m 6 -metadata icc "Assets/screenshots/lyrics-$lang.jpg" -o "$out/lyrics-$lang.webp"
done
