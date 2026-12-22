"""The model folder the app opens, built from an ONNX export (#331): vocabulary reading and LSTM weight order."""

import numpy as np
import pytest

from parakeet_tdt import pack


def vocab(tmp_path, text):
    p = tmp_path / "vocab.txt"
    p.write_text(text, encoding="utf-8")
    return p


def test_vocab_by_id_with_the_blank_left_out(tmp_path):
    assert pack.read_vocab(vocab(tmp_path, "<unk> 0\nς 2\n▁τη 1\n<blk> 3\n")) == ["<unk>", "▁τη", "ς"]


def test_a_piece_that_is_itself_a_space_or_a_number_survives(tmp_path):
    assert pack.read_vocab(vocab(tmp_path, "7 0\n  1\n<blk> 2\n")) == ["7", " "]


@pytest.mark.parametrize("text", ["a 0\n<blk> 2\n", "a 0\nb 0\n<blk> 1\n", "a 0\nb 1\n", "<blk> 0\na 1\n"])
def test_a_vocab_the_app_would_misread_is_refused(tmp_path, text):
    with pytest.raises(ValueError):
        pack.read_vocab(vocab(tmp_path, text))


def step(wih, whh, b, x, h, c, order):
    """One LSTM step written from the equations, with the gates found by name."""
    z = np.split(wih @ x + whh @ h + b, 4)
    g = dict(zip(order, z))
    s = lambda v: 1 / (1 + np.exp(-v))
    c2 = s(g["f"]) * c + s(g["i"]) * np.tanh(g["c"])
    return s(g["o"]) * np.tanh(c2), c2


def test_lstm_gates_are_reordered_not_mixed_up():
    rng = np.random.default_rng(3)
    H, I = 4, 3
    w, r, b = rng.normal(size=(1, 4 * H, I)), rng.normal(size=(1, 4 * H, H)), rng.normal(size=(1, 8 * H))
    x, h, c = rng.normal(size=I), rng.normal(size=H), rng.normal(size=H)
    want = step(w[0], r[0], b[0][:4 * H] + b[0][4 * H:], x, h, c, "iofc")       # ONNX
    got = step(*pack.lstm_weights(w, r, b, hidden=H), x, h, c, "ifoc")          # Core ML
    np.testing.assert_allclose(got[0], want[0])
    np.testing.assert_allclose(got[1], want[1])


def test_two_directions_or_no_biases_are_refused():
    w = np.zeros((2, 16, 3))
    with pytest.raises(ValueError):
        pack.lstm_weights(w, np.zeros((2, 16, 4)), np.zeros((2, 32)), hidden=4)


def test_the_core_ml_graphs_answer_as_the_equations_do(tmp_path):
    """The built decoder and joint, run by Core ML on a tiny random model, against numpy. Needs a Mac with coremltools."""
    ct = pytest.importorskip("coremltools")
    if __import__("sys").platform != "darwin":
        pytest.skip("Core ML runs on a Mac")
    rng = np.random.default_rng(5)
    H, V = pack.HIDDEN, 90
    lstm = [tuple(rng.normal(0, 0.05, s).astype(np.float32) for s in ((4 * H, H), (4 * H, H), (4 * H,))) for _ in range(pack.LAYERS)]
    w = {"embed": rng.normal(0, 0.3, (V, H)).astype(np.float32), "lstm": lstm,
         "enc": (rng.normal(0, 0.1, (pack.ENCODER_WIDTH, H)), rng.normal(size=H)), "pred": (rng.normal(0, 0.1, (H, H)), rng.normal(size=H)),
         "out": (rng.normal(0, 0.1, (H, V + pack.DURATIONS)), rng.normal(size=V + pack.DURATIONS))}
    models = []
    for name, build in (("d", pack.build_decoder), ("j", pack.build_joint)):
        build(w).save(str(tmp_path / f"{name}.mlpackage"))
        models.append(ct.models.MLModel(str(tmp_path / f"{name}.mlpackage"), compute_units=ct.ComputeUnit.CPU_ONLY))
    dec, joint = models
    h, c = np.zeros((2, 2, H)), None
    h, c = h[0], np.zeros((2, H))
    h_ml, c_ml = (np.zeros((2, 1, H), np.float32) for _ in range(2))
    for token in (V - 1, 7, 7, 0):
        x = w["embed"][token]
        for i in range(pack.LAYERS):
            h[i], c[i] = step(*lstm[i], x, h[i], c[i], "ifoc")
            x = h[i].copy()
        d = dec.predict({"targets": np.array([[token]], np.int32), "target_length": np.array([1], np.int32), "h_in": h_ml, "c_in": c_ml})
        h_ml, c_ml = d["h_out"].astype(np.float32), d["c_out"].astype(np.float32)
        assert d["decoder"].shape == (1, H, 1)
        np.testing.assert_allclose(d["decoder"].ravel(), x, atol=3e-3)
        frame = rng.normal(0, 0.3, pack.ENCODER_WIDTH).astype(np.float32)
        j = joint.predict({"encoder_step": frame.reshape(1, -1, 1), "decoder_step": d["decoder"].astype(np.float32)})
        logits = np.maximum(frame @ w["enc"][0] + w["enc"][1] + x @ w["pred"][0] + w["pred"][1], 0) @ w["out"][0] + w["out"][1]
        tokens = logits[:V]
        assert int(j["token_id"].ravel()[0]) == int(tokens.argmax())
        assert int(j["duration"].ravel()[0]) == int(logits[V:].argmax())
        p = np.exp(tokens - tokens.max())
        assert abs(float(j["token_prob"].ravel()[0]) - 1 / p.sum()) < 0.02
        assert list(j["top_k_ids"].ravel().astype(int)[:3]) == list(np.argsort(-tokens)[:3])
