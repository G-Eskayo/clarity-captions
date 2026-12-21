#!/bin/bash
# #342: small open Russian zipformers (Vosk, Apache-2.0) against Parakeet on every digit-free FLEURS ru test clip.
#   EVAL_REPO=<clarity-captions worktree> [RU_STAGES="shards parakeet apple onnx report"] russian-small-driver.sh
# Stages: shards (620 clips; #318's 300 are a subset, so its results are reused), parakeet and apple (the missing clips),
# onnx (each Vosk model, fp32 and int8), convert + coreml + latency (our translator, offline models only), report.
# Models: fetched and pinned by <work>/fetch.sh. One engine in memory at a time, files only, resumable.
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin
REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions worktree}"
COLD="${RU_COLD:-/Volumes/MARVIN-Cold/cache/seal-engines}"
WORK="${RU_WORK:-$COLD/ru-small}"
EU="$COLD/europe"
PY="$EU/venv/bin/python"        # sherpa-onnx, FLEURS
CPY="$COLD/vi/venv/bin/python"  # coremltools, onnx
STAGES="${RU_STAGES:-shards parakeet apple onnx report}"
MODELS="${RU_MODELS:-vosk-big vosk-small vosk-small-streaming}"
COREML_MODELS="${RU_COREML_MODELS:-vosk-big vosk-small}"
VARIANTS="${RU_VARIANTS:-fp16 pal4}"
SHARD="$WORK/shards/ru/shard-001"
export PYTHONPATH="$REPO/scripts/engine-eval"
mkdir -p "$WORK/results" "$WORK/logs" "$WORK/report"
wanted() { case " $STAGES " in *" $1 "*) return 0;; esac; return 1; }
guard() { until "$PY" -m edacc_eval.swapguard --state "$WORK/logs/swap-history.json"; do
  echo "$(date '+%F %T') swap guard: pausing 10 min"; sleep 600; done; }
say() { echo "$(date '+%F %T') $*"; }
failed=0
if wanted shards; then
  [ -f "$SHARD/manifest.jsonl" ] || "$PY" -m edacc_eval.cli fleurs-shards --corpus "$EU/corpus" --out "$WORK/shards" \
    --languages ru --max-clips 100000 || exit 1
  for k in swift sherpa; do [ -f "$WORK/results/ru-$k.jsonl" ] || cp "$EU/results/ru-$k.jsonl" "$WORK/results/"; done
fi
[ "$(wc -l < "$SHARD/manifest.jsonl")" -eq 620 ] || { echo "expected 620 clips"; exit 1; }
if wanted parakeet; then
  guard; say "Parakeet Ultra, Core ML"
  "$EU/build/release/engine-eval" run --shard-dir "$SHARD" --results "$WORK/results/ru-swift.jsonl" \
    --engines local:ultra-pal6 --models-dir "$HOME/edacc-eval/models" --status "$WORK/logs/status.json" || failed=1
  guard; say "Parakeet v3, sherpa-onnx int8"
  "$PY" -m edacc_eval.cli sherpa --shard-dir "$SHARD" --results "$WORK/results/ru-sherpa.jsonl" \
    --model-dir "$EU/models/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8" --threads 8 || failed=1
fi
if wanted apple; then
  guard; say "Apple DictationTranscriber"
  "$EU/build/release/engine-eval" run --shard-dir "$SHARD" --results "$WORK/results/ru-swift.jsonl" \
    --engines apple-dictation --locale ru-RU --models-dir "$HOME/edacc-eval/models" \
    --status "$WORK/logs/status.json" || failed=1
fi
if wanted onnx; then
  for m in $MODELS; do for p in int8 fp32; do
    stream=""; [ "$m" = vosk-small-streaming ] && stream="--streaming"
    guard; say "$m sherpa-onnx $p"
    "$PY" -m edacc_eval.cli sherpa --shard-dir "$SHARD" --results "$WORK/results/$m-onnx.jsonl" \
      --model-dir "$WORK/models/$m" --threads 8 --model-type "" --precision $p $stream \
      --model-name "$m-ru-onnx-$p" || failed=1
  done; done
fi
for m in $COREML_MODELS; do
  B="$WORK/builds/$m"
  if wanted convert; then
    guard; say "$m to Core ML: $VARIANTS"
    [ -f "$WORK/models/$m/config.json" ] || echo '{"feature_dim": 80}' > "$WORK/models/$m/config.json"
    "$CPY" -m zipformer_coreml.convert --onnx-dir "$WORK/models/$m" --out "$B" --variants $VARIANTS \
      || { failed=1; continue; }
  fi
  for v in $VARIANTS; do
    if wanted coreml; then
      guard; say "$m Core ML $v"
      "$CPY" -m zipformer_coreml.run score --language "ru-$m" --variant "$v" --builds "$B" --shard-dir "$SHARD" \
        --results "$WORK/results/$m-coreml-$v.jsonl" || failed=1
    fi
    if wanted latency; then
      "$CPY" -m zipformer_coreml.run latency --variant "$v" --builds "$B" --clips $(ls "$SHARD"/audio/*.wav | head -6) \
        --out "$WORK/latency/$m-$v.json" > /dev/null || failed=1
    fi
  done
done
if wanted report; then
  "$PY" -m edacc_eval.ru_small --shard "$SHARD" --results "$WORK/results" --models "$WORK/models" \
    --builds "$WORK/builds" --out "$WORK/report/russian-small-results.md" \
    --json-out "$WORK/report/russian-small.json" || failed=1
fi
say "RU-SMALL-DONE (errors: $failed)"
exit $failed
