#!/bin/bash
# #204: Serbian candidates on FLEURS sr_rs, one engine in memory at a time, files only (never the microphone), no nice.
# Stages: parakeet (shipped ultra-pal6 Core ML, no language hint: it hears Serbian as Croatian), apple (Dictation
# hr-HR, Apple's nearest; it has nothing for Serbian), onnx (Parakeet v3 int8, sherpa-onnx: the Android path), then
# the other ONNX candidates (edacc_eval/serbian_run.py, models under $DATA/models/sr, fetched by models/sr/fetch.sh). Between engines a swap guard waits while vm.swapusage has grown
# more than 1 GB in 10 minutes. Resumable. Method: docs/perf/serbian-asr-design.md.
#   EVAL_REPO=<worktree> scripts/engine-eval/serbian-driver.sh
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions worktree}"
DATA="${EU_DATA:-/Volumes/MARVIN-Cold/cache/seal-engines/europe}"
MODELS="${EU_MODELS:-$HOME/edacc-eval/models}"
BIN="${EU_BIN:-$DATA/build/release/engine-eval}"
STAGES="${SR_STAGES:-parakeet apple onnx candidates}"
CANDIDATES="${SR_CANDIDATES:-fastconformer-hr juznevesti-sr nemotron-hr whisper-turbo-sr whisper-large-v3-sr}"
ORT_PY="${SR_ORT_PY:-/Volumes/MARVIN-Cold/cache/seal-engines/wave4/venv/bin/python}"  # has sherpa-onnx + onnxruntime
SHARD="$DATA/shards/sr/shard-001"
PY="$DATA/venv/bin/python"
export PYTHONPATH="$REPO/scripts/engine-eval"
mkdir -p "$DATA/results" "$DATA/report" "$DATA/logs"

swap_mb() { sysctl -n vm.swapusage | sed -E 's/.*used = ([0-9.]+)M.*/\1/'; }
guard() {  # wait while swap is climbing: >1 GB growth over 10 minutes
  while :; do
    a=$(swap_mb); sleep 60; b=$(swap_mb)
    awk -v a="$a" -v b="$b" 'BEGIN{exit !(b - a < 100)}' && return 0
    echo "$(date '+%F %T') swap rising ($a -> $b MB): pausing 10 min"; sleep 600
  done
}
wanted() { case " $STAGES " in *" $1 "*) return 0;; esac; return 1; }
failed=0
if wanted parakeet; then guard
  "$BIN" run --shard-dir "$SHARD" --results "$DATA/results/sr-swift.jsonl" --engines local:ultra-pal6 \
    --models-dir "$MODELS" --status "$DATA/logs/status-sr.json" || failed=1; fi
if wanted apple; then guard
  "$BIN" run --shard-dir "$SHARD" --results "$DATA/results/sr-swift.jsonl" --engines apple-dictation --locale hr-HR \
    --models-dir "$MODELS" --status "$DATA/logs/status-sr.json" || failed=1; fi
if wanted onnx; then guard
  "$PY" -m edacc_eval.cli sherpa --shard-dir "$SHARD" --results "$DATA/results/sr-sherpa.jsonl" \
    --model-dir "$DATA/models/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8" --threads 8 --status "$DATA/logs/status-sr.json" || failed=1; fi
if wanted candidates; then for c in $CANDIDATES; do guard
  "$ORT_PY" -m edacc_eval.cli serbian-run --engine "$c" --shard-dir "$SHARD" --results "$DATA/results/sr-onnx.jsonl" \
    --models-dir "$DATA/models/sr" --threads 8 --status "$DATA/logs/status-sr.json" || failed=1; done; fi
"$PY" -m edacc_eval.cli report-serbian --shard-dir "$SHARD" --results "$DATA/results" \
  --out "$DATA/report/serbian-comparison.md" --json-out "$DATA/report/serbian.json" || failed=1
echo "$(date '+%F %T') SR-DRIVER-DONE (errors: $failed)"
