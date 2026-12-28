#!/bin/bash
# Score the Luganda fine-tune of Omnilingual v2 (#453) the way #421 scored the stock model: WAXAL Luganda test (held
# out: everyday speech, never trained on; CC BY-SA, scoring only) and FLEURS lg test, sherpa-onnx's Omnilingual CTC
# (the Android path), int8 as sherpa-onnx makes it (unsigned weights). Also Swahili FLEURS, to show what a
# Luganda-only fine-tune costs the other languages of the one shared model. Then the paired reports.
# Run through the machine's test slot. Method: docs/perf/malay-finetune.md (Luganda section).
#   EVAL_REPO=<worktree> scripts/engine-eval/lg-ft-score.sh [<export dir>]
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions worktree}"
W="${LG_FT_WORK:-/Volumes/MARVIN-Cold/cache/seal-engines/af453}"
A="${LG_FT_A421:-/Volumes/MARVIN-Cold/cache/seal-engines/africa421}"
POOL="${LG_FT_POOL:-/Volumes/MARVIN-Cold/cache/seal-engines/gpu-pool}"
STOCK="${LG_FT_STOCK:-/Volumes/MARVIN-Cold/cache/seal-engines/wave4/models/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-v2-int8-2026-02-05}"
JOB="${LG_FT_JOB:-lg-ft}"
TAG="${LG_FT_TAG:-lg-ft}"
SETS="${LG_FT_SETS:-waxal-lg fleurs-lg fleurs-sw}"
QPY="${LG_FT_QPY:-/Volumes/MARVIN-Cold/cache/seal-engines/vi/ft/venv/bin/python}"  # onnxruntime + torch
PY="${LG_FT_PY:-/Volumes/MARVIN-Cold/cache/seal-engines/tl427/venv/bin/python}"   # sherpa-onnx
SRC="$REPO/scripts/engine-eval"
EXPORT="${1:-$(ls -d "$POOL"/jobs/$JOB/v*/export 2>/dev/null | sort -V | tail -1)}"
[ -s "$EXPORT/model.fp32.onnx" ] || { echo "no export at '$EXPORT'"; exit 1; }
mkdir -p "$W/models/$TAG" "$W/results" "$W/logs"
cd "$W/logs" || exit 1   # never run Python from a data folder
cli() { "$PY" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from edacc_eval.cli import main; sys.exit(main(sys.argv[2:]))' "$SRC" "$@"; }
rep() { "$QPY" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from vi_finetune.ms_report import main; main(sys.argv[2:])' "$SRC" "$@"; }
failed=0
cp "$EXPORT/tokens.txt" "$EXPORT/SOURCES" "$W/models/$TAG/"
[ -s "$W/models/$TAG/model.int8.onnx" ] || "$QPY" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from vi_finetune.dequant import main; main(sys.argv[2:])' \
  "$SRC" "$EXPORT/model.fp32.onnx" "$W/models/$TAG/model.int8.onnx" --requantize --uint8 || failed=1
for set in $SETS; do
  case "$set" in
    waxal-lg) sh="$A/heldout-shards/lg"; stock="$A/heldout-results/lg-omnilingual-v2.jsonl"; lang=lg;;
    fleurs-lg) sh="$A/shards/lg"; stock=""; lang=lg;;
    fleurs-sw) sh="$A/shards/sw"; stock="$A/results/sw-omnilingual-v2.jsonl"; lang=sw;;
    *) echo "unknown set $set"; failed=1; continue;;
  esac
  mkdir -p "$W/results/$set"
  if [ -n "$stock" ]; then cp "$stock" "$W/results/$set/stock.jsonl"
  else cli wave4-run --kind omnilingual --model-dir "$STOCK" --shard-dir "$sh/shard-001" --results "$W/results/$set/stock.jsonl" \
         --threads 4 --model-name sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-v2-int8-2026-02-05 || failed=1; fi
  cli wave4-run --kind omnilingual --model-dir "$W/models/$TAG" --shard-dir "$sh/shard-001" \
    --results "$W/results/$set/$TAG.jsonl" --threads 4 --model-name "omnilingual-v2-$TAG" || failed=1
  rep --shards "$sh" --results "$W/results/$set" --lang "$lang" \
    --base sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-v2-int8-2026-02-05 \
    --title "Luganda fine-tune of Omnilingual v2: $set (#453)" --test-set "$set" \
    --unit "$([ "$set" = waxal-lg ] && echo speakers || echo 'FLEURS sentences')" \
    --out "$REPO/docs/perf/luganda-finetune-$set.md" --json-out "$REPO/docs/perf/luganda-finetune-$set.json" || failed=1
done
echo "$(date '+%F %T') LG-FT-SCORE-DONE (errors: $failed)"
exit $failed
