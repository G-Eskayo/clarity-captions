"""CTC fine-tunes (#453): a CTC model read from ONNX, its loss and greedy decode, tokens, FLEURS training data.

The Vietnamese fine-tune (#319) trains a transducer; Malay's best open base (Scicom Tiny-Malaysian-STT-CTC, a
zipformer2 with a CTC head, Apache-2.0) and Omnilingual (Africa, #421) are CTC models. Same approach: the ONNX
export is read as data by our interpreter (`onnx_torch`), every float weight is trained, and the weights are written
back into a copy of the graph, so the scorers take the fine-tune as they take the base. Bases published only in 8
bits are turned back into fp32 first (`vi_finetune.dequant`).

- `Vocab`: the model's `tokens.txt` alone (Scicom ships no sentencepiece model). A sentencepiece BPE vocabulary lists
  its merged pieces in merge order (single characters last), so a word ("▁" + word) is spelled by BPE again: merge
  the adjacent pair whose piece has the lowest id, until none is left. On 60 FLEURS clips this matches the pieces
  Scicom itself writes for 1,134 of 1,141 words; the fewest-pieces spelling matched 1,012.
- A character vocabulary (Omnilingual: no "▁" pieces, a " " token) is spelled letter by letter, lower-cased and
  without punctuation other than apostrophes, the way Omnilingual writes.
- Characters the vocabulary lacks: curly quotes become straight ones; other punctuation is dropped; a clip with a
  letter or digit the vocabulary can't spell is left out.
- Targets keep the case and punctuation of FLEURS' raw transcription, because the model writes cased, punctuated
  text; the scorer normalises both sides.
- `text_key`: a hash of a sentence with case, punctuation and spacing removed (64 bits of SHA-1, in decimal). Any training clip whose key is a test
  sentence's is dropped; `heldout-ms.json` holds only these hashes.
- FLEURS test is never read for training (`prepare_fleurs` refuses it).

Loss: torch's `ctc_loss` (cuDNN or native), per utterance summed over frames, averaged over the batch.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import tarfile
import unicodedata
from pathlib import Path

import numpy as np
import torch
import torch.nn.functional as F

from .onnx_torch import OnnxModule

HELDOUT_MS = Path(__file__).with_name("heldout-ms.json")
FLEURS_REV = "70bb2e8"
MAX_FRAMES = 3000  # 30 s, the longest clip the card says the model takes whole
WAVE_HOP = 320     # samples per Omnilingual output frame (its convolutional front end, 20 ms)


QUOTES = str.maketrans({"“": '"', "”": '"', "„": '"', "‘": "'", "’": "'", "–": "-", "—": "-"})


class Vocab:
    def __init__(self, tokens: str | Path):
        self.pieces: dict[int, str] = {}
        for line in Path(tokens).read_text(encoding="utf-8").splitlines():
            parts = line.rsplit(" ", 1)  # "<piece> <id>"; the piece may itself be a space (Omnilingual)
            if len(parts) == 2 and parts[1].isdigit():
                self.pieces[int(parts[1])] = parts[0]
        self.ids = {p: i for i, p in self.pieces.items()}
        self.blank = self.ids.get("<blk>", 0)
        self.chars = " " in self.ids and not any(p.startswith("▁") for p in self.ids)

    def _word(self, w: str) -> list[int] | None:
        """BPE by merge rank (w starts with "▁"). O(len(w)^2)."""
        parts = list(w)
        if any(p not in self.ids for p in parts):
            return None
        while len(parts) > 1:
            best = None
            for i in range(len(parts) - 1):
                k = self.ids.get(parts[i] + parts[i + 1])
                if k is not None and (best is None or k < best[0]):
                    best = (k, i)
            if best is None:
                break
            i = best[1]
            parts[i:i + 2] = [parts[i] + parts[i + 1]]
        return [self.ids[p] for p in parts]

    def clean(self, text: str) -> str:
        t = unicodedata.normalize("NFKC", text)
        t = t.translate(QUOTES)
        if self.chars:
            t = "".join(" " if unicodedata.category(c)[0] == "P" and c != "'" else c for c in t.lower())
        t = "".join(c if c in self.ids or c.isspace() or unicodedata.category(c)[0] in "LN" else " " for c in t)
        return re.sub(r"\s+", " ", t).strip()

    def encode(self, text: str) -> list[int] | None:
        """Token ids, or None when a letter or digit has no piece (or the text is empty)."""
        ids = []
        if self.chars:
            t = self.clean(text)
            if not any(c.isalnum() for c in t) or any(c not in self.ids for c in t):
                return None
            return [self.ids[c] for c in t]
        for w in self.clean(text).split():
            got = self._word("▁" + w)
            if got is None:
                return None
            ids += got
        return ids or None

    def decode(self, ids) -> str:
        t = "".join(self.pieces[int(i)] for i in ids)
        return re.sub(r" +", " ", t).strip() if self.chars else t.replace("▁", " ").strip()


def greedy(log_probs: torch.Tensor, lens: torch.Tensor) -> list[list[int]]:
    """Best path, repeats merged, blanks (id 0) dropped."""
    best = log_probs.argmax(-1).cpu()
    out = []
    for b in range(best.shape[0]):
        seq, prev = [], -1
        for k in best[b, : int(lens[b])].tolist():
            if k != prev and k != 0:
                seq.append(k)
            prev = k
        out.append(seq)
    return out


def ctc_loss(log_probs: torch.Tensor, lens: torch.Tensor, toks: list[list[int]], blank: int = 0) -> torch.Tensor:
    """Mean over the batch of each utterance's CTC loss (summed over its frames). An alignment that can't exist
    (more tokens than frames) counts 0, not inf."""
    dev = log_probs.device
    targets = torch.tensor([t for ts in toks for t in ts], dtype=torch.long, device=dev)
    tl = torch.tensor([len(t) for t in toks], dtype=torch.long, device=dev)
    losses = F.ctc_loss(log_probs.float().transpose(0, 1), targets, lens.to(dev).long(), tl, blank=blank,
                        reduction="none", zero_infinity=True)
    return losses.mean()


class CtcModel(torch.nn.Module):
    """One ONNX graph: (x (N, T, 80) fbank, x_lens) -> (log_probs (N, T', V), log_probs_len)."""

    def __init__(self, path: str | Path):
        super().__init__()
        self.module = OnnxModule(path)
        self.in_names = self.module.input_names
        self.out_names = self.module.output_names

    def forward(self, x, x_lens):
        out = self.module(**{self.in_names[0]: x, self.in_names[1]: x_lens.to(torch.int64)})
        return out[self.out_names[0]], out[self.out_names[1]]

    def loss(self, x, x_lens, toks, device) -> torch.Tensor:
        lp, lens = self(x.to(device), x_lens)
        return ctc_loss(lp, lens, toks)

    @torch.no_grad()
    def greedy(self, x, x_lens, device) -> list[list[int]]:
        lp, lens = self(x.to(device), x_lens)
        return greedy(lp, lens)

    def state(self) -> dict:
        return {n: w.detach().cpu().clone() for n, w in zip(self.module.names, self.module.weights)}

    def load(self, st: dict) -> None:
        with torch.no_grad():
            for n, w in zip(self.module.names, self.module.weights):
                w.copy_(st[n])


def normalise_wave(x: torch.Tensor) -> torch.Tensor:
    """Each clip to zero mean and unit variance (eps 1e-5), what sherpa-onnx does before Omnilingual."""
    m = x.mean(dim=-1, keepdim=True)
    v = x.var(dim=-1, unbiased=False, keepdim=True)
    return (x - m) / torch.sqrt(v + 1e-5)


class WaveCtcModel(CtcModel):
    """Omnilingual: (N, samples) waveform -> logits (N, frames, V), no lengths and no padding mask, so every clip
    runs alone (padding would change its output). `x` from `pad_batch` is (N, S, 1)."""

    def forward(self, wave, lens=None):
        out = self.module(**{self.in_names[0]: normalise_wave(wave)})
        lp = torch.log_softmax(out[self.out_names[0]].float(), dim=-1)
        return lp, torch.full((lp.shape[0],), lp.shape[1], dtype=torch.long)

    def _clips(self, x, x_lens, device):
        for b in range(x.shape[0]):
            yield x[b:b + 1, : int(x_lens[b]), 0].to(device)

    def loss(self, x, x_lens, toks, device) -> torch.Tensor:
        losses = []
        for wave, t in zip(self._clips(x, x_lens, device), toks):
            lp, lens = self(wave)
            losses.append(ctc_loss(lp, lens, [t]))
        return torch.stack(losses).mean()

    @torch.no_grad()
    def greedy(self, x, x_lens, device) -> list[list[int]]:
        out = []
        for wave in self._clips(x, x_lens, device):
            lp, lens = self(wave)
            out += greedy(lp, lens)
        return out


def plain(text: str) -> str:
    """Lower case, letters and digits only, single spaces: for matching sentences, not for scoring."""
    t = unicodedata.normalize("NFKC", text).lower()
    t = "".join(c if unicodedata.category(c)[0] in "LN" else " " for c in t)
    return re.sub(r"\s+", " ", t).strip()


def text_key(text: str) -> str:
    """The first 64 bits of sha1(plain(text)), in decimal: digits only, so no hash can spell a word a repo guard
    looks for (test_patent_watch flagged hex hashes holding its three-letter marker)."""
    return str(int(hashlib.sha1(plain(text).encode("utf-8")).hexdigest()[:16], 16))


def load_heldout(path: Path = HELDOUT_MS) -> set[str]:
    """Every hash list in a held-out file (heldout-ms.json: FLEURS ms test; heldout-lg.json: FLEURS lg and WAXAL
    lg test)."""
    d = json.loads(Path(path).read_text(encoding="utf-8"))
    return {h for v in d.values() if isinstance(v, list) for h in v}


def read_rows(tsv: Path) -> list[tuple[str, str, str]]:
    """FLEURS tsv -> [(file name, sentence id, raw transcription)]."""
    rows = []
    for line in Path(tsv).read_text(encoding="utf-8").splitlines():
        cols = line.split("\t")
        if len(cols) >= 7:
            rows.append((cols[1], cols[0], cols[2].strip()))
    return rows


def select_rows(rows, vocab: Vocab, heldout: set[str]):
    """Rows that may be trained on, and how many were dropped and why."""
    keep, why = [], {}
    for r in rows:
        if text_key(r[2]) in heldout:
            why["held_out"] = why.get("held_out", 0) + 1
        elif vocab.encode(r[2]) is None:
            why["unspellable"] = why.get("unspellable", 0) + 1
        else:
            keep.append(r)
    return keep, why


def prepare_fleurs(corpus: Path, vocab: Vocab | None, out: Path, splits=("train", "dev"), heldout=None,
                   source: str = "", limit: int | None = None, wave: bool = False) -> dict:
    """FLEURS train/dev -> `<split>.feats.npy` + `<split>.jsonl` (the #319 format, `vi_finetune.train.Split` reads
    it). Features are the scorer's fbank (`zipformer_coreml.decode.fbank`, what sherpa-onnx computes), or with
    `wave` the 16 kHz samples themselves as (samples, 1) for a waveform model (Omnilingual: 320 samples a frame)."""
    if "test" in splits:
        raise ValueError("FLEURS test is held out for scoring")
    from edacc_eval.fleurs import _to_16k_mono
    from zipformer_coreml.decode import fbank
    heldout = load_heldout() if heldout is None else heldout
    out.mkdir(parents=True, exist_ok=True)
    summary = {}
    for split in splits:
        rows, why = select_rows(read_rows(corpus / f"{split}.tsv"), vocab, heldout)
        if limit:
            rows = rows[:limit]
        by_name = {r[0]: r for r in rows}
        feats, index, offset = [], [], 0
        with tarfile.open(corpus / "audio" / f"{split}.tar.gz") as tar:
            for member in tar:
                name = Path(member.name).name
                if not member.isfile() or name not in by_name:
                    continue
                _, sid, raw = by_name[name]
                pcm = _to_16k_mono(tar.extractfile(member).read())
                f = (pcm[:, None] if wave else fbank(pcm)).astype(np.float16)
                per_frame, longest = (WAVE_HOP, MAX_FRAMES * 160) if wave else (4, MAX_FRAMES)
                ids = vocab.encode(raw)
                if len(f) > longest:
                    why["too_long"] = why.get("too_long", 0) + 1
                    continue
                if len(ids) > len(f) // per_frame - 1:  # CTC needs a frame per token (plus room for repeats)
                    why["too_many_tokens"] = why.get("too_many_tokens", 0) + 1
                    continue
                feats.append(f)
                index.append({"clip": Path(name).stem, "sentence": sid, "offset": offset, "frames": len(f),
                              "text": vocab.clean(raw), "tokens": ids})
                offset += len(f)
        np.save(out / f"{split}.feats.npy", np.concatenate(feats) if feats else np.zeros((0, 80), np.float16))
        with open(out / f"{split}.jsonl", "w", encoding="utf-8") as fh:
            for r in index:
                fh.write(json.dumps(r, ensure_ascii=False) + "\n")
        summary[split] = {"clips": len(index), "hours": round(offset / (16000 if wave else 100) / 3600, 3),
                          "dropped": why}
    (out / "SOURCES").write_text(source + "\n" + json.dumps(summary) + "\n", encoding="utf-8")
    return summary


def split_dev(rows: list[dict], every: int = 20) -> tuple[list[int], list[int]]:
    """Indices for training and for choosing the epoch: one sentence in `every` (by a hash of its FLEURS sentence
    id, so all its speakers go the same way) is kept out of training."""
    tr, dv = [], []
    for i, r in enumerate(rows):
        h = int(hashlib.sha1(str(r["sentence"]).encode()).hexdigest(), 16)
        (dv if h % every == 0 else tr).append(i)
    return tr, dv


def build_heldout(test_tsv: Path, out: Path, source: str) -> int:
    keys = sorted({text_key(r[2]) for r in read_rows(test_tsv)})
    out.write_text(json.dumps({"source": source, "method": "int(sha1(plain(raw transcription))[:16], 16), vi_finetune.ctc.text_key",
                               "fleurs_ms_test": keys}, indent=0) + "\n", encoding="utf-8")
    return len(keys)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    h = sub.add_parser("heldout", help="hash a FLEURS test.tsv's sentences")
    h.add_argument("--test-tsv", type=Path, required=True)
    h.add_argument("--out", type=Path, default=HELDOUT_MS)
    h.add_argument("--source", default=f"google/fleurs@{FLEURS_REV} data/ms_my/test.tsv")
    a = ap.parse_args(argv)
    if a.cmd == "heldout":
        print(build_heldout(a.test_tsv, a.out, a.source))


if __name__ == "__main__":
    main()
