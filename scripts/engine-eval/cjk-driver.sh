#!/bin/bash
# #385: Japanese, Korean, Mandarin, Cantonese. Apple's SpeechTranscriber (engine-eval --engines apple) and every open
# model whose licence was recorded first (docs/perf/cjk-vs-apple.md) over the same FLEURS clips, then the report.
# One model in memory at a time, files only, resumable (each engine skips clips already in its result file).
#   EVAL_REPO=<worktree> [CJK_STAGES="shards apple models report"] [CJK_ONLY="name ..."] scripts/engine-eval/cjk-driver.sh
# FLEURS: google/fleurs @ 70bb2e8, data/<config>/{test.tsv,audio/test.tar.gz} in $CJK_DATA/corpus/<config>/.
# Models: sherpa-onnx `asr-models` release assets, each in its own folder (the table below names them).
set -uo pipefail
REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions worktree}"
DATA="${CJK_DATA:-/Volumes/MARVIN-Cold/cache/seal-engines/cjk385}"
STAGES="${CJK_STAGES:-shards apple models report}"
ONLY="${CJK_ONLY:-}"
BIN="${CJK_ENGINE_EVAL:?CJK_ENGINE_EVAL: engine-eval built from this worktree (frees Speech locale reservations)}"
PY="${CJK_PY:-$DATA/venv/bin/python}"   # numpy scipy soundfile num2words sherpa-onnx==1.13.8 opencc==1.4.2
# haas-ja needs sherpa-onnx 2.0.4 (its Kimi-Delta-Attention decoder): CJK_ONLY=haas-ja CJK_PY=<venv with 2.0.4>.
# Cohere Transcribe 2.0 nano fails in both 1.13.8 and 2.0.4 (decoder cache shape), so it is not in the table.
M="$DATA/models"; W="${CJK_WAVE4_MODELS:-/Volumes/MARVIN-Cold/cache/seal-engines/wave4/models}"
ev() { "$PY" -I -c "import sys; sys.path.insert(0, '$REPO/scripts/engine-eval'); from edacc_eval.cli import main; sys.exit(main(sys.argv[1:]))" "$@"; }
wanted() { case " $STAGES " in *" $1 "*) return 0;; esac; return 1; }
d() { echo "$M/dl-$1/$1"; }
models() { cat <<T
sensevoice-2024 sense-voice $(d sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17) ja,ko,zh,yue
funasr-nano-ctc sense-voice $(d sherpa-onnx-sense-voice-funasr-nano-int8-2025-12-17) ja,zh,yue
qwen3-asr-0.6b qwen3-asr $(d sherpa-onnx-qwen3-asr-0.6B-int8-2026-03-25) ja,ko,zh,yue
whisper-turbo whisper $(d sherpa-onnx-whisper-turbo) ja,ko,zh,yue
whisper-small whisper $(d sherpa-onnx-whisper-small) ja,ko,zh
paraformer-trilingual paraformer $(d sherpa-onnx-paraformer-trilingual-zh-cantonese-en) zh,yue
pengcheng-streaming streaming-transducer $(d sherpa-onnx-streaming-zipformer-ar_en_id_ja_ru_th_vi_zh-2025-02-10) ja,zh
reazonspeech-k2-v2 transducer $(d sherpa-onnx-zipformer-ja-reazonspeech-2024-08-01) ja
parakeet-ja-ctc nemo-ctc $(d sherpa-onnx-nemo-parakeet-tdt_ctc-0.6b-ja-35000-int8) ja
haas-ja nemo-transducer $(d sherpa-onnx-nemo-haas-ja-v1.0-int8) ja
zipformer-ko transducer $(d sherpa-onnx-zipformer-korean-2024-06-24) ko
x-asr-zh transducer $(d sherpa-onnx-x-asr-zipformer-transducer-zh-en-int8-2026-06-03) zh
firered2-ctc fire-red-ctc $(d sherpa-onnx-fire-red-asr2-ctc-zh_en-int8-2026-02-25) zh,yue
zipformer-ctc-small-zh zipformer-ctc $(d sherpa-onnx-zipformer-ctc-small-zh-int8-2025-07-16) zh
dolphin-small dolphin $W/sherpa-onnx-dolphin-small-ctc-multi-lang-int8-2025-04-02 ja,ko,zh,yue
dolphin-base dolphin $W/sherpa-onnx-dolphin-base-ctc-multi-lang-int8-2025-04-02 ja,ko,zh,yue
omnilingual-v2 omnilingual $W/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-v2-int8-2026-02-05 ja,ko,zh,yue
nemotron-3.5 nemotron $W/sherpa-onnx-nemotron-3.5-asr-streaming-0.6b-560ms-int8-2026-06-11 ja,ko,zh
T
}
mkdir -p "$DATA/results" "$DATA/report" "$DATA/logs"
failed=0
wanted shards && { ev fleurs-shards --corpus "$DATA/corpus" --out "$DATA/shards" --languages ja,ko,zh,yue --max-clips 300 >/dev/null || failed=1; }
if wanted apple; then
  for pair in ja:ja-JP ko:ko-KR zh:zh-CN yue:yue-CN yue:zh-HK; do
    lang=${pair%%:*}; loc=${pair#*:}
    "$BIN" run --shard-dir "$DATA/shards/$lang/shard-001" --results "$DATA/results/$lang-apple.jsonl" --engines apple \
      --locale "$loc" --models-dir "$DATA/apple-models" --status "$DATA/logs/status-apple.json" || failed=1
  done
fi
if wanted models; then
  while read -r name kind dir langs; do
    [ -n "$ONLY" ] && case " $ONLY " in *" $name "*) ;; *) continue;; esac
    for lang in ${langs//,/ }; do
      echo "$(date '+%F %T') $name $lang"
      ev cjk-run --kind "$kind" --model-dir "$dir" --lang "$lang" --model-name "$name" --threads 4 \
        --shard-dir "$DATA/shards/$lang/shard-001" --results "$DATA/results/$lang-$name.jsonl" >/dev/null || failed=1
    done
  done < <(models)
fi
wanted report && { ev report-cjk --shards "$DATA/shards" --results "$DATA/results" --out "$DATA/report/cjk-fleurs-results.md" \
  --json-out "$DATA/report/cjk-fleurs-results.json" --models-json "$DATA/report/models.json" || failed=1; }
echo "$(date '+%F %T') CJK-DRIVER-DONE (errors: $failed)"
exit $failed
