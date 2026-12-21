#!/bin/sh
# #285 regression check: how much of Parakeet's accuracy the live captions lose against the same engine given whole
# clips. Run it on every build before it ships. It fails (exit 1) when the data is sure the loss is over 0.6 WER points.
# Development recordings only, never the scored test split.
#
#   scripts/system-replay/check-live-gap.sh CONVERSATIONS.jsonl OUT_DIR ENGINE_ONLY.jsonl...
#       CONVERSATIONS.jsonl: from replay.py stitch --split validation; ENGINE_ONLY: #145's result rows for those clips.
#
# It runs the app's own window, gate and word-settling code on this checkout with a simulated clock
# (LivePathReplayTests), so 40 minutes of talk takes about 3 minutes. It doesn't measure lag; the real-time replay does.
set -eu
CONV="$1"; OUT="$2"; shift 2
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MODEL="${SEAL_PARAKEET:-$ROOT/Apps/Spike/Resources/Models/ParakeetUltra}"
[ -d "$MODEL" ] || { echo "check-live-gap: no model at $MODEL (scripts/fetch-asr-models.sh)" >&2; exit 2; }
CONV="$(cd "$(dirname "$CONV")" && pwd)/$(basename "$CONV")"
mkdir -p "$OUT/sessions"; OUT="$(cd "$OUT" && pwd)"
rm -f "$OUT"/sessions/*.json
LIVE_CONVERSATIONS="$CONV" LIVE_MODEL="$MODEL" LIVE_OUT="$OUT/sessions" \
    swift test -c release -Xswiftc -enable-testing --package-path "$ROOT/Packages/CaptionCore" \
    ${SEAL_SCRATCH:+--scratch-path "$SEAL_SCRATCH"} --filter LivePathReplayTests/testReplay > "$OUT/replay.log" 2>&1 ||
    { tail -20 "$OUT/replay.log" >&2; exit 2; }
for f in "$@"; do set -- "$@" --engine-only "$f"; shift; done
python3 -I "$ROOT/scripts/system-replay/replay.py" gate-live --conversations "$CONV" --live "$OUT/sessions" "$@" --out "$OUT/gate.json"
