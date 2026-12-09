#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
root="$(pwd -P)"
dist="$root/dist"
case "${YOMIGOYOMI_ARCH:-$(uname -m)}" in
  arm64) arch=arm64; architecture=AppleSilicon; platform="Apple Silicon" ;;
  x86_64) arch=x86_64; architecture=Intel; platform="Intel" ;;
  *) printf 'Unsupported Mac architecture\n' >&2; exit 64 ;;
esac

python="${YOMIGOYOMI_DMG_PYTHON:-$root/.build/dmg-tools/bin/python3}"
if ! "$python" -c 'import dmgbuild, ds_store, mac_alias' 2>/dev/null; then
    if [[ -n "${YOMIGOYOMI_DMG_PYTHON:-}" ]]; then
        printf 'DMG tools are missing from the selected Python environment. See docs/macos-packaging.md.\n' >&2
        exit 69
    fi
    python3 -m venv "$root/.build/dmg-tools"
    "$python" -m pip install --disable-pip-version-check -r scripts/dmg-requirements.txt
fi

version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
name="Yomigoyomi-$version-Mac-$architecture.dmg"
mkdir -p "$dist"
if [[ -e "$dist/$name" || -L "$dist/$name" || -e "$dist/$name.sha256" || -L "$dist/$name.sha256" ]]; then
    printf 'A DMG or checksum already exists at %s.\n' "$dist/$name" >&2
    exit 73
fi
stage="$(mktemp -d "$dist/.dmg.XXXXXXXX")"
app="$stage/Yomigoyomi.app"
mountpoint="$stage/verify"
mounted=false
cleanup() {
    if $mounted && ! hdiutil detach "$mountpoint" -quiet; then
        printf 'Still mounted at %s. The packaging directory was preserved.\n' "$mountpoint" >&2
        return
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -p "$mountpoint"

YOMIGOYOMI_APP_OUTPUT="$app" "$root/scripts/build-mac.sh" --app-only
swift -module-cache-path "$root/.build/module-cache" scripts/render-dmg-background.swift "$stage/background.png" "$platform"
"$python" -m dmgbuild -s scripts/dmg-settings.py -D app="$app" -D background="$stage/background.png" \
    "Yomigoyomi $version" "$stage/$name"
hdiutil verify "$stage/$name"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mountpoint" "$stage/$name" >/dev/null
mounted=true
"$python" checks/dmg-layout.py "$mountpoint"
mounted_app="$mountpoint/Yomigoyomi.app"
codesign --verify --deep --strict --verbose=2 "$mounted_app"
for binary in MacOS/Yomigoyomi Helpers/YomigoyomiSpeech; do
    [[ "$(lipo -archs "$mounted_app/Contents/$binary")" == "$arch" ]]
    [[ "$(vtool -show-build "$mounted_app/Contents/$binary" | awk '$1 == "minos" { print $2 }')" == 14.0 ]]
done
hdiutil detach "$mountpoint" -quiet
mounted=false

(cd "$stage" && shasum -a 256 "$name" > "$name.sha256")
ln "$stage/$name" "$dist/$name"
if ! ln "$stage/$name.sha256" "$dist/$name.sha256"; then
    if [[ "$dist/$name" -ef "$stage/$name" ]]; then rm "$dist/$name"; fi
    exit 73
fi
printf '%s\n' "$dist/$name" "$dist/$name.sha256"
