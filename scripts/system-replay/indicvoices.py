"""Hindi on IndicVoices (#428): the second test set after FLEURS, scored by the same rules as `languages.py score-hi`.

IndicVoices (ai4bharat/IndicVoices, gated: accept its terms on Hugging Face) is spontaneous and read Hindi from
rural and urban speakers in four states: conversation, extempore and read speech, unlike FLEURS's read Wikipedia
sentences. Its audio and transcripts may not be republished: this script writes them only under --out, and the
repo keeps aggregate scores only.

  python -I indicvoices.py shard --parquet hindi/valid-00000-of-00001.parquet --out SHARD --n 400 --seed 428
  (then languages.py pick --shard SHARD --n 100000 --out REPLAY, system-replay, engine-eval and shard.py as for FLEURS)
  python -I indicvoices.py score --picked REPLAY --ours REPLAY/sessions-pal4 --apple apple.jsonl \
      --whole-file pal4.jsonl --whole-file int8.jsonl --out hindi-indicvoices.json

Reference: the dataset's `text` (its sanitised, normalised transcript: tags like <unintelligible> are dropped by
`normalize_wave4`, as every other <...> marker). Bootstrap unit: the speaker (`group`), since one speaker's clips are
cut from one recording. References with a digit are left out, as for FLEURS (none in the valid split).
"""
from __future__ import annotations

import argparse
import io
import json
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "engine-eval"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from edacc_eval.europe import has_digit  # noqa: E402
from edacc_eval.wave4 import normalize_wave4  # noqa: E402

KEEP = ("speaker_id", "scenario", "gender", "age_group", "area", "state")


def clip_id(path: str) -> str:
    """"iv-hi-5348024557936554_chunk_1" from "5348024557936554_chunk_1.flac"."""
    return "iv-hi-" + Path(path).stem


def sample(rows: list[dict], n: int, seed: int) -> list[dict]:
    """A fixed random sample of the scorable rows (a reference with words left after normalisation, no digit),
    in the file's order so the same file and seed always give the same clips."""
    ok = [r for r in rows if not has_digit(r["text"]) and normalize_wave4(r["text"], "hi")]
    if n >= len(ok):
        return ok
    picked = set(random.Random(seed).sample(range(len(ok)), n))
    return [r for i, r in enumerate(ok) if i in picked]


def manifest_row(r: dict, file: str, seconds: float) -> dict:
    """engine-eval's manifest format (the FLEURS shards'), plus IndicVoices' speaker fields."""
    return {"clip_id": clip_id(r["path"]), "file": file, "split": "valid", "speaker": r["speaker_id"],
            "accent": r["state"], "language": "hi", "locale": ["hi-IN"],
            "group": r["speaker_id"], "reference": r["text"], "audio_seconds": round(seconds, 2),
            **{k: r[k] for k in KEEP}}


def build_shard(parquet: Path, out: Path, n: int, seed: int) -> dict:
    import pyarrow.parquet as pq
    import soundfile as sf
    meta_cols = ["text", "duration", *KEEP]
    table = pq.read_table(parquet, columns=meta_cols)
    rows = table.to_pylist()
    paths = pq.read_table(parquet, columns=["audio_filepath"]).column("audio_filepath").combine_chunks().field("path")
    for r, p in zip(rows, paths.to_pylist()):
        r["path"] = p
    ids = [clip_id(r["path"]) for r in rows]
    if len(set(ids)) != len(ids):
        raise ValueError("clip ids are not unique")
    chosen = sample(rows, n, seed)
    want = {r["path"] for r in chosen}
    (out / "audio").mkdir(parents=True, exist_ok=True)
    manifest = {}
    f = pq.ParquetFile(parquet)
    for batch in f.iter_batches(batch_size=64, columns=["audio_filepath"]):
        for a in batch.column("audio_filepath").to_pylist():
            if a["path"] not in want:
                continue
            audio, sr = sf.read(io.BytesIO(a["bytes"]), dtype="int16", always_2d=True)
            if sr != 16_000:
                raise ValueError(f"{a['path']}: {sr} Hz, expected 16 kHz")
            name = f"audio/{clip_id(a['path'])}.wav"
            sf.write(out / name, audio.mean(axis=1).astype("int16") if audio.shape[1] > 1 else audio[:, 0],
                     16_000, subtype="PCM_16")
            manifest[a["path"]] = len(audio) / 16_000
    rows_out = [manifest_row(r, f"audio/{clip_id(r['path'])}.wav", manifest[r["path"]]) for r in chosen]
    (out / "manifest.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows_out),
                                        encoding="utf-8")
    info = {"dataset": "ai4bharat/IndicVoices", "file": parquet.name, "rows_in_file": len(rows),
            "scorable": len([r for r in rows if not has_digit(r["text"]) and normalize_wave4(r["text"], "hi")]),
            "clips": len(rows_out), "seed": seed, "speakers": len({r["group"] for r in rows_out}),
            "audio_hours": round(sum(r["audio_seconds"] for r in rows_out) / 3600, 3),
            "scenarios": {s: sum(r["scenario"] == s for r in rows_out) for s in sorted({r["scenario"] for r in rows_out})},
            "selection": "random.Random(seed).sample of digit-free rows with words after normalize_wave4"}
    (out / "index.json").write_text(json.dumps(info, indent=1) + "\n")
    return info


def score(picked: list[dict], ours: dict[str, dict], apple_rows: list[dict], whole_rows: list[dict],
          seed: int = 428) -> dict:
    """`languages.score_hindi` on the whole sample, then on each scenario (conversation, extempore, read)."""
    from languages import score_hindi
    out = {"dataset": "ai4bharat/IndicVoices hindi valid", "speakers": len({r["group"] for r in picked}),
           "audio_hours": round(sum(r["audio_seconds"] for r in picked) / 3600, 3), "bootstrap_unit": "speaker",
           "all": score_hindi(picked, ours, apple_rows, whole_rows, seed=seed), "by_scenario": {}}
    for s in sorted({r["scenario"] for r in picked}):
        sub = [r for r in picked if r["scenario"] == s]
        res = score_hindi(sub, ours, apple_rows, whole_rows, seed=seed)
        res["speakers"] = len({r["group"] for r in sub})
        out["by_scenario"][s] = res
    return out


def _rows(path: Path) -> list[dict]:
    return [json.loads(l) for l in path.read_text(encoding="utf-8").splitlines() if l.strip()]


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("shard")
    s.add_argument("--parquet", type=Path, required=True)
    s.add_argument("--out", type=Path, required=True)
    s.add_argument("--n", type=int, default=400)
    s.add_argument("--seed", type=int, default=428)
    c = sub.add_parser("score")
    c.add_argument("--picked", type=Path, required=True)
    c.add_argument("--ours", type=Path, required=True)
    c.add_argument("--apple", type=Path, required=True)
    c.add_argument("--whole-file", type=Path, action="append", default=[])
    c.add_argument("--out", type=Path, required=True)
    a = ap.parse_args(argv)
    if a.cmd == "shard":
        print(json.dumps(build_shard(a.parquet, a.out, a.n, a.seed)))
        return 0
    picked = _rows(a.picked / "picked.jsonl")
    ours = {f.stem: json.loads(f.read_text()) for f in a.ours.glob("*.json")}
    res = score(picked, ours, _rows(a.apple), [r for p in a.whole_file for r in _rows(p)])
    a.out.write_text(json.dumps(res, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({k: {m: res["all"][k][m] for m in ("wer", "wer_ci")} for k in ("ours_live", "apple")}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
