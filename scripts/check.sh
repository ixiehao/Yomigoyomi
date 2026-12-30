#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
node checks/reading.test.cjs
node --check Resources/Web/app.js
node --check Resources/Web/translation.js
node checks/web-bridge.test.cjs
mkdir -p .build/verification
check_dir="$(mktemp -d "$PWD/.build/verification/check.XXXXXXXX")"
mkdir -p "$check_dir/fixtures"
./scripts/check-website.sh "$check_dir/website"
swiftc -module-cache-path "$PWD/.build/module-cache" -enable-bare-slash-regex -parse-as-library \
  Sources/Furigana.swift Sources/ArticleImport.swift Sources/PDFSections.swift Sources/ReadingFeed.swift Sources/ReadingStorage.swift \
  Sources/AboutVersion.swift Sources/ReaderBackup.swift Sources/MonthlyLibrary.swift Sources/SuzukiCollection.swift Sources/ReleaseCheck.swift Sources/Localization.swift Sources/VoiceVox.swift Sources/SingingScore.swift Sources/MusicXMLImport.swift Sources/MusicXMLAccompaniment.swift Sources/ScoreImageImport.swift Sources/NumberedScoreImport.swift Sources/ScoreLyricAlignment.swift Sources/MIDIPractice.swift Sources/WordGlosses.swift Sources/ArticleTranslation.swift Sources/LightTranslation.swift \
  checks/NativeChecks.swift -lsqlite3 -lz -o "$check_dir/check"
YOMIGOYOMI_TEST_MONTHLY_SITE="${YOMIGOYOMI_TEST_MONTHLY_SITE:-$check_dir/website}" \
YOMIGOYOMI_DATA_DIR="$check_dir/storage" "$check_dir/check" "$check_dir/fixtures" "$@"
printf 'Verification materials: %s\n' "$check_dir"
