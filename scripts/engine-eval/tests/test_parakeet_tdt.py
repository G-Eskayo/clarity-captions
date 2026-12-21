"""Greedy TDT decoding (#331) for NeMo Parakeet TDT exports (encoder + decoder_joint ONNX, onnx-asr layout), with a
scripted joint so each rule is checked on its own. These try to break the loop: stuck frames, durations past the end,
blank SOS, state only advancing on a real token, special tokens."""
import numpy as np
import pytest

from fastconformer_coreml.ctc import Vocab
from parakeet_tdt import tdt

VOCAB = Vocab(["<unk>", "▁τη", "ς", "▁εποχή", "<pad>", "▁"], blank=6)  # blank = len(tokens), as in vocab.txt's <blk>
V = 7  # tokens + blank


class ScriptedJoint:
    """Returns (token, duration) per call from a script, records which (frame, last token, state) it was asked."""

    def __init__(self, script):
        self.script = list(script)
        self.calls = []

    def __call__(self, frame_vec, last_token, state):
        t = int(frame_vec[0])  # the test encoder writes the frame index into channel 0
        self.calls.append((t, last_token, state))
        tok, dur = self.script.pop(0)
        logits = np.full(V + len(tdt.DURATIONS), -10.0, np.float32)
        logits[tok] = 0.0
        logits[V + tdt.DURATIONS.index(dur)] = 0.0
        return logits, state + 1  # new state: count of updates


def enc(frames):
    e = np.zeros((4, frames), np.float32)
    e[0] = np.arange(frames)
    return e


def test_tokens_and_durations_walk_the_frames():
    j = ScriptedJoint([(1, 1), (2, 2), (3, 1)])
    ids = tdt.greedy(enc(4), 4, j, blank=6, init_state=0)
    assert ids == [1, 2, 3]
    assert [c[0] for c in j.calls] == [0, 1, 3]


def test_first_call_uses_blank_as_start_and_state_moves_only_on_tokens():
    j = ScriptedJoint([(6, 1), (1, 0), (6, 1), (2, 1)])
    ids = tdt.greedy(enc(3), 3, j, blank=6, init_state=0)
    assert ids == [1, 2]
    assert j.calls[0][1] == 6 and j.calls[0][2] == 0        # SOS = blank, initial state
    assert j.calls[1][2] == 0                              # a blank kept the state
    assert j.calls[2] == (1, 1, 1)                         # duration 0: same frame, after the token, new state


def test_blank_with_duration_zero_still_moves_on():
    j = ScriptedJoint([(6, 0), (6, 0)])
    assert tdt.greedy(enc(2), 2, j, blank=6, init_state=0) == []
    assert [c[0] for c in j.calls] == [0, 1]


def test_max_symbols_per_frame_breaks_a_stuck_frame():
    j = ScriptedJoint([(1, 0)] * 50)
    ids = tdt.greedy(enc(2), 2, j, blank=6, init_state=0, max_symbols=3)
    assert ids == [1] * 6 and [c[0] for c in j.calls] == [0, 0, 0, 1, 1, 1]


def test_only_valid_frames_are_read_and_a_long_jump_ends_it():
    j = ScriptedJoint([(1, 4)])
    assert tdt.greedy(enc(10), 3, j, blank=6, init_state=0) == [1]
    assert len(j.calls) == 1
    assert tdt.greedy(enc(10), 0, ScriptedJoint([]), blank=6, init_state=0) == []


def test_text_joins_pieces_and_drops_specials():
    assert tdt.text([1, 2, 3, 0], VOCAB) == "της εποχή<unk>"
    assert tdt.text([4, 5, 1], VOCAB) == "τη"
    assert tdt.text([], VOCAB) == ""


def test_duration_table_is_parakeets():
    assert tdt.DURATIONS == (0, 1, 2, 3, 4)


def test_split_logits_rejects_a_wrong_width():
    with pytest.raises(ValueError):
        tdt.split_logits(np.zeros(V + 4), V)
