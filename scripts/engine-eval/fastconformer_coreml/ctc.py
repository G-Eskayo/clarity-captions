"""Greedy CTC decoding for NeMo SentencePiece vocabularies (#320): `vocab.txt` is `<token> <id>` per line, `▁` marks
a word start, `<blk>` is the blank. O(T) time."""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import numpy as np


@dataclass
class Vocab:
    tokens: list[str]
    blank: int

    @classmethod
    def load(cls, path: Path | str) -> "Vocab":
        pairs = []
        for line in Path(path).read_text(encoding="utf-8").splitlines():
            if line.strip():
                tok, idx = line.rsplit(" ", 1)
                pairs.append((int(idx), tok))
        tokens = [t for _, t in sorted(pairs)]
        if [i for i, _ in sorted(pairs)] != list(range(len(tokens))):
            raise ValueError(f"{path}: ids are not 0..{len(tokens) - 1}")
        return cls(tokens, tokens.index("<blk>") if "<blk>" in tokens else len(tokens))


def greedy(logprobs: np.ndarray, vocab: Vocab, length: int | None = None) -> str:
    """Text of the best path over the first `length` frames of (T, V) log-probabilities."""
    ids = np.asarray(logprobs)[: length if length is not None else len(logprobs)].argmax(axis=-1)
    out, prev = [], None
    for i in ids.tolist():
        if i != prev and i != vocab.blank:
            out.append(vocab.tokens[i])
        prev = i
    return "".join(out).replace("▁", " ").strip()
