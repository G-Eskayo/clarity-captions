#!/bin/bash
# #427 Malay + Tagalog screen: every digit-free FLEURS test clip (ms_my, fil_ph) plus the Silencio held-out Tagalog
# set, open ONNX models (the Android path) and Apple's DictationTranscriber ms-MY. Sequential, one model in memory at
# a time, files only (never the microphone). The swap guard waits while swap has grown more than 1 GB in 10 minutes.
# Resumable. Run each stage through the machine's test slot. Method: docs/perf/malay-tagalog-screen.md.
#   EVAL_REPO=<worktree> T427_STAGES="shards" scripts/engine-eval/tl427-driver.sh
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions worktree}"
DATA="${T427_DATA:-/Volumes/MARVIN-Cold/cache/seal-engines/tl427}"
W4="${T427_W4:-/Volumes/MARVIN-Cold/cache/seal-engines/wave4/models}"
STAGES="${T427_STAGES:-shards quantize tl-rnnt-int8 tl-rnnt-fp32 tl-ctc-int8 tl-omnilingual tl-omnilingual-v2 ms-scicom ms-scicom-live ms-omnilingual ms-omnilingual-v2 ms-apple}"
BIN="${T427_BIN:-/Volumes/MARVIN-Cold/cache/seal-engines/europe/build/release/engine-eval}"
THREADS="${T427_THREADS:-4}"
PY="$DATA/venv/bin/python"
SRC="$REPO/scripts/engine-eval"
NC="$DATA/models/ncspeech-tl-fastconformer-hybrid-large-onnx"
NC8="$DATA/models/ncspeech-tl-fastconformer-hybrid-large-onnx-int8"
SC="$DATA/models/scicom-tiny-malaysian-stt-ctc"
OMNI="$W4/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12"
OMNI2="$W4/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-v2-int8-2026-02-05"
mkdir -p "$DATA/results" "$DATA/report" "$DATA/logs"
cd "$DATA/logs" || exit 1   # never run Python from a data folder

cli() { "$PY" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from edacc_eval.cli import main; sys.exit(main(sys.argv[2:]))' "$SRC" "$@"; }
guard() {
  until "$PY" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from edacc_eval.swapguard import main; sys.exit(main(sys.argv[2:]))' \
        "$SRC" --state "$DATA/logs/swap-history.json"; do
    echo "$(date '+%F %T') swap guard: pausing 10 min"; sleep 600
  done
}
run() { # results-name shard kind model-dir [extra args]
  local name=$1 shard=$2 kind=$3 dir=$4; shift 4
  guard
  cli wave4-run --kind "$kind" --model-dir "$dir" --shard-dir "$DATA/shards/$shard/shard-001" \
    --results "$DATA/results/$name.jsonl" --threads "$THREADS" "$@" || failed=1
}
both_tl() { # results-prefix kind model-dir [extra args]: FLEURS then held-out
  local p=$1; shift
  run "tl-$p" tl "$@"; run "tl-silencio-$p" tl-silencio "$@"
}
rescore() {
  cli report-427 --shards "$DATA/shards" --results "$DATA/results" \
    --out "$DATA/report/malay-tagalog-results.md" --json-out "$DATA/report/malay-tagalog-results.json" || echo "re-score failed"
}

echo "$(date '+%F %T') #427 driver start: $STAGES"
failed=0
for stage in $STAGES; do
  case "$stage" in
    shards)
      [ -f "$DATA/shards/ms/index.json" ] || cli fleurs-shards --corpus "$DATA/corpus" --out "$DATA/shards" --languages ms --max-clips 100000 || failed=1
      [ -f "$DATA/shards/tl/index.json" ] || cli fleurs-shards --corpus "$DATA/corpus" --out "$DATA/shards" --languages tl --max-clips 100000 || failed=1
      [ -f "$DATA/shards/tl-silencio/index.json" ] || cli silencio-shards --parquet "$DATA/dl/silencio-tagalog" \
        --out "$DATA/shards/tl-silencio" --revision 9fd981c7c51c1406b4a6f93bab35bc090b8ab425 || failed=1;;
    quantize)
      mkdir -p "$NC8"; cp "$NC/config.json" "$NC/vocab.txt" "$NC8/"
      for part in encoder-model decoder_joint-model model; do
        [ -s "$NC8/$part.int8.onnx" ] || "$PY" -I "$SRC/quantize_onnx_int8.py" "$NC/$part.onnx" "$NC8/$part.int8.onnx" --per-channel --qint8 || failed=1
      done;;
    tl-rnnt-int8) both_tl ncspeech-rnnt-int8 onnx-asr "$NC8" --quantization int8 --model-name ncspeech-tl-rnnt-int8;;
    tl-rnnt-fp32) both_tl ncspeech-rnnt-fp32 onnx-asr "$NC" --quantization fp32 --model-name ncspeech-tl-rnnt-fp32;;
    tl-ctc-int8) both_tl ncspeech-ctc-int8 onnx-asr "$NC8" --quantization int8 --model-type nemo-conformer-ctc --model-name ncspeech-tl-ctc-int8;;
    tl-omnilingual) both_tl omnilingual omnilingual "$OMNI";;
    tl-omnilingual-v2) both_tl omnilingual-v2 omnilingual "$OMNI2";;
    ms-scicom) run ms-scicom ms zipformer-ctc "$SC" --model-name scicom-tiny-malaysian-ctc-v6;;
    ms-scicom-live) run ms-scicom-live ms zipformer2-ctc-streaming "$SC/streaming/640ms" --model-name scicom-tiny-malaysian-ctc-live-640ms;;
    ms-omnilingual) run ms-omnilingual ms omnilingual "$OMNI";;
    ms-omnilingual-v2) run ms-omnilingual-v2 ms omnilingual "$OMNI2";;
    ms-apple)
      guard
      "$BIN" run --shard-dir "$DATA/shards/ms/shard-001" --results "$DATA/results/ms-apple.jsonl" --engines apple-dictation \
        --locale ms-MY --models-dir "$DATA/models" --status "$DATA/logs/status-engine.json" || failed=1;;
    *) echo "unknown stage $stage"; failed=1;;
  esac
  echo "$(date '+%F %T') $stage done"
  [ "$stage" = shards ] || [ "$stage" = quantize ] || rescore
done
echo "$(date '+%F %T') DRIVER-DONE (errors: $failed)"
exit $failed
