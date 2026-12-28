#!/bin/bash
# Score the Malay fine-tune (#453) the way #427 scored Scicom: every digit-free FLEURS ms test clip, sherpa-onnx
# zipformer CTC (the Android path), int8 as shipped. Also scores stock Scicom after our dequantize -> requantize
# round trip, to show the round trip alone changes nothing. Then the paired report against Apple and stock Scicom.
# Run through the machine's test slot. Method: docs/perf/malay-finetune.md.
#   EVAL_REPO=<worktree> scripts/engine-eval/ms-ft-score.sh [<export dir>]
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions worktree}"
W="${MS_FT_WORK:-/Volumes/MARVIN-Cold/cache/seal-engines/ms453}"
T427="${MS_FT_T427:-/Volumes/MARVIN-Cold/cache/seal-engines/tl427}"
POOL="${MS_FT_POOL:-/Volumes/MARVIN-Cold/cache/seal-engines/gpu-pool}"
JOB="${MS_FT_JOB:-ms-ft}"
TAG="${MS_FT_TAG:-ms-ft}"
QPY="${MS_FT_QPY:-/Volumes/MARVIN-Cold/cache/seal-engines/vi/ft/venv/bin/python}"  # has onnxruntime + torch
PY="$T427/venv/bin/python"                                                        # has sherpa-onnx
SRC="$REPO/scripts/engine-eval"
EXPORT="${1:-$(ls -d "$POOL"/jobs/$JOB/v*/export 2>/dev/null | sort -V | tail -1)}"
[ -s "$EXPORT/model.fp32.onnx" ] || { echo "no export at '$EXPORT'"; exit 1; }
mkdir -p "$W/models/$TAG" "$W/models/scicom-requant" "$W/results" "$W/logs"
cd "$W/logs" || exit 1   # never run Python from a data folder
q() { "$QPY" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from vi_finetune.dequant import main; main(sys.argv[2:])' "$SRC" "$@"; }
cli() { "$PY" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from edacc_eval.cli import main; sys.exit(main(sys.argv[2:]))' "$SRC" "$@"; }
failed=0
cp "$EXPORT/tokens.txt" "$EXPORT/SOURCES" "$W/models/$TAG/"
[ -s "$W/models/$TAG/model.int8.onnx" ] || q "$EXPORT/model.fp32.onnx" "$W/models/$TAG/model.int8.onnx" --requantize || failed=1
SC="$T427/models/scicom-tiny-malaysian-stt-ctc"
[ -s "$W/model/model.fp32.onnx" ] || q "$SC/model.int8.onnx" "$W/model/model.fp32.onnx" || failed=1
cp "$SC/tokens.txt" "$W/models/scicom-requant/"
[ -s "$W/models/scicom-requant/model.int8.onnx" ] || q "$W/model/model.fp32.onnx" "$W/models/scicom-requant/model.int8.onnx" --requantize || failed=1
cp "$T427/results/ms-apple.jsonl" "$T427/results/ms-scicom.jsonl" "$W/results/"
for m in "$TAG" scicom-requant; do
  cli wave4-run --kind zipformer-ctc --model-dir "$W/models/$m" --shard-dir "$T427/shards/ms/shard-001" \
    --results "$W/results/ms-$m.jsonl" --threads 4 --model-name "scicom-$m" || failed=1
done
"$QPY" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from vi_finetune.ms_report import main; main(sys.argv[2:])' "$SRC" \
  --shards "$T427/shards/ms" --results "$W/results" --out "$REPO/docs/perf/malay-finetune-results.md" \
  --json-out "$REPO/docs/perf/malay-finetune.json" || failed=1
echo "$(date '+%F %T') MS-FT-SCORE-DONE (errors: $failed)"
exit $failed
