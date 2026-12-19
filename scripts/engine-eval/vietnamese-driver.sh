#!/bin/bash
# Vietnamese on Seal's own engine (#319), one command, on an Apple-silicon Mac (macOS 26):
#   EVAL_REPO=<clarity-captions checkout> VI_PY=<python with coremltools 9, onnx, torchaudio, sherpa-onnx 2.0.1,
#     soundfile, num2words, rapidfuzz, scikit-learn> scripts/engine-eval/vietnamese-driver.sh
# Fetches gipformer 1.5 (68M, offline zipformer) at the last MIT revision and FLEURS vi_vn (CC BY 4.0), converts the
# ONNX export to Core ML with our own translator (fp32, fp16, int8, 6/4/3/2-bit palettized encoders), then scores on
# the same clips: the ONNX export in fp32 (the reference) and int8 (the Android build) through sherpa-onnx, every
# Core ML build, and Apple's DictationTranscriber vi-VN. Then speed and memory, then the report.
# One model in memory at a time. Local only: no cloud service, no paid API. Resumable: every engine skips clips already
# in its result file. Method: docs/perf/vietnamese-coreml-design.md.
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin

REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions checkout}"
WORK="${VI_WORK:-/Volumes/MARVIN-Cold/cache/seal-engines/vi}"   # models, corpus, builds, results: off the internal disk
PY="${VI_PY:-$WORK/venv/bin/python}"
VARIANTS="${VI_VARIANTS:-fp32 fp16 int8 pal6 pal4 pal3 pal2}"
STAGES="${VI_STAGES:-fetch convert sherpa coreml apple latency report}"
THREADS="${VI_THREADS:-4}"
UNITS="${VI_COMPUTE_UNITS:-CPU_AND_GPU}"   # as Hebrew: the ANE compiler is not asked
LATENCY_CLIPS="${VI_LATENCY_CLIPS:-6}"
REV=dd9227dc                                # the last MIT revision; the model card switched to CC BY-NC 4.0 at c9afce3d
MODEL="$WORK/models/gipformer1.5-68M-rnnt-$REV"
# Apple allows each app 5 allocated speech locales. A CLI is identified by its signing identifier, so a second run of
# engine-eval at the same time (#318 cycles European locales) can use them all ("Too many allocated locales, 5
# maximum"). VI_BIN may point at a copy re-signed with its own identifier: codesign -s - -i engine-eval-vi -f <copy>.
BIN="${VI_BIN:-$REPO/Packages/EngineEval/.build/release/engine-eval}"
export PYTHONPATH="$REPO/scripts/engine-eval"
mkdir -p "$MODEL" "$WORK/corpus/vi_vn" "$WORK/builds" "$WORK/results" "$WORK/latency" "$WORK/report"
wanted() { case " $STAGES " in *" $1 "*) return 0;; esac; return 1; }
fetch() {  # fetch <hf path prefix> <dir> <file>...
  local base=$1 dir=$2; shift 2
  for f in "$@"; do
    local out="$dir/$(basename "$f")"
    [ -s "$out" ] && continue
    curl -sfL --retry 3 -o "$out.part" "https://huggingface.co/$base/$f" && mv "$out.part" "$out" \
      || { echo "fetch failed: $base $f"; return 1; }
  done
}
shards() { "$PY" -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1]))["shards"]))' "$WORK/shards/vi/index.json"; }

failed=0
if wanted fetch; then
  fetch "g-group-ai-lab/gipformer1.5-68M-rnnt/resolve/$REV" "$MODEL" README.md config.json tokens.txt \
    encoder.onnx decoder.onnx joiner.onnx encoder.int8.onnx decoder.int8.onnx joiner.int8.onnx || exit 1
  [ -f "$WORK/shards/vi/index.json" ] || {
    fetch "datasets/google/fleurs/resolve/70bb2e8/data/vi_vn" "$WORK/corpus/vi_vn" test.tsv audio/test.tar.gz || exit 1
    "$PY" -m edacc_eval.cli fleurs-shards --corpus "$WORK/corpus" --out "$WORK/shards" --languages vi || exit 1; }
fi
if wanted convert; then
  todo=""
  for v in $VARIANTS; do [ -f "$WORK/builds/$v/sizes.json" ] || todo="$todo $v"; done
  [ -z "$todo" ] || "$PY" -m zipformer_coreml.convert --onnx-dir "$MODEL" --out "$WORK/builds" --variants $todo \
    || { echo "conversion failed"; exit 1; }
fi
if wanted sherpa; then
  for prec in fp32 int8; do
    for s in $(shards); do
      echo "$(date '+%F %T') sherpa-onnx $prec $s"
      "$PY" -m edacc_eval.cli sherpa --shard-dir "$WORK/shards/vi/$s" --results "$WORK/results/vi-$s-sherpa.jsonl" \
        --model-dir "$MODEL" --threads "$THREADS" --model-type "" --precision $prec \
        --model-name "gipformer1.5-68m-vi-onnx-$prec" || failed=1
    done
  done
fi
if wanted coreml; then
  for v in $VARIANTS; do
    for s in $(shards); do
      echo "$(date '+%F %T') coreml $v $s"
      "$PY" -m zipformer_coreml.run score --language vi --variant "$v" --builds "$WORK/builds" \
        --shard-dir "$WORK/shards/vi/$s" --results "$WORK/results/vi-$s-coreml-$v.jsonl" --compute-units "$UNITS" \
        || failed=1
    done
  done
fi
if wanted apple; then
  (cd "$REPO/Packages/EngineEval" && swift build -c release) || { echo "swift build failed"; exit 1; }
  for s in $(shards); do
    echo "$(date '+%F %T') apple-dictation vi-VN $s"
    "$BIN" run --shard-dir "$WORK/shards/vi/$s" --results "$WORK/results/vi-$s-swift.jsonl" \
      --engines apple-dictation --locale vi-VN --status "$WORK/status-engine.json" || failed=1
  done
fi
if wanted latency; then
  clips=$(ls "$WORK/shards/vi/shard-001/audio/"*.wav | head -n "$LATENCY_CLIPS")
  for v in $VARIANTS; do
    echo "$(date '+%F %T') latency $v"
    "$PY" -m zipformer_coreml.run latency --variant "$v" --builds "$WORK/builds" --clips $clips \
      --out "$WORK/latency/$v.json" --compute-units "$UNITS" > /dev/null || failed=1
  done
fi
if wanted report; then
  "$PY" -m zipformer_coreml.report --language vi --shards "$WORK/shards" --results "$WORK/results" \
    --builds "$WORK/builds" --latency "$WORK/latency" --out "$WORK/report/vietnamese-coreml-comparison.md" \
    --json-out "$WORK/report/vietnamese-coreml.json" || failed=1
fi
echo "$(date '+%F %T') VIETNAMESE-DRIVER-DONE (errors: $failed)"
exit $failed
