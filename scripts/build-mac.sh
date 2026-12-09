#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
root="$(pwd)"
app_only=false
if [[ "$#" -eq 1 && "$1" == "--app-only" ]]; then
    app_only=true
elif [[ "$#" -ne 0 ]]; then
    printf 'Usage: %s [--app-only]\n' "$0" >&2
    exit 64
fi
build="$root/.build"
dist="$root/dist"
output_app="${YOMIGOYOMI_APP_OUTPUT:-$build/Yomigoyomi.app}"
arch="${YOMIGOYOMI_ARCH:-$(uname -m)}"
mkdir -p "$build" "$dist"
stage="$(mktemp -d "$build/bundle.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Yomigoyomi.app"
icons="$stage/icons"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources/Web"

case "$arch" in
  arm64) architecture=AppleSilicon ;;
  x86_64) architecture=Intel ;;
  *) printf 'Unsupported architecture: %s\n' "$arch" >&2; exit 1 ;;
esac

swift -module-cache-path "$build/module-cache" scripts/render-icon.swift "$icons"
cp "$icons/Logo.png" "$app/Contents/Resources/Web/Logo.png"
cp "$icons/Yomigoyomi.icns" "$app/Contents/Resources/Yomigoyomi.icns"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/Tabler-LICENSE.txt Resources/ReShoka-NOTICE.txt Resources/articles.json Resources/classics.json Resources/songs.json Resources/localizations.json Resources/translations.json Resources/specialty-translations.json Resources/JMdict-readings.sqlite Resources/JMdict-LICENSE.html Resources/JMdict-DOCUMENTATION.html LICENSE docs/content.md docs/dictionary.md "$app/Contents/Resources/"
cp Resources/song-translations.json Resources/word-glosses.sqlite Resources/word-glosses-NOTICE.txt "$app/Contents/Resources/"
ditto Resources/Web "$app/Contents/Resources/Web"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
symbols="$build/symbols/$version-$architecture"
mkdir -p "$stage/symbols" "$symbols"
swiftc -module-cache-path "$build/module-cache" -enable-bare-slash-regex -parse-as-library -O -g \
  -target "$arch-apple-macos14.0" -sdk "$sdk" Sources/*.swift -lsqlite3 -o "$app/Contents/MacOS/Yomigoyomi"
swiftc -module-cache-path "$build/module-cache" -parse-as-library -O -g \
  -target "$arch-apple-macos14.0" -sdk "$sdk" Tools/SpeechWorker.swift Sources/VoiceVox.swift Sources/SingingScore.swift -o "$app/Contents/Helpers/YomigoyomiSpeech"
for binary in MacOS/Yomigoyomi Helpers/YomigoyomiSpeech; do
    executable="$app/Contents/$binary"
    debug_symbols="$stage/symbols/${binary##*/}.dSYM"
    mv "$executable.dSYM" "$debug_symbols"
    strip -S "$executable"
    executable_uuid="$(dwarfdump --uuid "$executable" | awk '{print $2}')"
    symbol_uuid="$(dwarfdump --uuid "$debug_symbols" | awk '{print $2}')"
    [[ -n "$executable_uuid" && "$executable_uuid" == "$symbol_uuid" ]]
    [[ -s "$debug_symbols/Contents/Resources/DWARF/${binary##*/}" ]]
done
codesign --force --sign - "$app/Contents/Helpers/YomigoyomiSpeech"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"

name="Yomigoyomi-$version-Mac-$architecture.zip"
if ! $app_only; then
    ditto -c -k --keepParent "$app" "$stage/$name"
    (cd "$stage" && shasum -a 256 "$name" > "$name.sha256")
fi
if [[ "$output_app" == "$build/Yomigoyomi.app" ]]; then
    rm -rf "$output_app"
elif [[ -e "$output_app" || -L "$output_app" ]]; then
    printf 'App output already exists at %s.\n' "$output_app" >&2
    exit 73
fi
mv "$app" "$output_app"
uuid="$(dwarfdump --uuid "$output_app/Contents/MacOS/Yomigoyomi" | awk '{print $2}')"
if [[ ! -d "$symbols/$uuid" ]]; then mv "$stage/symbols" "$symbols/$uuid"; fi
printf '%s\n' "$output_app"
if ! $app_only; then
    mv "$stage/$name" "$stage/$name.sha256" "$dist/"
    printf '%s\n' "$dist/$name"
fi
