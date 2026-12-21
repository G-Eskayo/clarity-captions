#!/bin/bash
# VIVOS test (760 clips, 19 speakers): the out-of-domain check for the VietASR fine-tune (#319).
#   EVAL_REPO=<clarity-captions checkout> [VI_FT=ft-e5] scripts/engine-eval/vietnamese-vivos-driver.sh
# Scores the Android (int8) and iPhone (Core ML 4-bit) builds of the fine-tune, its base and gipformer, then Apple's
# DictationTranscriber. Needs the builds from vietnamese-driver.sh and vietnamese-alternatives-driver.sh, the
# fine-tune's int8 files (`python -m zipformer_coreml.int8 <model dir>`, onnxruntime needed), engine-eval built, and
# the corpus unpacked in $VI_WORK/corpus/vivos/vivos. VIVOS is CC BY-NC-SA 4.0: score only, never train or publish it.
# One model at a time; resumable (every engine skips clips already in its result file).
set -uo pipefail
REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions checkout}"
WORK="${VI_WORK:-/Volumes/MARVIN-Cold/cache/seal-engines/vi}"
PY="${VI_PY:-$WORK/venv/bin/python}"
BIN="${VI_BIN:-$REPO/Packages/EngineEval/.build/release/engine-eval}"
FT="${VI_FT:-ft-e5}"
SHARDS="$WORK/shards/vivos"; OUT="$WORK/results-vivos"
export PYTHONPATH="$REPO/scripts/engine-eval"
mkdir -p "$OUT"
[ -f "$SHARDS/index.json" ] || "$PY" -m edacc_eval.vivos --corpus "$WORK/corpus/vivos/vivos" --out "$SHARDS" \
  --target-hours 0.4 || exit 1
failed=0
score() {  # score <key> <model dir> <onnx label> <language> <Core ML builds>
  for d in "$SHARDS"/shard-*; do
    s=$(basename "$d")
    "$PY" -m edacc_eval.cli sherpa --shard-dir "$d" --results "$OUT/$1-$s-sherpa.jsonl" --model-dir "$WORK/models/$2" \
      --threads "${VI_THREADS:-4}" --model-type "" --precision int8 --model-name "$3-int8" || failed=1
    "$PY" -m zipformer_coreml.run score --language "$4" --variant pal4 --builds "$5" --shard-dir "$d" \
      --results "$OUT/$1-$s-coreml-pal4.jsonl" --compute-units "${VI_COMPUTE_UNITS:-CPU_AND_GPU}" || failed=1
  done
}
score "$FT" "vietasr-$FT" "vietasr-$FT-vi-onnx" "vi-$FT" "$WORK/alt/$FT/builds"
score zzasdf sherpa-onnx-zipformer-vi-2025-04-20 zzasdf-vietasr-68m-vi-onnx vi-zzasdf "$WORK/alt/zzasdf/builds"
score gipformer gipformer1.5-68M-rnnt-dd9227dc gipformer1.5-68m-vi-onnx vi "$WORK/builds"
for d in "$SHARDS"/shard-*; do
  "$BIN" run --shard-dir "$d" --results "$OUT/apple-$(basename "$d")-swift.jsonl" --engines apple-dictation \
    --locale vi-VN --status "$OUT/apple-status.json" || failed=1
done
echo "$(date '+%F %T') VI-VIVOS-DONE (errors: $failed)"
exit $failed
