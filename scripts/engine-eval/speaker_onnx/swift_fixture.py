"""Writes the fixture that holds Seal's Swift Sortformer host to this Python port (#340).

The Python port (`sortformer.py`) is the Android reference; the Swift host replaces FluidAudio on Apple. Both must turn
the same audio into the same speaker segments. This fixture checks the two halves that are plain logic:

- `mel`: a few mel frames of a fixed signal (the Swift front end must be within 1e-3 of numpy's).
- `fake`: the whole streaming path (chunking, FIFO, speaker cache compression, timeline) driven by `FakeStep`, a
  pretend model whose outputs are exact in float32, so Swift and Python must give identical segments.

    python3 -m speaker_onnx.swift_fixture ../../Packages/CaptionCore/Tests/CaptionCoreTests/Fixtures/sortformer-host-parity.json
(run from scripts/engine-eval)
"""
from __future__ import annotations

import json
import sys

import numpy as np

from .sortformer import Config, MelFrontend, StreamingSortformer

SECONDS = 40
FEED = 1365
MEL_FRAMES = [0, 1, 2, 3, 500, 501, 3999]


def signal(seconds: int = SECONDS) -> np.ndarray:
    """A tone that switches on and off each half second, plus a little deterministic noise. Exact in float32."""
    n = np.arange(seconds * 16000)
    tone = 0.3 * np.sin(2 * np.pi * 440 * n / 16000) * ((n // 8000) % 2)
    noise = 0.01 * (((n * 7919) % 1000) / 1000 - 0.5)
    return (tone + noise).astype(np.float32)


class FakeStep:
    """Stands in for the Sortformer graph. Embeddings depend only on the call number and row; predictions only on the
    rows the host passes back in (speaker cache, FIFO, then this chunk), so a host that loses or reorders state gives
    different segments. Every value is a small integer over 97 or 16: identical in Swift's Float and numpy."""

    def __init__(self, cfg: Config):
        self.cfg, self.calls = cfg, 0

    def __call__(self, chunk, spkcache, fifo):
        c, d, s = self.cfg, self.cfg.emb_dim, self.cfg.num_speakers
        t = len(chunk) // c.subsampling
        rows = np.arange(t)[:, None]
        dims = np.arange(d)[None, :]
        embs = (((self.calls * 13 + rows * 7 + dims * 3) % 97) / 97).astype(np.float32)
        self.calls += 1
        allrows = np.vstack([spkcache, fifo, embs]) if len(spkcache) or len(fifo) else embs
        k = np.floor(allrows[:, :s] * 97 + 0.5).astype(np.int64)
        preds = ((((k * 5 + np.arange(s)[None, :]) % 16) + 0.5) / 16).astype(np.float32)
        return preds, embs


def build() -> dict:
    cfg = Config()
    x = signal()
    mel = MelFrontend()(x.astype(np.float64))
    host = StreamingSortformer(FakeStep(cfg), cfg)
    for i in range(0, len(x), FEED):
        host.feed(x[i:i + FEED])
    fs = cfg.frame_seconds
    return {
        "about": "Swift Sortformer host vs the Python port (scripts/engine-eval/speaker_onnx/swift_fixture.py, #340)",
        "signal": {"seconds": SECONDS, "feed_samples": FEED},
        "mel": {str(j): [round(float(v), 5) for v in mel[j]] for j in MEL_FRAMES},
        "fake": {
            "calls": host.model.calls,
            "segments": [[s.speaker, round(s.start / fs), round(s.end / fs)] for s in host.segments],
            "spkcache_rows": int(len(host.state.spkcache)),
            "fifo_rows": int(len(host.state.fifo)),
        },
    }


def main(argv: list[str]) -> int:
    with open(argv[0], "w") as f:
        json.dump(build(), f, separators=(",", ":"))
        f.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
