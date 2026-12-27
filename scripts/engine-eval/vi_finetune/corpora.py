"""More Vietnamese training data for the second VietASR fine-tune (#319, round 2 on Kaggle's GPU).

Round 1 trained on FLEURS vi train only and gained under a third as much on VIVOS as on FLEURS, so round 2 adds
speech that isn't FLEURS and that a commercial app may train on:

- **FPT Open Speech Dataset (FOSD)**, FPT Corporation 2018, about 30 h of read Vietnamese (25,917 clips). Licence:
  the FPT Public License (use "for any purpose, even commercially", keep the copyright and permission notice and say
  what was changed) and CC BY 4.0 on its Mendeley Data record (DOI 10.17632/k9sxg2twv4.4). Read here from the
  unofficial Hugging Face mirror `doof-ferb/fpt_fosd` at a pinned revision (parquet, mp3 inside).

Neither test set is ever trained on. FLEURS test sentences can't reach training through FLEURS (only its train and
dev splits are read, as in round 1), and any clip of another corpus whose normalised text equals a FLEURS test or
VIVOS test sentence is dropped. The held-out list (`heldout-vi.json`) holds only truncated SHA-1 hashes of the
normalised sentences, never their text.

    python -m vi_finetune.corpora fosd --parquet <file> [<file> ...] --bpe <bpe.model> --out <dir>
    python -m vi_finetune.corpora merge --src <dir> [<dir> ...] --out <dir>

Output per split is the round-1 format (`vi_finetune.data`): `<split>.feats.npy` (80-bin fbank, float16) and
`<split>.jsonl` (clip, sentence, offset, frames, text, tokens), plus `corpus` on every row so dev can be scored per
corpus. O(audio) time; 16 KB of disk per second of audio.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
from pathlib import Path

import numpy as np

FOSD_SOURCE = ("doof-ferb/fpt_fosd@e6ff950456eeaef7a257e79bf7f4597bb39c264c (mirror of FPT Open Speech Dataset, "
               "Mendeley Data DOI 10.17632/k9sxg2twv4.4; FPT Public License / CC BY 4.0)")
HELDOUT = Path(__file__).with_name("heldout-vi.json")
DEV_EVERY = 25          # one FOSD clip in 25 (by a hash of its file name) is dev, for choosing the epoch
MAX_FRAMES = 3000       # 30 s: the offline encoder window the builds are converted with
SUBSAMPLE = 4           # fbank frames (100 Hz) per encoder frame (25 Hz)


def text_key(text: str) -> str:
    """Hash of the scorer's normalised text: equal sentences, whatever their punctuation or case, share a key. The
    first 64 bits of the SHA-1, in decimal: digits only, so no hash can spell a marker test_patent_watch looks for
    (hex hashes did)."""
    from edacc_eval.normalize import normalize
    return str(int(hashlib.sha1(normalize(text, "vi").encode("utf-8")).hexdigest()[:16], 16))


def load_heldout(path: Path = HELDOUT) -> set[str]:
    d = json.loads(path.read_text(encoding="utf-8"))
    return set(d["fleurs_test"]) | set(d["vivos_test"])


def is_dev(name: str) -> bool:
    return int(hashlib.sha1(name.encode("utf-8")).hexdigest(), 16) % DEV_EVERY == 0


def decode_audio(data: bytes) -> np.ndarray:
    """Any container libsndfile reads (FOSD is mp3) -> 16 kHz mono float32 in [-1, 1]; torchaudio if libsndfile
    has no mp3."""
    from math import gcd

    from scipy.signal import resample_poly
    try:
        import soundfile as sf
        samples, sr = sf.read(io.BytesIO(data), dtype="float32", always_2d=True)
        mono = samples.mean(axis=1)
    except Exception:  # noqa: BLE001  (old libsndfile: no mp3)
        import torchaudio
        wav, sr = torchaudio.load(io.BytesIO(data))
        mono = wav.mean(0).numpy().astype(np.float32)
    if sr != 16000:
        g = gcd(sr, 16000)
        mono = resample_poly(mono, 16000 // g, sr // g).astype(np.float32)
    return np.clip(mono, -1.0, 1.0)


def keep(frames: int, tokens: list[int], key: str, heldout: set[str]) -> str | None:
    """Why a clip is left out, or None to keep it."""
    if not tokens:
        return "empty text"
    if key in heldout:
        return "a held-out test sentence"
    if frames > MAX_FRAMES:
        return "longer than 30 s"
    if len(tokens) > frames // SUBSAMPLE:
        return "more tokens than encoder frames"
    return None


def iter_parquet(paths: list[Path]):
    """(file name, audio bytes, transcription) for every row, files in the order given."""
    import pyarrow.parquet as pq
    for p in paths:
        pf = pq.ParquetFile(p)
        for rg in range(pf.num_row_groups):
            for row in pf.read_row_group(rg).to_pylist():
                yield row["audio"]["path"], row["audio"]["bytes"], row["transcription"]


def prepare_fosd(rows, bpe: Path, out: Path, heldout: set[str] | None = None, limit: int | None = None) -> dict:
    """rows: (file name, audio bytes, transcription), e.g. `iter_parquet(files)`."""
    import sentencepiece as spm

    from zipformer_coreml.decode import fbank

    from .data import target_text
    heldout = load_heldout() if heldout is None else heldout
    sp = spm.SentencePieceProcessor(model_file=str(bpe))
    out.mkdir(parents=True, exist_ok=True)
    splits = {"train": ([], [], 0), "dev": ([], [], 0)}
    dropped: dict[str, int] = {}
    for n, (name, data, raw) in enumerate(rows):
        if limit is not None and n >= limit:
            break
        text = target_text(raw or "")
        ids = sp.encode(text, out_type=int) if text else []
        try:
            f = fbank(decode_audio(data)).astype(np.float16)
        except Exception:  # noqa: BLE001  (an unreadable clip is dropped and counted, never fatal)
            dropped["unreadable audio"] = dropped.get("unreadable audio", 0) + 1
            continue
        why = keep(len(f), ids, text_key(raw or ""), heldout)
        if why:
            dropped[why] = dropped.get(why, 0) + 1
            continue
        split = "dev" if is_dev(name) else "train"
        feats, rows, offset = splits[split]
        feats.append(f)
        rows.append({"clip": Path(name).stem, "sentence": Path(name).stem, "offset": offset, "frames": len(f),
                     "text": text, "tokens": ids, "corpus": "fosd"})
        splits[split] = (feats, rows, offset + len(f))
    summary = {"dropped": dropped}
    for split, (feats, rows, offset) in splits.items():
        _write(out, split, feats, rows)
        summary[split] = {"clips": len(rows), "hours": round(offset / 100 / 3600, 3)}
    (out / "SOURCES").write_text(FOSD_SOURCE + "\n" + json.dumps(summary) + "\n", encoding="utf-8")
    return summary


def _write(out: Path, split: str, feats: list[np.ndarray], rows: list[dict]) -> None:
    arr = np.concatenate(feats) if feats else np.zeros((0, 80), np.float16)
    np.save(out / f"{split}.feats.npy", arr)
    with open(out / f"{split}.jsonl", "w", encoding="utf-8") as fh:
        for r in rows:
            fh.write(json.dumps(r, ensure_ascii=False) + "\n")


def merge(srcs: list[Path], out: Path, names: list[str] | None = None) -> dict:
    """Stack several prepared folders into one, per split, offsets rebased. Rows without a `corpus` get the
    folder's name (FLEURS from `vi_finetune.data` has none). Clip ids are prefixed so two corpora never collide."""
    out.mkdir(parents=True, exist_ok=True)
    names = names or [s.name for s in srcs]
    summary = {}
    for split in ("train", "dev"):
        feats, rows, offset = [], [], 0
        for src, name in zip(srcs, names):
            if not (src / f"{split}.jsonl").exists():
                continue
            f = np.load(src / f"{split}.feats.npy", mmap_mode="r")
            for line in open(src / f"{split}.jsonl", encoding="utf-8"):
                r = json.loads(line)
                r["corpus"] = r.get("corpus") or name
                r["clip"] = f"{r['corpus']}:{r['clip']}"
                feats.append(np.asarray(f[r["offset"]:r["offset"] + r["frames"]]))
                r["offset"] = offset
                offset += r["frames"]
                rows.append(r)
        _write(out, split, feats, rows)
        per = {}
        for r in rows:
            per.setdefault(r["corpus"], [0, 0])
            per[r["corpus"]][0] += 1
            per[r["corpus"]][1] += r["frames"]
        summary[split] = {c: {"clips": n, "hours": round(fr / 360000, 3)} for c, (n, fr) in per.items()}
    sources = [(s / "SOURCES").read_text(encoding="utf-8").strip() for s in srcs if (s / "SOURCES").exists()]
    (out / "SOURCES").write_text("\n".join(sources) + "\n" + json.dumps(summary) + "\n", encoding="utf-8")
    return summary


def build_heldout(fleurs_test_tsv: Path, vivos_prompts: Path, out: Path = HELDOUT) -> dict:
    """The held-out list from the two test sets' transcripts (run once on the Mini, where they are)."""
    from .data import read_rows
    fleurs = sorted({text_key(raw) for _, raw in read_rows(fleurs_test_tsv).values()})
    vivos = sorted({text_key(line.split(" ", 1)[1]) for line in vivos_prompts.read_text(encoding="utf-8").splitlines()
                    if " " in line})
    d = {"about": "first 64 bits of SHA-1 of edacc_eval.normalize(text, 'vi'), in decimal, for every FLEURS vi_vn "
                  "test and VIVOS test sentence; training data matching one is dropped (#319)",
         "fleurs_test": fleurs, "vivos_test": vivos}
    out.write_text(json.dumps(d, indent=0) + "\n", encoding="utf-8")
    return {"fleurs_test": len(fleurs), "vivos_test": len(vivos)}


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    f = sub.add_parser("fosd")
    f.add_argument("--parquet", type=Path, nargs="+", required=True)
    f.add_argument("--bpe", type=Path, required=True)
    f.add_argument("--out", type=Path, required=True)
    f.add_argument("--limit", type=int)
    m = sub.add_parser("merge")
    m.add_argument("--src", type=Path, nargs="+", required=True)
    m.add_argument("--out", type=Path, required=True)
    h = sub.add_parser("heldout")
    h.add_argument("--fleurs-test", type=Path, required=True)
    h.add_argument("--vivos-prompts", type=Path, required=True)
    a = ap.parse_args(argv)
    if a.cmd == "fosd":
        print(json.dumps(prepare_fosd(iter_parquet(a.parquet), a.bpe, a.out, limit=a.limit), indent=2))
    elif a.cmd == "merge":
        print(json.dumps(merge(a.src, a.out), indent=2))
    else:
        print(json.dumps(build_heldout(a.fleurs_test, a.vivos_prompts)))


if __name__ == "__main__":
    main()
