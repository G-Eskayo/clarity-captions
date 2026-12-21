#!/bin/bash
# The Estonian engine test (#366), one command, on an Apple-silicon Mac (macOS 26):
#   EVAL_REPO=<clarity-captions checkout> scripts/engine-eval/estonian-driver.sh
# Fetches the pinned test sets (FLEURS et; VoxPopuli et; Common Voice 22 et) and cuts them into shards, then
# engine by engine fetches the pinned model, runs it over every shard of every set and rewrites the report. Engines:
# TalTech streaming zipformer (open-source) and Parakeet Ultra 6-bit (the reference).
# Every engine runs locally; no cloud service, no paid API.
# Resumable: each engine skips clips already in the shard's result file. Method: docs/perf/estonian-coreml-design.md.
# ET_DELETE_MODELS=1 deletes each model once it has done every shard (one model on disk at a time);
# ET_DELETE_AUDIO=1 deletes the downloaded audio (shard WAVs, parquet, tarball) once every engine has scored it.
# Needs the eval venv (sherpa-onnx 2.0.1, transformers, torch, librosa, scipy, soundfile, pyarrow, rapidfuzz).
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin

REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions checkout}"
WORK="${ET_WORK:-$HOME/estonian-eval}"            # corpus, shards, models, results, venv: outside the repo
PY="${ET_PY:-$WORK/venv/bin/python}"
ENGINES="${ET_ENGINES:-taltech parakeet}"
SETS="${ET_SETS:-et_fleurs et_voxpopuli et_common_voice}"       # shard sets: FLEURS, VoxPopuli, Common Voice
THREADS="${ET_THREADS:-8}"
BIN="$REPO/Packages/EngineEval/.build/release/engine-eval"
export PYTHONPATH="$REPO/scripts/engine-eval"
mkdir -p "$WORK/corpus" "$WORK/models" "$WORK/results" "$WORK/report" "$WORK/logs"

TOKEN="${HF_TOKEN:-$(cat "$HOME/.cache/huggingface/token" 2>/dev/null)}"
fetch() {  # fetch <repo> <revision> <dir> <file>...: pinned revisions; each model in its own folder
  local repo=$1 rev=$2 dir=$3; shift 3
  local auth=()
  [ -n "$TOKEN" ] && auth=(-H "Authorization: Bearer $TOKEN")
  mkdir -p "$dir"
  for f in "$@"; do
    local out="$dir/$(basename "$f")"
    [ -s "$out" ] && continue
    curl -sfL --retry 3 "${auth[@]}" -o "$out.part" "https://huggingface.co/$repo/resolve/$rev/$f" && mv "$out.part" "$out" \
      || { echo "fetch failed: $repo $f"; return 1; }
  done
  echo "$repo@$rev" > "$dir/SOURCE"
}

wanted() { case " $2 " in *" $1 "*) return 0;; esac; return 1; }

# Data (licenses: estonian-coreml-design.md). Not needed again once a set's shards exist.
# FLEURS et test split, CC BY 4.0, the commit #332 uses.
if wanted et_fleurs "$SETS" && [ ! -f "$WORK/shards/et_fleurs/index.json" ]; then
  fetch datasets/google/fleurs 70bb2e8 "$WORK/corpus/et_et" data/et_EE/test.tsv data/et_EE/audio/test.tar.gz || exit 1
  "$PY" -m edacc_eval.cli fleurs-shards --corpus "$WORK/corpus" --out "$WORK/shards" --languages et || exit 1
  # Rename to match our shard naming
  mkdir -p "$WORK/shards/et_fleurs"
  mv "$WORK/shards/et"/* "$WORK/shards/et_fleurs/" 2>/dev/null || true
  rmdir "$WORK/shards/et" 2>/dev/null || true
fi

# VoxPopuli et and Common Voice 22 et, built by #332's extra_sets.py
if ! [ -f "$WORK/shards/.extra_sets_built" ]; then
  "$PY" -m edacc_eval.extra_sets build --corpus "$WORK/corpus" --out "$WORK/shards" || exit 1
  touch "$WORK/shards/.extra_sets_built"
fi

# Models, fetched one engine at a time just before it runs, so with ET_DELETE_MODELS=1 only one is ever on disk.
fetch_model() {
  case $1 in
    taltech) fetch TalTech/estonian-speech-synthesis 7edbacc1 "$WORK/models/taltech-streaming-et" \
      sherpa-onnx/encoder.onnx sherpa-onnx/decoder.onnx sherpa-onnx/joiner.onnx sherpa-onnx/tokens.txt;;
  esac
}

(cd "$REPO/Packages/EngineEval" && swift build -c release) || { echo "swift build failed"; exit 1; }

rescore() {
  "$PY" -m zipformer_coreml.report --shards "$WORK/shards" --results "$WORK/results" \
    --out "$WORK/report/estonian-coreml-comparison.md" --json-out "$WORK/report/estonian-coreml.json" \
    --language et || echo "re-score failed"
}

failed=0
model_dir() { case $1 in taltech) echo taltech-streaming-et;; esac; }
shards_of() { "$PY" -c 'import json,sys; print(" ".join(json.load(open(sys.argv[1]))["shards"]))' "$WORK/shards/$1/index.json"; }

for e in $ENGINES; do  # engine by engine, so a model can be deleted once it has done every shard (ET_DELETE_MODELS=1)
  ok=1
  [ "$e" = parakeet ] || fetch_model "$e" || { failed=1; continue; }
  for set in $SETS; do
  for shard in $(shards_of "$set"); do
    dir="$WORK/shards/$set/$shard"
    tag="$set-$shard"
    echo "$(date '+%F %T') $e $set $shard"
    if [ "$e" = parakeet ]; then
      nice -n 15 "$BIN" run --shard-dir "$dir" --results "$WORK/results/$tag-ultra.jsonl" \
        --engines parakeet --status "$WORK/status-engine.json" || ok=0
    else
      nice -n 15 "$PY" -m edacc_eval.cli estonian-run --engine "$e" --shard-dir "$dir" \
        --results "$WORK/results/$tag-$e.jsonl" --models-dir "$WORK/models" --threads "$THREADS" \
        --status "$WORK/status-engine.json" || ok=0
    fi
  done
  done
  [ $ok = 1 ] || failed=1
  if [ $ok = 1 ] && [ "${ET_DELETE_MODELS:-0}" = 1 ] && [ "$e" != parakeet ]; then
    rm -rf "${WORK:?}/models/$(model_dir "$e")"
  fi
  rescore
done
rescore

if [ $failed = 0 ] && [ "${ET_DELETE_AUDIO:-0}" = 1 ]; then  # scored by every engine: keep manifests, drop the audio
  for set in $SETS; do rm -rf "${WORK:?}/shards/$set"/shard-*/audio; done
  rm -rf "${WORK:?}/corpus"
fi
echo "$(date '+%F %T') ESTONIAN-DRIVER-DONE (errors: $failed)"
exit $failed
