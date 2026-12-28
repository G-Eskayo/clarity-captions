#!/bin/bash
# Score the round-2 VietASR fine-tune (#319) once Kaggle has finished it, the same way as round 1:
#   EVAL_REPO=<clarity-captions checkout> scripts/engine-eval/vi-ft-r2-score.sh [<pulled export dir>]
# The export dir defaults to the newest gpu-pool output of vi-ft-r2 that has export/encoder.onnx. Copies it to
# $VI_WORK/models/vietasr-ft-r2, makes the Android int8 build, then runs the FLEURS (alternatives) and VIVOS drivers
# for ft-r2 (Core ML 4-bit + int8) and writes the report. Run it through the Mini's test slot: one heavy job at a time.
set -uo pipefail
REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions checkout}"
WORK="${VI_WORK:-/Volumes/MARVIN-Cold/cache/seal-engines/vi}"
PY="${VI_PY:-$WORK/venv/bin/python}"
POOL="${SEAL_GPU_POOL_ROOT:-/Volumes/MARVIN-Cold/cache/seal-engines/gpu-pool}"
EXPORT="${1:-}"
TAG="${VI_FT_TAG:-r2}"        # r2, or r2e8 for the 8-epoch run
JOB="${VI_FT_JOB:-vi-ft-r2}"  # its gpu_pool job
if [ -z "$EXPORT" ]; then
  EXPORT=$(ls -d "$POOL"/jobs/$JOB/v*/export 2>/dev/null | sort -V | tail -1)
fi
[ -f "$EXPORT/encoder.onnx" ] || { echo "no export with encoder.onnx at '$EXPORT'"; exit 1; }
DEST="$WORK/models/vietasr-ft-$TAG"
mkdir -p "$DEST"
for f in encoder.onnx decoder.onnx joiner.onnx tokens.txt bpe.model SOURCES; do
  [ -f "$EXPORT/$f" ] && cp "$EXPORT/$f" "$DEST/$f"
done
[ -f "$DEST/config.json" ] || cp "$WORK/models/sherpa-onnx-zipformer-vi-2025-04-20/config.json" "$DEST/config.json"
export PYTHONPATH="$REPO/scripts/engine-eval"
INT8_PY="${VI_INT8_PY:-$WORK/ft/venv/bin/python}"  # the int8 build needs onnxruntime; the scoring venv has none
[ -f "$DEST/encoder.int8.onnx" ] || "$INT8_PY" -m zipformer_coreml.int8 "$DEST" || exit 1
EVAL_REPO="$REPO" VI_ALT_MODELS=ft-$TAG VI_VARIANTS=pal4 VI_STAGES="sherpa convert coreml" \
  "$REPO/scripts/engine-eval/vietnamese-alternatives-driver.sh" || exit 1
EVAL_REPO="$REPO" VI_FT=ft-$TAG "$REPO/scripts/engine-eval/vietnamese-vivos-driver.sh" || exit 1
"$PY" -m vi_finetune.report --work "$WORK" --tag "$TAG" --against e5 --out "$REPO/docs/perf/vietnamese-finetune-$TAG-results.md" \
  --json-out "$REPO/docs/perf/vietnamese-finetune-$TAG.json"
