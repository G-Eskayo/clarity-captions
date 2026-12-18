#!/bin/bash
# #318: Parakeet (the shipped ultra-pal6 build) vs Apple's DictationTranscriber on the 19 European gap languages, then
# Parakeet v3 through sherpa-onnx (the Android path). Sequential, one engine in memory at a time, files only (never the
# microphone), no nice (a niced run false-reds timing). Between engines the swap guard samples `sysctl vm.swapusage`
# and waits while swap has grown more than 1 GB in 10 minutes (16 GB Mac mini that also runs the pipeline).
# Resumable: every engine skips clips already in its result file. Method: docs/perf/europe-gap-languages-design.md.
#   EVAL_REPO=<worktree> EU_DATA=/Volumes/MARVIN-Cold/cache/seal-engines/europe scripts/engine-eval/europe-driver.sh
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions worktree}"
DATA="${EU_DATA:-/Volumes/MARVIN-Cold/cache/seal-engines/europe}"
MODELS="${EU_MODELS:-$HOME/edacc-eval/models}"   # variants/ultra-pal6 = the shipped files (scripts/models/ultra-pal6.sha256)
LANGS="${EU_LANGS:-ru uk pl nl ro el cs hu sv sk da hr fi bg lt sl lv et mt}"
STAGES="${EU_STAGES:-apple parakeet onnx}"
ONNX_MODEL="${EU_ONNX_MODEL:-$DATA/models/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8}"
BIN="${EU_BIN:-$DATA/build/release/engine-eval}"
PY="$DATA/venv/bin/python"
export PYTHONPATH="$REPO/scripts/engine-eval"
mkdir -p "$DATA/results" "$DATA/report" "$DATA/logs"

wanted() { case " $2 " in *" $1 "*) return 0;; esac; return 1; }
guard() {  # wait while swap is climbing
  until "$PY" -m edacc_eval.swapguard --state "$DATA/logs/swap-history.json"; do
    echo "$(date '+%F %T') swap guard: pausing 10 min"; sleep 600
  done
}
field() { "$PY" -c 'import json,sys; v=json.load(open(sys.argv[1]))[sys.argv[2]]; print(" ".join(v) if isinstance(v, list) else v)' "$@"; }
rescore() {
  "$PY" -m edacc_eval.cli report-europe --shards "$DATA/shards" --results "$DATA/results" \
    --out "$DATA/report/europe-gap-languages-comparison.md" --json-out "$DATA/report/europe-gap-languages.json" \
    || echo "re-score failed"
}

echo "$(date '+%F %T') europe driver start: $LANGS ($STAGES)"
failed=0
for lang in $LANGS; do
  dir="$DATA/shards/$lang/shard-001"
  [ -f "$dir/manifest.jsonl" ] || { echo "no shard for $lang"; failed=1; continue; }
  if wanted apple "$STAGES"; then
    for loc in $(field "$DATA/shards/$lang/index.json" locales); do
      guard
      "$BIN" run --shard-dir "$dir" --results "$DATA/results/$lang-swift.jsonl" --engines apple-dictation \
        --locale "$loc" --models-dir "$MODELS" --status "$DATA/logs/status-engine.json" || failed=1
    done
  fi
  if wanted parakeet "$STAGES"; then
    guard
    "$BIN" run --shard-dir "$dir" --results "$DATA/results/$lang-swift.jsonl" --engines local:ultra-pal6 \
      --models-dir "$MODELS" --status "$DATA/logs/status-engine.json" || failed=1
  fi
  if wanted onnx "$STAGES"; then
    guard
    "$PY" -m edacc_eval.cli sherpa --shard-dir "$dir" --results "$DATA/results/$lang-sherpa.jsonl" \
      --model-dir "$ONNX_MODEL" --threads 8 --status "$DATA/logs/status-engine.json" || failed=1
  fi
  rescore
  echo "$(date '+%F %T') $lang done"
done
rescore
echo "$(date '+%F %T') DRIVER-DONE (errors: $failed)"
