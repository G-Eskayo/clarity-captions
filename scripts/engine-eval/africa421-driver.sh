#!/bin/bash
# #421 Africa screen: Omnilingual 300M CTC v1 and v2 (sherpa-onnx int8, the Android path) over FLEURS and held-out
# shards, one (model, shard set) job at a time through the machine's test-slot queue, so other jobs on the Mini can
# interleave. Files only, no nice, 4 threads, swap guard before each job. Resumable (results are keyed by clip id).
# Method: docs/perf/africa421-screen.md.
#   EVAL_REPO=<worktree> A421_SETS="fleurs heldout" scripts/engine-eval/africa421-driver.sh
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions worktree}"
DATA="${A421_DATA:-/Volumes/MARVIN-Cold/cache/seal-engines/africa421}"
W4="${A421_W4:-/Volumes/MARVIN-Cold/cache/seal-engines/wave4}"
SETS="${A421_SETS:-fleurs}"            # shard roots under $DATA: shards (FLEURS) and heldout-shards
LANGS="${A421_LANGS:-sw ha am yo om ig so zu xh wo af lg ln}"
STAGES="${A421_STAGES:-omnilingual omnilingual-v2}"
THREADS="${A421_THREADS:-4}"
PY="$W4/venv/bin/python"
SLOT="$HOME/.agents/venv/bin/python $HOME/.agents/lib/test_slot.py"
export PYTHONPATH="$REPO/scripts/engine-eval"
export MARVIN_TEST_SLOT_DIR="${MARVIN_TEST_SLOT_DIR:-$HOME/.cache/marvin/seal-slot}"
mkdir -p "$DATA/logs"

model_dir() {
  case "$1" in
    omnilingual) echo "$W4/models/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12";;
    omnilingual-v2) echo "$W4/models/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-v2-int8-2026-02-05";;
  esac
}
guard() {
  until "$PY" -m edacc_eval.swapguard --state "$DATA/logs/swap-history.json"; do
    echo "$(date '+%F %T') swap guard: pausing 10 min"; sleep 600
  done
}

echo "$(date '+%F %T') africa421 driver start: sets [$SETS] langs [$LANGS] stages [$STAGES]"
failed=0
for set in $SETS; do
  case "$set" in fleurs) root="$DATA/shards"; res="$DATA/results";; *) root="$DATA/$set-shards"; res="$DATA/$set-results";; esac
  mkdir -p "$res"
  for lang in $LANGS; do
    for stage in $STAGES; do
      for dir in "$root/$lang"/shard-*; do
        [ -f "$dir/manifest.jsonl" ] || continue
        guard
        $SLOT run --what "421 $set $lang $stage $(basename "$dir")" -- \
          "$PY" -m edacc_eval.cli wave4-run --kind omnilingual --model-dir "$(model_dir "$stage")" --shard-dir "$dir" \
          --results "$res/$lang-$stage.jsonl" --threads "$THREADS" || failed=1
        echo "$(date '+%F %T') $set $stage $lang $(basename "$dir") done"
      done
    done
  done
done
echo "$(date '+%F %T') DRIVER-DONE (errors: $failed)"
