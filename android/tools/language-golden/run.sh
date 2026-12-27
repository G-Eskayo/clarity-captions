#!/bin/bash
# #440: regenerate caption-language-golden.json from CaptionCore (Swift). Run after changing the cases file or
# CaptionCore's language code; commit the result. Build output stays on the cold drive.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RES="$HERE/../../app/src/test/resources"
SCRATCH="${LANGUAGE_GOLDEN_SCRATCH:-/Volumes/MARVIN-Cold/build-cache/language-golden-440}"
swift run --package-path "$HERE" --scratch-path "$SCRATCH" -c release language-golden \
  "$RES/caption-language-cases.json" "$RES/caption-language-golden.json"
