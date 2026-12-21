#!/bin/bash
# #331: the myned-ai Greek fine-tune of Parakeet TDT 0.6B v3 on #318's 300 FLEURS Greek clips: ONNX Runtime fp32
# (reference, Android shape), then our own Core ML conversion of the encoder at fp16, 6-bit and 4-bit (front end left alone).
# One model in memory at a time, files only (never the microphone), no nice, swap guard between stages (pauses while
# `vm.swapusage` has grown more than 1 GB in 10 minutes). Resumable: each stage skips finished clips / packages.
#   EVAL_REPO=<worktree> scripts/engine-eval/greek-driver.sh
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions worktree}"
EU="${EU_DATA:-/Volumes/MARVIN-Cold/cache/seal-engines/europe}"
GR="${GR_DATA:-/Volumes/MARVIN-Cold/cache/seal-engines/greek}"
EXPORT="${GR_EXPORT:-$GR/myned-ai-c314e68}"
PY="${GR_PY:-/Volumes/MARVIN-Cold/cache/venvs/fastconformer-320/bin/python}"   # coremltools 9, onnx, onnxruntime
STAGES="${GR_STAGES:-onnx fp16 pal6 pal4}"
SHARD="$EU/shards/el/shard-001"
RES="$GR/results/el-finetune.jsonl"
export PYTHONPATH="$REPO/scripts/engine-eval"
mkdir -p "$GR/results" "$GR/coreml" "$GR/logs"

guard() {
  until "$PY" -m edacc_eval.swapguard --state "$GR/logs/swap-history.json"; do
    echo "$(date '+%F %T') swap guard: pausing 10 min"; sleep 600
  done
}
echo "$(date '+%F %T') greek driver start ($STAGES)"
for stage in $STAGES; do
  guard
  if [ "$stage" = onnx ]; then
    "$PY" -m parakeet_tdt.run score --export "$EXPORT" --shard-dir "$SHARD" --results "$RES" \
      --model myned-greek-onnx-fp32 --status "$GR/logs/status.json" || echo "stage $stage failed"
  else
    pkg="$GR/coreml/Encoder-$stage.mlpackage"
    if [ ! -d "$pkg" ]; then
      "$PY" -m parakeet_tdt.run convert --export "$EXPORT" --frames 2600 --variant "$stage" --out "$pkg" \
        | tee "$GR/logs/convert-$stage.json" || { echo "convert $stage failed"; continue; }
      guard
    fi
    "$PY" -m parakeet_tdt.run score --export "$EXPORT" --shard-dir "$SHARD" --results "$RES" \
      --model "myned-greek-coreml-$stage" --mlpackage "$pkg" --status "$GR/logs/status.json" || echo "stage $stage failed"
  fi
  echo "$(date '+%F %T') $stage done; $(sysctl -n vm.swapusage)"
done
echo "$(date '+%F %T') GREEK-DRIVER-DONE"
