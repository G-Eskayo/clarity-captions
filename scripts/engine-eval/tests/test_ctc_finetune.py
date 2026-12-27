"""CTC fine-tune path (#453): the ops CTC models add to our interpreter, undoing dynamic int8, the CTC model, tokens.

Malay's base (Scicom Tiny-Malaysian-STT-CTC) is published only as a dynamic-int8 ONNX file; Omnilingual (Africa) is
a CTC model too. These tests check the new ops against onnxruntime, that dequantizing gives back the fp32 graph's
weights exactly (so training starts from the shipped model), the tokenizer built from tokens.txt alone, and the
CTC loss and greedy decode. Nothing here needs the model files.
"""
import json

import numpy as np
import pytest

torch = pytest.importorskip("torch")
onnx = pytest.importorskip("onnx")
ort = pytest.importorskip("onnxruntime")
from onnx import TensorProto, helper, numpy_helper  # noqa: E402

from vi_finetune import ctc, dequant  # noqa: E402
from vi_finetune.onnx_torch import OnnxModule  # noqa: E402


def _const(name, arr):
    return helper.make_node("Constant", [], [name], value=numpy_helper.from_array(np.asarray(arr), name + "_v"))


def _save(tmp_path, nodes, inputs, outputs, inits=(), name="g.onnx"):
    g = helper.make_graph(nodes, "g", inputs, outputs, initializer=list(inits))
    m = helper.make_model(g, opset_imports=[helper.make_opsetid("", 13)])
    m.ir_version = 8
    p = tmp_path / name
    onnx.save(m, str(p))
    return p


def _compare(path, feeds, atol=1e-5):
    ref = ort.InferenceSession(str(path), providers=["CPUExecutionProvider"]).run(None, feeds)
    out = OnnxModule(path)(**{k: torch.from_numpy(v) for k, v in feeds.items()})
    for r, o in zip(ref, out.values()):
        o = o.detach().numpy()
        assert o.shape == r.shape and o.dtype == r.dtype
        np.testing.assert_allclose(o, r, atol=atol, rtol=1e-5)
    return out


# -- new ops ----------------------------------------------------------------------------------------------------------
@pytest.mark.parametrize("mode,pads", [("constant", [0, 1, 2, 0, 0, 3]), ("constant", [0, -1, 2, 0, 1, -1]),
                                       ("reflect", [0, 0, 2, 0, 0, 1]), ("edge", [0, 2, 1, 0, 1, 2])])
def test_pad_matches_onnxruntime(tmp_path, mode, pads):
    nodes = [_const("p", np.array(pads, np.int64)), _const("v", np.array(1.5, np.float32)),
             helper.make_node("Pad", ["x", "p", "v"] if mode == "constant" else ["x", "p"], ["y"], mode=mode)]
    p = _save(tmp_path, nodes, [helper.make_tensor_value_info("x", TensorProto.FLOAT, [2, 4, 5])],
              [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)])
    _compare(p, {"x": np.random.default_rng(0).standard_normal((2, 4, 5)).astype(np.float32)})


def test_pad_without_a_value_pads_with_zero_like_the_scicom_export(tmp_path):
    nodes = [_const("p", np.array([0, 0, 3, 0, 0, 0], np.int64)), helper.make_node("Pad", ["x", "p", ""], ["y"])]
    p = _save(tmp_path, nodes, [helper.make_tensor_value_info("x", TensorProto.FLOAT, [1, 2, 4])],
              [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)])
    out = _compare(p, {"x": np.ones((1, 2, 4), np.float32)})
    assert float(out["y"][..., :3].abs().sum()) == 0.0


def test_logsoftmax_erf_and_both_kinds_of_mod(tmp_path):
    nodes = [helper.make_node("LogSoftmax", ["x"], ["ls"], axis=1), helper.make_node("Erf", ["x"], ["erf"]),
             helper.make_node("Mod", ["x", "d"], ["fm"], fmod=1),
             helper.make_node("Mod", ["i", "j"], ["im"], fmod=0)]
    rng = np.random.default_rng(2)
    d = np.array([1.5, -2.0, 0.7], np.float32)
    p = _save(tmp_path, nodes,
              [helper.make_tensor_value_info("x", TensorProto.FLOAT, [4, 3]),
               helper.make_tensor_value_info("i", TensorProto.INT64, [6]),
               helper.make_tensor_value_info("j", TensorProto.INT64, [6])],
              [helper.make_tensor_value_info(n, t, None) for n, t in
               (("ls", TensorProto.FLOAT), ("erf", TensorProto.FLOAT), ("fm", TensorProto.FLOAT),
                ("im", TensorProto.INT64))],
              [numpy_helper.from_array(d, "d")])
    out = _compare(p, {"x": (rng.standard_normal((4, 3)) * 4).astype(np.float32),
                       "i": np.array([7, -7, 7, -7, 0, 5], np.int64), "j": np.array([3, 3, -3, -3, 4, 5], np.int64)})
    assert out["im"].tolist() == [1, 2, -2, -1, 0, 0]  # integer Mod takes the divisor's sign (Python's %)


def test_erf_trains(tmp_path):
    nodes = [helper.make_node("Mul", ["x", "w"], ["h"]), helper.make_node("Erf", ["h"], ["y"])]
    p = _save(tmp_path, nodes, [helper.make_tensor_value_info("x", TensorProto.FLOAT, [3])],
              [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)],
              [numpy_helper.from_array(np.array([0.5, 1.0, 2.0], np.float32), "w")])
    m = OnnxModule(p)
    m(x=torch.ones(3))["y"].sum().backward()
    want = 2 / np.sqrt(np.pi) * np.exp(-np.array([0.5, 1.0, 2.0]) ** 2)
    np.testing.assert_allclose(m.weights[0].grad.numpy(), want, rtol=1e-5)


@pytest.mark.parametrize("start,end,step", [(-1, -2 ** 62, -1), (5, 0, -2), (100, -100, -3), (2, 4, -1)])
def test_slice_with_negative_steps_matches_onnxruntime(tmp_path, start, end, step):
    nodes = [_const("s", np.array([start], np.int64)), _const("e", np.array([end], np.int64)),
             _const("a", np.array([1], np.int64)), _const("t", np.array([step], np.int64)),
             helper.make_node("Slice", ["x", "s", "e", "a", "t"], ["y"])]
    p = _save(tmp_path, nodes, [helper.make_tensor_value_info("x", TensorProto.FLOAT, [2, 7, 3])],
              [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)])
    _compare(p, {"x": np.random.default_rng(7).standard_normal((2, 7, 3)).astype(np.float32)})


# -- dequantizing a dynamic-int8 graph --------------------------------------------------------------------------------
def _two_layer(tmp_path, rng, shared=False):
    W1 = rng.standard_normal((8, 16)).astype(np.float32)
    W2 = rng.standard_normal((16, 5)).astype(np.float32)
    nodes = [helper.make_node("MatMul", ["x", "W1"], ["h"]), helper.make_node("Relu", ["h"], ["r"]),
             helper.make_node("MatMul", ["r", "W2"], ["y"])]
    outs = [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)]
    if shared:  # one activation feeding two quantized MatMuls: one DynamicQuantizeLinear, two consumers
        W3 = rng.standard_normal((16, 3)).astype(np.float32)
        nodes.append(helper.make_node("MatMul", ["r", "W3"], ["z"]))
        outs.append(helper.make_tensor_value_info("z", TensorProto.FLOAT, None))
    inits = [numpy_helper.from_array(W1, "W1"), numpy_helper.from_array(W2, "W2")]
    if shared:
        inits.append(numpy_helper.from_array(W3, "W3"))
    return _save(tmp_path, nodes, [helper.make_tensor_value_info("x", TensorProto.FLOAT, [3, 8])], outs, inits,
                 "fp32.onnx")


def _quantize(src, dst, per_channel, weight_type):
    from onnxruntime.quantization import QuantType, quantize_dynamic
    quantize_dynamic(str(src), str(dst), per_channel=per_channel, op_types_to_quantize=["MatMul"],
                     weight_type=getattr(QuantType, weight_type))


@pytest.mark.parametrize("per_channel,weight_type,shared", [(False, "QInt8", False), (True, "QInt8", False),
                                                            (False, "QUInt8", False), (False, "QInt8", True)])
def test_dequantize_restores_the_fp32_graph_with_the_int8_weights(tmp_path, per_channel, weight_type, shared):
    rng = np.random.default_rng(3)
    fp32 = _two_layer(tmp_path, rng, shared)
    q = tmp_path / "q.onnx"
    _quantize(fp32, q, per_channel, weight_type)
    out = tmp_path / "dq.onnx"
    stats = dequant.dequantize(q, out)
    m = onnx.load(str(out))
    ops = {n.op_type for n in m.graph.node}
    assert not ops & {"MatMulInteger", "DynamicQuantizeLinear"}
    assert stats["matmuls"] == (3 if shared else 2)
    assert all(numpy_helper.to_array(i).dtype == np.float32 for i in m.graph.initializer)
    # the weights are exactly (q - zero point) * scale, and close to the originals
    qm = {i.name: numpy_helper.to_array(i) for i in onnx.load(str(q)).graph.initializer}
    dm = {i.name: numpy_helper.to_array(i) for i in m.graph.initializer}
    orig = {i.name: numpy_helper.to_array(i) for i in onnx.load(str(fp32)).graph.initializer}
    for name in orig:
        qw = qm[name + "_quantized"].astype(np.float32)
        zp = qm[name + "_zero_point"].astype(np.float32)
        sc = qm[name + "_scale"]
        np.testing.assert_array_equal(dm[name], (qw - zp) * sc)
        assert np.abs(dm[name] - orig[name]).max() <= np.max(sc) * 0.51 + 1e-7
    x = rng.standard_normal((3, 8)).astype(np.float32)
    ref = ort.InferenceSession(str(fp32), providers=["CPUExecutionProvider"]).run(None, {"x": x})
    got = ort.InferenceSession(str(out), providers=["CPUExecutionProvider"]).run(None, {"x": x})
    for r, g in zip(ref, got):
        np.testing.assert_allclose(g, r, atol=0.1 * np.abs(r).max())
    _compare(out, {"x": x})  # and our interpreter runs it


def test_dequantize_refuses_a_quantized_op_it_does_not_know(tmp_path):
    rng = np.random.default_rng(4)
    fp32 = _two_layer(tmp_path, rng)
    q = tmp_path / "q.onnx"
    _quantize(fp32, q, False, "QInt8")
    m = onnx.load(str(q))
    for n in m.graph.node:  # break the pattern: the integer product's Cast no longer leads to the scale Mul
        if n.op_type == "Cast":
            n.op_type = "Identity"
            del n.attribute[:]
            break
    onnx.save(m, str(q))
    with pytest.raises(ValueError, match="pattern"):
        dequant.dequantize(q, tmp_path / "dq.onnx")


def test_requantize_round_trip_keeps_the_weights(tmp_path):
    rng = np.random.default_rng(5)
    fp32 = _two_layer(tmp_path, rng)
    q = tmp_path / "q.onnx"
    _quantize(fp32, q, False, "QInt8")
    dq = tmp_path / "dq.onnx"
    dequant.dequantize(q, dq)
    q2 = tmp_path / "q2.onnx"
    dequant.requantize(dq, q2)
    a = {i.name: numpy_helper.to_array(i) for i in onnx.load(str(q)).graph.initializer}
    b = {i.name: numpy_helper.to_array(i) for i in onnx.load(str(q2)).graph.initializer}
    for k in ("W1_quantized", "W2_quantized"):
        assert np.abs(a[k].astype(int) - b[k].astype(int)).max() <= 1
    assert {n.op_type for n in onnx.load(str(q2)).graph.node} >= {"MatMulInteger", "DynamicQuantizeLinear"}
    dequant.requantize(dq, tmp_path / "q3.onnx", unsigned=True)
    c = {i.name: numpy_helper.to_array(i) for i in onnx.load(str(tmp_path / "q3.onnx")).graph.initializer}
    assert c["W1_quantized"].dtype == np.uint8


# -- tokens and CTC ---------------------------------------------------------------------------------------------------
def _tokens(tmp_path, pieces):
    p = tmp_path / "tokens.txt"
    p.write_text("".join(f"{t} {i}\n" for i, t in enumerate(pieces)), encoding="utf-8")
    return p


# a BPE vocabulary: merged pieces in merge order, then the single characters
PIECES = ["<blk>", "<sos/eos>", "<unk>", "▁s", "ya", "▁sa", "an", "▁m", "▁saya", "ak", "▁mak", "▁makan", "▁n", "as",
          "▁nas", "▁S", "▁", "s", "a", "y", "m", "k", "n", ".", "S", "i", '"']


def test_vocab_spells_words_by_bpe_merge_rank_and_decodes_back(tmp_path):
    v = ctc.Vocab(_tokens(tmp_path, PIECES))
    ids = v.encode("saya makan nasi.")
    assert [v.pieces[i] for i in ids] == ["▁saya", "▁makan", "▁nas", "i", "."]
    assert v.decode(ids) == "saya makan nasi."
    # "Sa": no "▁Sa" piece; "▁S" is the only merge
    assert [v.pieces[i] for i in v.encode("Saya")] == ["▁S", "a", "ya"]
    assert v.decode(v.encode("  saya   makan ")) == "saya makan"


def test_vocab_follows_merge_order_not_fewest_pieces(tmp_path):
    # "▁ma"+"kan" would be 2 pieces, but BPE merges "an" (id 1), then "ak", then "▁m": what the model learned
    pieces = ["<blk>", "an", "ak", "▁m", "▁ma", "kan", "▁", "m", "a", "k", "n"]
    v = ctc.Vocab(_tokens(tmp_path, pieces))
    assert [v.pieces[i] for i in v.encode("makan")] == ["▁m", "ak", "an"]


def test_vocab_straightens_quotes_and_drops_punctuation_it_lacks(tmp_path):
    v = ctc.Vocab(_tokens(tmp_path, PIECES))
    assert v.clean("“saya” (makan)") == '"saya" makan'
    assert v.decode(v.encode("“saya” (makan)")) == '"saya" makan'


def test_vocab_refuses_text_it_cannot_spell(tmp_path):
    v = ctc.Vocab(_tokens(tmp_path, PIECES))
    assert v.encode("saya z") is None  # a letter it can't spell (punctuation would just be dropped)
    assert v.encode("saya 7") is None
    assert v.encode("") is None


def test_vocab_reads_tokens_with_spaces_and_hash_names(tmp_path):
    p = tmp_path / "tokens.txt"
    p.write_text("<blk> 0\n<unk> 1\n▁a 2\n#0 3\n", encoding="utf-8")
    v = ctc.Vocab(p)
    assert v.blank == 0 and v.pieces[3] == "#0" and v.decode([2]) == "a"


def test_greedy_collapses_repeats_and_drops_blanks():
    T, V = 7, 4
    seq = [1, 1, 0, 1, 2, 2, 0]
    lp = torch.full((2, T, V), -10.0)
    for t, k in enumerate(seq):
        lp[0, t, k] = 0.0
        lp[1, t, k] = 0.0
    out = ctc.greedy(lp, torch.tensor([7, 3]))
    assert out == [[1, 1, 2], [1]]


def test_ctc_loss_is_the_mean_of_each_utterances_own_loss_padding_ignored():
    torch.manual_seed(0)
    lp = torch.randn(2, 9, 6).log_softmax(-1)
    lens = torch.tensor([9, 5])
    toks = [[1, 2, 3], [4, 4]]
    got = ctc.ctc_loss(lp, lens, toks)
    one = [ctc.ctc_loss(lp[:1], lens[:1], toks[:1]), ctc.ctc_loss(lp[1:2, :5], lens[1:], toks[1:])]
    assert torch.allclose(got, (one[0] + one[1]) / 2, atol=1e-5)
    lp2 = lp.clone()
    lp2[1, 5:] = torch.randn(4, 6).log_softmax(-1)  # what's past an utterance's end doesn't count
    assert torch.allclose(ctc.ctc_loss(lp2, lens, toks), got, atol=1e-6)


def test_impossible_alignment_gives_zero_not_inf():
    lp = torch.randn(1, 2, 5).log_softmax(-1)
    assert torch.isfinite(ctc.ctc_loss(lp, torch.tensor([2]), [[1, 2, 3, 4]]))


def test_ctc_model_trains_and_writes_back(tmp_path):
    rng = np.random.default_rng(6)
    W = (rng.standard_normal((80, 6)) * 0.1).astype(np.float32)
    nodes = [helper.make_node("MatMul", ["x", "W"], ["h"]), helper.make_node("LogSoftmax", ["h"], ["log_probs"], axis=-1),
             helper.make_node("Identity", ["x_lens"], ["log_probs_len"])]
    p = _save(tmp_path, nodes, [helper.make_tensor_value_info("x", TensorProto.FLOAT, ["N", "T", 80]),
                                helper.make_tensor_value_info("x_lens", TensorProto.INT64, ["N"])],
              [helper.make_tensor_value_info("log_probs", TensorProto.FLOAT, None),
               helper.make_tensor_value_info("log_probs_len", TensorProto.INT64, None)],
              [numpy_helper.from_array(W, "W")], "model.onnx")
    m = ctc.CtcModel(p)
    x = torch.from_numpy(rng.standard_normal((2, 12, 80)).astype(np.float32))
    lens = torch.tensor([12, 8])
    opt = torch.optim.SGD(m.parameters(), lr=0.5)
    first = None
    for _ in range(30):
        loss = m.loss(x, lens, [[1, 2], [3]], torch.device("cpu"))
        first = first if first is not None else float(loss.detach())
        opt.zero_grad()
        loss.backward()
        opt.step()
    assert float(loss) < first
    assert m.greedy(x, lens, torch.device("cpu"))[1] == [3]
    m2 = ctc.CtcModel(p)
    m2.load(m.state())
    m2.module.write_onnx(p, tmp_path / "out.onnx")
    sess = ort.InferenceSession(str(tmp_path / "out.onnx"), providers=["CPUExecutionProvider"])
    lp = sess.run(None, {"x": x.numpy(), "x_lens": lens.numpy()})[0]
    assert ctc.greedy(torch.from_numpy(lp), lens)[1] == [3]


# -- held-out test sentences ------------------------------------------------------------------------------------------
def test_text_key_ignores_case_punctuation_and_spacing():
    a = ctc.text_key("Saya makan, nasi!")
    assert a == ctc.text_key("saya  makan nasi") and a != ctc.text_key("saya makan roti")
    assert len(a) == 16


def test_prepare_refuses_test_and_drops_held_out_sentences(tmp_path):
    with pytest.raises(ValueError):
        ctc.prepare_fleurs(tmp_path, None, tmp_path / "o", splits=("train", "test"))
    held = {ctc.text_key("saya makan nasi.")}
    rows = [("a.wav", "1", "Saya makan nasi."), ("b.wav", "2", "saya makan"), ("c.wav", "3", "zzz")]
    keep, why = ctc.select_rows(rows, ctc.Vocab(_tokens(tmp_path, PIECES)), held)
    assert [r[0] for r in keep] == ["b.wav"]
    assert why == {"held_out": 1, "unspellable": 1}


def test_heldout_ms_file_has_hashes_only():
    from pathlib import Path
    d = json.loads((Path(ctc.__file__).with_name("heldout-ms.json")).read_text(encoding="utf-8"))
    assert d["fleurs_ms_test"] and all(len(h) == 16 and int(h, 16) >= 0 for h in d["fleurs_ms_test"])
    assert set(d) == {"fleurs_ms_test", "method", "source"}  # no sentence text travels with the job


# -- waveform CTC (Omnilingual) ---------------------------------------------------------------------------------------
CHARS = ["<s>", "<pad>", "</s>", "<unk>", " ", "R", "a", "b", "'", "k", "n", "o", ",", "e"]


def test_char_vocab_spells_letter_by_letter_lower_case_without_punctuation(tmp_path):
    v = ctc.Vocab(_tokens(tmp_path, CHARS))
    assert v.chars and v.blank == 0
    ids = v.encode("Bano, ab'ne!")
    assert v.decode(ids) == "bano ab'ne"   # Omnilingual writes lower case, apostrophes, no punctuation
    assert v.encode("bano z") is None and v.encode(" , ") is None


def test_normalise_wave_is_zero_mean_unit_variance():
    x = torch.randn(1, 16000) * 0.1 + 0.3
    y = ctc.normalise_wave(x)
    assert abs(float(y.mean())) < 1e-5 and abs(float(y.var(unbiased=False)) - 1) < 1e-3


def test_wave_ctc_model_scores_each_clip_alone_so_padding_never_counts(tmp_path):
    rng = np.random.default_rng(8)
    W = (rng.standard_normal((5, 1, 4)) * 0.3).astype(np.float32)   # a strided conv front end, then logits
    nodes = [_const("ax", np.array([1], np.int64)), helper.make_node("Unsqueeze", ["x", "ax"], ["x3"]),
             helper.make_node("Conv", ["x3", "W"], ["c"], strides=[4]),
             helper.make_node("Transpose", ["c"], ["logits"], perm=[0, 2, 1])]
    p = _save(tmp_path, nodes, [helper.make_tensor_value_info("x", TensorProto.FLOAT, ["N", "S"])],
              [helper.make_tensor_value_info("logits", TensorProto.FLOAT, None)],
              [numpy_helper.from_array(W, "W")], "wave.onnx")
    m = ctc.WaveCtcModel(p)
    a = torch.from_numpy(rng.standard_normal(40).astype(np.float32))
    b = torch.from_numpy(rng.standard_normal(24).astype(np.float32))
    x, lens = torch.zeros(2, 40, 1), torch.tensor([40, 24])
    x[0, :, 0], x[1, :24, 0] = a, b
    toks = [[1, 2], [3]]
    both = m.loss(x, lens, toks, torch.device("cpu"))
    alone = m.loss(b[None, :, None], torch.tensor([24]), [[3]], torch.device("cpu"))
    first = m.loss(a[None, :, None], torch.tensor([40]), [[1, 2]], torch.device("cpu"))
    assert torch.allclose(both, (alone + first) / 2, atol=1e-5)
    assert len(m.greedy(x, lens, torch.device("cpu"))) == 2
    with torch.no_grad():  # the model sees the clip normalised, as sherpa-onnx feeds it
        lp, _ = m(b[None])
        ref = torch.log_softmax(torch.from_numpy(ort.InferenceSession(str(p), providers=["CPUExecutionProvider"])
                                                 .run(None, {"x": ctc.normalise_wave(b[None]).numpy()})[0]), -1)
    assert torch.allclose(lp, ref, atol=1e-5)


def _fleurs(tmp_path, rows):
    """A tiny FLEURS-shaped corpus: <split>.tsv and audio/<split>.tar.gz of 16 kHz wavs."""
    import io
    import tarfile
    import soundfile as sf
    corpus = tmp_path / "fleurs"
    (corpus / "audio").mkdir(parents=True)
    lines = []
    with tarfile.open(corpus / "audio" / "train.tar.gz", "w:gz") as tar:
        for k, (name, sid, text, secs) in enumerate(rows):
            buf = io.BytesIO()
            sf.write(buf, (np.random.default_rng(k).standard_normal(int(16000 * secs)) * 0.05).astype(np.float32),
                     16000, format="WAV")
            info = tarfile.TarInfo(f"train/{name}")
            info.size = buf.tell()
            buf.seek(0)
            tar.addfile(info, buf)
            lines.append("\t".join([sid, name, text, text.lower(), "x", "1", "M"]))
    (corpus / "train.tsv").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return corpus


@pytest.mark.parametrize("wave", [False, True])
def test_prepare_fleurs_writes_features_or_samples_and_drops_held_out(tmp_path, wave):
    pytest.importorskip("soundfile")
    pytest.importorskip("scipy")
    pieces = CHARS if wave else PIECES
    corpus = _fleurs(tmp_path, [("a.wav", "1", "bano ab'ne" if wave else "saya makan", 2.0),
                                ("b.wav", "2", "bano" if wave else "saya", 1.0),
                                ("c.wav", "3", "kona" if wave else "makan", 1.5)])
    v = ctc.Vocab(_tokens(tmp_path, pieces))
    held = {ctc.text_key("Bano" if wave else "Saya.")}
    s = ctc.prepare_fleurs(corpus, v, tmp_path / "out", splits=("train",), heldout=held, wave=wave)
    from vi_finetune.train import Split
    sp = Split(tmp_path / "out", "train")
    assert [r["clip"] for r in sp.rows] == ["a", "c"] and s["train"]["dropped"] == {"held_out": 1}
    x = sp.get(0)
    assert x.shape == ((32000, 1) if wave else (200, 80))
    assert sp.rows[0]["tokens"] == v.encode(sp.rows[0]["text"])
    assert abs(s["train"]["hours"] - 3.5 / 3600) < 0.002
