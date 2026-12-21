#!/bin/bash
# #323 wave 4 screen: open ONNX models (Android path) and Apple's DictationTranscriber on 100 FLEURS clips a language.
# Sequential, one model in memory at a time, files only (never the microphone), no nice. The swap guard waits while
# swap has grown more than 1 GB in 10 minutes. Resumable. Method: docs/perf/wave4-screen.md.
#   EVAL_REPO=<worktree> scripts/engine-eval/wave4-driver.sh
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions worktree}"
DATA="${W4_DATA:-/Volumes/MARVIN-Cold/cache/seal-engines/wave4}"
LANGS="${W4_LANGS:-hi id tr th sw am ha yo}"
STAGES="${W4_STAGES:-omnilingual omnilingual-v2 dolphin-base dolphin-small indic-hi vaani-hi nemotron apple}"
BIN="${W4_BIN:-/Volumes/MARVIN-Cold/cache/seal-engines/europe/build/release/engine-eval}"
PY="$DATA/venv/bin/python"
M="$DATA/models"
export PYTHONPATH="$REPO/scripts/engine-eval"
mkdir -p "$DATA/results" "$DATA/report" "$DATA/logs"

wanted() { case " $2 " in *" $1 "*) return 0;; esac; return 1; }
guard() {
  until "$PY" -m edacc_eval.swapguard --state "$DATA/logs/swap-history.json"; do
    echo "$(date '+%F %T') swap guard: pausing 10 min"; sleep 600
  done
}
model() {  # stage -> kind dir
  case "$1" in
    omnilingual) echo "omnilingual $M/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12";;
    dolphin-base) echo "dolphin $M/sherpa-onnx-dolphin-base-ctc-multi-lang-int8-2025-04-02";;
    dolphin-small) echo "dolphin $M/sherpa-onnx-dolphin-small-ctc-multi-lang-int8-2025-04-02";;
    omnilingual-v2) echo "omnilingual $M/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-v2-int8-2026-02-05";;
    indic-hi) echo "onnx-asr $M/ai4bharat-indicconformer-hi-onnx";;
    vaani-hi) echo "onnx-asr $M/artpark-iisc-vaani-fastconformer-hi-onnx";;
    nemotron) echo "nemotron $M/sherpa-onnx-nemotron-3.5-asr-streaming-0.6b-560ms-int8-2026-06-11";;
  esac
}
rescore() {
  "$PY" -m edacc_eval.cli report-wave4 --shards "$DATA/shards" --results "$DATA/results" \
    --out "$DATA/report/wave4-fleurs-results.md" --json-out "$DATA/report/wave4-fleurs-results.json" || echo "re-score failed"
}

echo "$(date '+%F %T') wave4 driver start: $LANGS ($STAGES)"
failed=0
for stage in $STAGES; do
  for lang in $LANGS; do
    dir="$DATA/shards/$lang/shard-001"
    [ -f "$dir/manifest.jsonl" ] || { echo "no shard for $lang"; failed=1; continue; }
    if [ "$stage" = apple ]; then
      for loc in $("$PY" -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1]))["locales"]))' "$DATA/shards/$lang/index.json"); do
        guard
        "$BIN" run --shard-dir "$dir" --results "$DATA/results/$lang-apple.jsonl" --engines apple-dictation \
          --locale "$loc" --models-dir "$DATA/models" --status "$DATA/logs/status-engine.json" || failed=1
      done
    else
      case "$stage" in *-hi) [ "$lang" != hi ] && continue;; esac
      [ "$stage" = nemotron ] && case " hi tr th id " in *" $lang "*) ;; *) continue;; esac
      set -- $(model "$stage")
      guard
      "$PY" -m edacc_eval.cli wave4-run --kind "$1" --model-dir "$2" --shard-dir "$dir" \
        --results "$DATA/results/$lang-$stage.jsonl" --threads 4 || failed=1
    fi
    echo "$(date '+%F %T') $stage $lang done"
  done
  rescore
done
rescore
echo "$(date '+%F %T') DRIVER-DONE (errors: $failed)"
