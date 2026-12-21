#!/bin/bash
# Licence-clean alternatives to gipformer for Vietnamese (#319), on the same 857 FLEURS vi clips and normaliser:
#   EVAL_REPO=<clarity-captions checkout> [VI_ALT_MODELS="vietasr zzasdf hynt"] scripts/engine-eval/vietnamese-alternatives-driver.sh
# Per model: the published ONNX through sherpa-onnx (fp32 and int8 where published; viet-asr's fp32 is its int8 export
# folded back by zipformer_coreml.dequantize), then our translator to Core ML fp16 and 4-bit, scored, timed. Then
# vi_alternatives.py writes the table with gipformer and Apple from vietnamese-driver.sh's results. Run that driver's
# fetch stage first (the shards). Models are fetched by hand (see docs/perf/vietnamese-alternatives.md). One model in
# memory at a time; resumable (every engine skips clips already in its result file).
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions checkout}"
WORK="${VI_WORK:-/Volumes/MARVIN-Cold/cache/seal-engines/vi}"
PY="${VI_PY:-$WORK/venv/bin/python}"
MODELS="${VI_ALT_MODELS:-vietasr zzasdf hynt}"
STAGES="${VI_STAGES:-sherpa convert coreml latency report}"
VARIANTS="${VI_VARIANTS:-fp16 pal4}"
THREADS="${VI_THREADS:-4}"
UNITS="${VI_COMPUTE_UNITS:-CPU_AND_GPU}"
export PYTHONPATH="$REPO/scripts/engine-eval"
wanted() { case " $STAGES " in *" $1 "*) return 0;; esac; return 1; }
# ft-<tag>: a VietASR fine-tune (vi_finetune.train --export) copied to models/vietasr-ft-<tag>
dir_of() { case $1 in vietasr) echo viet-asr-fe418359;; zzasdf) echo sherpa-onnx-zipformer-vi-2025-04-20;;
  hynt) echo sherpa-onnx-zipformer-vi-30M-2026-02-09;; ft-*) echo "vietasr-${1}";; esac; }
onnx_name() { case $1 in vietasr) echo viet-asr-86m-vi-onnx;; zzasdf) echo zzasdf-vietasr-68m-vi-onnx;;
  hynt) echo hynt-zipformer-30m-vi-onnx;; ft-*) echo "vietasr-${1}-vi-onnx";; esac; }
shards() { "$PY" -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1]))["shards"]))' "$WORK/shards/vi/index.json"; }
failed=0
for m in $MODELS; do
  MODEL="$WORK/models/$(dir_of "$m")"; ALT="$WORK/alt/$m"
  mkdir -p "$ALT/builds" "$ALT/results" "$ALT/latency"
  if wanted sherpa; then
    for prec in fp32 int8; do
      [ $prec = int8 ] && [ ! -e "$MODEL/encoder.int8.onnx" ] && continue  # a fine-tune's come from zipformer_coreml.int8
      for s in $(shards); do
        echo "$(date '+%F %T') $m sherpa-onnx $prec $s"
        "$PY" -m edacc_eval.cli sherpa --shard-dir "$WORK/shards/vi/$s" --results "$ALT/results/vi-$s-sherpa.jsonl" \
          --model-dir "$MODEL" --threads "$THREADS" --model-type "" --precision $prec \
          --model-name "$(onnx_name "$m")-$prec" || failed=1
      done
    done
  fi
  if wanted convert; then
    todo=""
    for v in $VARIANTS; do [ -f "$ALT/builds/$v/sizes.json" ] || todo="$todo $v"; done
    [ -z "$todo" ] || /usr/bin/time -l "$PY" -m zipformer_coreml.convert --onnx-dir "$MODEL" --out "$ALT/builds" \
      --variants $todo 2> "$ALT/convert-time.txt" || { echo "$m conversion failed"; tail "$ALT/convert-time.txt"; failed=1; continue; }
  fi
  if wanted coreml; then
    for v in $VARIANTS; do
      for s in $(shards); do
        echo "$(date '+%F %T') $m coreml $v $s"
        "$PY" -m zipformer_coreml.run score --language "vi-$m" --variant "$v" --builds "$ALT/builds" \
          --shard-dir "$WORK/shards/vi/$s" --results "$ALT/results/vi-$s-coreml-$v.jsonl" --compute-units "$UNITS" \
          || failed=1
      done
    done
  fi
  if wanted latency; then
    clips=$(ls "$WORK/shards/vi/shard-001/audio/"*.wav | head -n 6)
    for v in $VARIANTS; do
      "$PY" -m zipformer_coreml.run latency --variant "$v" --builds "$ALT/builds" --clips $clips \
        --out "$ALT/latency/$v.json" --compute-units "$UNITS" > /dev/null || failed=1
    done
  fi
done
if wanted report; then
  "$PY" -m zipformer_coreml.vi_alternatives --work "$WORK" --out "$WORK/report/vietnamese-alternatives.md" \
    --json-out "$WORK/report/vietnamese-alternatives.json" || failed=1
fi
echo "$(date '+%F %T') VI-ALTERNATIVES-DONE (errors: $failed)"
exit $failed
