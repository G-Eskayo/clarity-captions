"""Training data for the VietASR fine-tune (#319): FLEURS vi_vn train and dev, as fbank features plus token ids.

    python -m vi_finetune.data --corpus <dir with train.tsv, audio/train.tar.gz, ...> --bpe <bpe.model> --out <dir>

Writes, per split, `<split>.feats.npy` (all clips' 80-bin fbank stacked, float16), `<split>.jsonl` (clip id, sentence
id, frame offset and count, text, token ids) and a `SOURCES` file. Features are the scorer's own front end
(`zipformer_coreml.decode.fbank`), so training sees what the Core ML builds see. Targets are the raw transcription
through the scorer's Vietnamese normaliser (numbers read out as words, punctuation dropped), upper-cased like
VietASR's vocabulary. FLEURS test is never read here: it stays held out for scoring. O(audio) time; disk
16 KB per second of audio.
"""
from __future__ import annotations

import argparse
import json
import tarfile
from pathlib import Path

import numpy as np

SPLITS = ("train", "dev")
SOURCE = "google/fleurs@70bb2e8 data/vi_vn (CC BY 4.0)"


def target_text(raw: str) -> str:
    from edacc_eval.normalize import normalize
    return normalize(raw, "vi").upper()


def read_rows(tsv: Path) -> dict[str, tuple[str, str]]:
    """file name -> (sentence id, raw transcription)."""
    rows = {}
    for line in tsv.read_text(encoding="utf-8").splitlines():
        cols = line.split("\t")
        if len(cols) >= 7:
            rows[cols[1]] = (cols[0], cols[2])
    return rows


def prepare(corpus: Path, bpe: Path, out: Path, splits=SPLITS) -> dict:
    import sentencepiece as spm
    from edacc_eval.fleurs import _to_16k_mono
    from zipformer_coreml.decode import fbank
    if "test" in splits:
        raise ValueError("FLEURS test is held out for scoring")
    sp = spm.SentencePieceProcessor(model_file=str(bpe))
    out.mkdir(parents=True, exist_ok=True)
    summary = {}
    for split in splits:
        rows = read_rows(corpus / f"{split}.tsv")
        feats, index, offset, skipped = [], [], 0, 0
        with tarfile.open(corpus / "audio" / f"{split}.tar.gz") as tar:
            for member in tar:
                name = Path(member.name).name
                if not member.isfile() or name not in rows:
                    continue
                sid, raw = rows[name]
                text = target_text(raw)
                ids = sp.encode(text, out_type=int)
                if not ids:
                    skipped += 1
                    continue
                f = fbank(_to_16k_mono(tar.extractfile(member).read())).astype(np.float16)
                feats.append(f)
                index.append({"clip": Path(name).stem, "sentence": sid, "offset": offset, "frames": len(f),
                              "text": text, "tokens": ids})
                offset += len(f)
        np.save(out / f"{split}.feats.npy", np.concatenate(feats))
        with open(out / f"{split}.jsonl", "w", encoding="utf-8") as fh:
            for r in index:
                fh.write(json.dumps(r, ensure_ascii=False) + "\n")
        summary[split] = {"clips": len(index), "hours": round(offset / 100 / 3600, 3), "skipped": skipped}
    (out / "SOURCES").write_text(SOURCE + "\n" + json.dumps(summary) + "\n", encoding="utf-8")
    return summary


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--corpus", type=Path, required=True)
    ap.add_argument("--bpe", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    a = ap.parse_args(argv)
    print(json.dumps(prepare(a.corpus, a.bpe, a.out), indent=2))


if __name__ == "__main__":
    main()
