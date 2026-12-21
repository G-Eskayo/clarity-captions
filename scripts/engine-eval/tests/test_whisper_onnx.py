"""#204: the Whisper ONNX front end and decoder pieces that can be checked without the model."""
import json

import numpy as np
import pytest

from edacc_eval import whisper_onnx as w
from edacc_eval.serbian_run import ctc_greedy


def test_mel_filters_shape_and_coverage():
    f = w.mel_filters(128)
    assert f.shape == (128, 201)
    assert (f >= 0).all() and (f.sum(axis=1) > 0).all()  # no empty filter at 128 bins, 400-point FFT
    peaks = f.argmax(axis=1)
    assert (np.diff(peaks) >= 0).all()  # filters climb in frequency


def test_slaney_scale_is_linear_below_1khz_and_round_trips():
    assert w._hz_to_mel(600.0) == pytest.approx(9.0)
    for hz in (0.0, 440.0, 1000.0, 4000.0, 8000.0):
        assert w._mel_to_hz(w._hz_to_mel(hz)) == pytest.approx(hz, abs=1e-6)


def test_log_mel_shape_range_and_padding():
    t = np.arange(16000) / 16000
    x = 0.5 * np.sin(2 * np.pi * 440 * t).astype(np.float32)
    m = w.log_mel(x, 128)
    assert m.shape == (1, 128, 3000) and m.dtype == np.float32
    assert m.max() - m.min() <= 2.0 + 1e-6  # clamped to 8 log10 units, then / 4
    assert w.log_mel(np.zeros(40 * 16000, dtype=np.float32), 80).shape == (1, 80, 3000)  # over 30 s: cut
    tone = m[0, :, 50]
    assert tone.argmax() == np.abs(w.mel_filters(128)[:, round(440 / 40)]).argmax()  # energy lands in 440 Hz's bin


def test_bpe_decode_bytes_and_unknown_ids(tmp_path):
    bd = {b: c for c, b in w._byte_decoder().items()}
    to_tok = lambda s: "".join(bd[b] for b in s.encode("utf-8"))
    vocab = {to_tok(" Šta"): 0, to_tok(" ćeš"): 1, to_tok("?"): 2}
    p = tmp_path / "vocab.json"
    p.write_text(json.dumps(vocab), encoding="utf-8")
    assert w.BPEDecoder(p).decode([0, 1, 99999, 2]) == "Šta ćeš?"


def test_bpe_decode_split_multibyte_letter(tmp_path):
    bd = {b: c for c, b in w._byte_decoder().items()}
    raw = "ж".encode("utf-8")
    vocab = {bd[raw[0]]: 0, bd[raw[1]]: 1}
    p = tmp_path / "vocab.json"
    p.write_text(json.dumps(vocab), encoding="utf-8")
    assert w.BPEDecoder(p).decode([0, 1]) == "ж"  # one letter over two tokens


def test_ctc_greedy_collapses_and_breaks_words():
    vocab = ["▁", "a", "b", "<blk>", "[UNK]"]
    assert ctc_greedy([1, 1, 3, 1, 0, 2, 2, 4, 3], vocab, 3) == "aa b"
    assert ctc_greedy([], vocab, 3) == ""
