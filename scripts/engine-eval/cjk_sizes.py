"""#385: on-disk size of the files each run loads (int8 where shipped), with the licence and FLEURS-in-training notes.
    python -I cjk_sizes.py <command printing the cjk-driver model table> <out models.json>"""
import json, subprocess, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from edacc_eval.cjk import pick
STEMS = {"sense-voice": ["model"], "paraformer": ["model"], "zipformer-ctc": ["model"], "fire-red-ctc": ["model"],
         "nemo-ctc": ["model"], "dolphin": ["model"], "omnilingual": ["model"],
         "transducer": ["encoder", "decoder", "joiner"], "nemo-transducer": ["encoder", "decoder", "joiner"],
         "streaming-transducer": ["encoder", "decoder", "joiner"], "nemotron": ["encoder", "decoder", "joiner"],
         "cohere": ["cohere-encoder", "cohere-decoder"], "qwen3-asr": ["conv_frontend", "encoder", "decoder"],
         "whisper": None}
INFO = {  # licence verdict (docs/perf/cjk-vs-apple.md), FLEURS in training per the model card / paper
 "sensevoice-2024": ("FunASR Model Licence 1.1 (owner decision)", "not disclosed"),
 "funasr-nano-ctc": ("Apache-2.0", "not disclosed"), "qwen3-asr-0.6b": ("Apache-2.0", "not disclosed"),
 "cohere-nano": ("Apache-2.0", "not disclosed"), "whisper-turbo": ("MIT", "not disclosed"), "whisper-small": ("MIT", "not disclosed"),
 "paraformer-trilingual": ("Apache-2.0", "not disclosed"), "pengcheng-streaming": ("Apache-2.0", "not disclosed"),
 "reazonspeech-k2-v2": ("Apache-2.0; data Art. 30-4 (owner decision)", "no"), "parakeet-ja-ctc": ("CC BY 4.0; data Art. 30-4", "no"),
 "haas-ja": ("Apache-2.0; data Art. 30-4", "no (card)"), "zipformer-ko": ("Apache-2.0; KsponSpeech terms (owner decision)", "no"),
 "x-asr-zh": ("Apache-2.0", "not disclosed"), "firered2-ctc": ("Apache-2.0; thanks NC WenetSpeech-Yue (owner decision)", "not disclosed"),
 "zipformer-ctc-small-zh": ("Apache-2.0; provenance unknown (owner decision)", "unknown"),
 "dolphin-small": ("Apache-2.0", "no (paper)"), "dolphin-base": ("Apache-2.0", "no (paper)"),
 "omnilingual-v2": ("Apache-2.0", "yes (v1 paper)"), "nemotron-3.5": ("OpenMDW-1.1", "yes (card)")}
out = {}
for line in subprocess.run([sys.argv[1]], capture_output=True, text=True).stdout.split("\n"):
    if not line.strip(): continue
    name, kind, d, _ = line.split()
    d = Path(d)
    if STEMS[kind] is None:
        files = [p for p in d.iterdir() if p.suffix == ".onnx" and (".int8." in p.name or not any(".int8." in q.name for q in d.iterdir()))]
    else:
        files = [Path(pick(d, s)) for s in STEMS[kind]]
    if kind == "qwen3-asr": files.append(d / "tokenizer")
    size = sum((f.stat().st_size if f.is_file() else sum(x.stat().st_size for x in f.rglob("*") if x.is_file())) for f in files)
    lic, fl = INFO[name]
    out[name] = {"size_mb": size / 1e6, "licence": lic, "fleurs_trained": fl, "files": [f.name for f in files]}
json.dump(out, open(sys.argv[2], "w"), indent=1, ensure_ascii=False)
for k, v in out.items(): print(f"{k:24s} {v['size_mb']:7.0f} MB  {v['files']}")
