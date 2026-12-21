"""#340: the fixture that holds the Swift Sortformer host to the Python port must be what the port produces now, so a
change to either side shows up as a failing test, not a stale file."""
import json
from pathlib import Path

from speaker_onnx.swift_fixture import FakeStep, build
from speaker_onnx.sortformer import Config

FIXTURE = Path(__file__).resolve().parents[3] / "Packages/CaptionCore/Tests/CaptionCoreTests/Fixtures/sortformer-host-parity.json"


def test_checked_in_fixture_is_what_the_port_produces():
    assert json.loads(FIXTURE.read_text()) == json.loads(json.dumps(build()))


def test_the_fake_step_exercises_speaker_cache_compression():
    fake = build()["fake"]
    assert fake["spkcache_rows"] == Config().spkcache_len, "the cache must fill and be compressed at least once"
    assert len({s[0] for s in fake["segments"]}) == 4


def test_fake_step_values_are_exact_in_float32():
    import numpy as np
    step = FakeStep(Config())
    preds, embs = step(np.zeros((104, 128), np.float32), np.zeros((0, 512), np.float32), np.zeros((0, 512), np.float32))
    assert embs.shape == (13, 512) and preds.shape == (13, 4)
    assert set(np.unique(preds * 32).astype(int) % 2) == {1}, "every prediction is an odd number of 32nds"
