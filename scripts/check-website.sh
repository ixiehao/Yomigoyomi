#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$#" -eq 1 && "$1" == "--help" ]]; then
    printf 'Usage: %s [empty or new output directory]\n' "$0"
    exit 0
elif [[ "$#" -gt 1 ]]; then
    printf 'Usage: %s [empty or new output directory]\n' "$0" >&2
    exit 64
fi

node checks/catalog.test.cjs
node checks/provenance.test.cjs
python3 checks/release-metadata.test.py

if [[ "$#" -eq 0 ]]; then
    mkdir -p .build/verification
    output="$(mktemp -d "$PWD/.build/verification/website.XXXXXXXX")"
else
    output="$1"
    mkdir -p "$output"
    if [[ -n "$(ls -A "$output")" ]]; then
        printf 'Website output must be empty: %s\n' "$output" >&2
        exit 73
    fi
fi
python3 website/build.py "$output"
python3 website/check.py "$output"
printf 'Verified website: %s\n' "$output"
