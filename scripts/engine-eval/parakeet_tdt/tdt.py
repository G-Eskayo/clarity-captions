"""Greedy TDT decoding for NeMo Parakeet TDT exports (#331): token-and-duration transducer, as NeMo's
`GreedyTDTInfer` does it, written here so no NeMo code runs. The joint is any callable
`(encoder frame (D,), last token, state) -> (logits over tokens + blank + durations, new state)`; the ONNX decoder_joint
and a Core ML one both fit.

Rules: start with blank as the previous token; at each frame take the best token and the best duration; a real token is
kept and becomes the previous token (and the decoder state moves on), a blank leaves both; advance by the duration,
or by one frame when it is a blank with duration 0 or the frame has given `max_symbols` tokens. O(frames + tokens)
joint calls."""
from __future__ import annotations

import numpy as np

DURATIONS = (0, 1, 2, 3, 4)  # parakeet-tdt-0.6b-v3 `model_defaults.tdt_durations`
SPECIALS = {"<unk>": False, "<pad>": True, "<|nospeech|>": True, "<blk>": True}  # True: never written


def split_logits(logits: np.ndarray, n_classes: int) -> tuple[np.ndarray, np.ndarray]:
    logits = np.asarray(logits).ravel()
    if logits.shape[0] != n_classes + len(DURATIONS):
        raise ValueError(f"joint gave {logits.shape[0]} values, expected {n_classes} classes + {len(DURATIONS)} durations")
    return logits[:n_classes], logits[n_classes:]


def greedy(encoder_out: np.ndarray, valid: int, joint, blank: int, init_state, max_symbols: int = 10) -> list[int]:
    """Token ids for the first `valid` frames of (D, T) encoder output."""
    n_classes = blank + 1
    ids: list[int] = []
    state, last = init_state, blank
    t, emitted = 0, 0
    valid = min(valid, encoder_out.shape[1])
    while t < valid:
        logits, new_state = joint(encoder_out[:, t], last, state)
        tok_logits, dur_logits = split_logits(logits, n_classes)
        tok, dur = int(tok_logits.argmax()), DURATIONS[int(dur_logits.argmax())]
        if tok != blank:
            ids.append(tok)
            last, state = tok, new_state
            emitted += 1
        if dur > 0:
            t += dur
            emitted = 0
        elif tok == blank or emitted >= max_symbols:
            t += 1
            emitted = 0
    return ids


def text(ids: list[int], vocab) -> str:
    """SentencePiece pieces to text: `▁` starts a word; padding and no-speech markers dropped, `<unk>` kept (the app's
    text path decides about it, as it does for the shipped model)."""
    pieces = [vocab.tokens[i] for i in ids if not SPECIALS.get(vocab.tokens[i], False)]
    return " ".join("".join(pieces).replace("▁", " ").split())
