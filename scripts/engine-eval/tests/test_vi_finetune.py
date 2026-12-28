"""VietASR fine-tune pieces (#319): the ONNX-as-torch interpreter, our transducer loss, the pause rules, batching.

The interpreter is checked against onnxruntime on small graphs built here (every op family the VietASR export uses,
plus the awkward cases: negative gather indices, uneven conv padding, If, the softplus rewrite at overflow), and the
loss against torchaudio's `rnnt_loss`, value and gradient. Nothing here needs the model files.
"""
import json

import numpy as np
import pytest

torch = pytest.importorskip("torch")
onnx = pytest.importorskip("onnx")
ort = pytest.importorskip("onnxruntime")
from onnx import TensorProto, helper, numpy_helper  # noqa: E402

from vi_finetune import rnnt  # noqa: E402
from vi_finetune.onnx_torch import OnnxModule  # noqa: E402
from vi_finetune.train import (Split, contexts, edit_distance, lr_at, pause_reason,  # noqa: E402
                               spec_augment)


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
    mod = OnnxModule(path)
    out = mod(**{k: torch.from_numpy(v) for k, v in feeds.items()})
    for r, o in zip(ref, out.values()):
        o = o.detach().numpy()
        assert o.shape == r.shape
        np.testing.assert_allclose(o, r, atol=atol, rtol=1e-5)
    return mod, out


def test_shape_ops_gather_slice_reshape_match_onnxruntime(tmp_path):
    rng = np.random.default_rng(0)
    W = rng.standard_normal((6, 4)).astype(np.float32)
    nodes = [
        helper.make_node("MatMul", ["x", "W"], ["h"]),                       # (2, 5, 4)
        helper.make_node("Shape", ["h"], ["s"]),
        _const("neg1", np.array(-1, np.int64)),
        helper.make_node("Gather", ["s", "neg1"], ["last"], axis=0),         # negative index on a shape
        _const("ax0", np.array([0], np.int64)),
        helper.make_node("Unsqueeze", ["last", "ax0"], ["last1"]),
        _const("zero", np.array([0, 0], np.int64)),
        helper.make_node("Concat", ["zero", "last1"], ["shp"], axis=0),      # [0, 0, 4]: 0 copies the dim
        helper.make_node("Reshape", ["h", "shp"], ["r"]),
        _const("st", np.array([1], np.int64)), _const("en", np.array([2 ** 62], np.int64)),
        _const("axs", np.array([1], np.int64)), _const("stp", np.array([2], np.int64)),
        helper.make_node("Slice", ["r", "st", "en", "axs", "stp"], ["sl"]),  # frames 1, 3
        _const("idx", np.array([[3, -1], [0, 1]], np.int64)),
        helper.make_node("Gather", ["sl", "idx"], ["g"], axis=2),
        helper.make_node("Transpose", ["g"], ["y"], perm=[2, 0, 1, 3]),
        helper.make_node("ReduceSum", ["y", "axs"], ["y2"], keepdims=0),
        helper.make_node("Softmax", ["y2"], ["y3"], axis=-1),
    ]
    p = _save(tmp_path, nodes, [helper.make_tensor_value_info("x", TensorProto.FLOAT, [2, 5, 6])],
              [helper.make_tensor_value_info("y3", TensorProto.FLOAT, None)], [numpy_helper.from_array(W, "W")])
    _compare(p, {"x": rng.standard_normal((2, 5, 6)).astype(np.float32)})


def test_conv_uneven_padding_groups_and_gemm(tmp_path):
    rng = np.random.default_rng(1)
    w = rng.standard_normal((4, 2, 3)).astype(np.float32)
    b = rng.standard_normal(4).astype(np.float32)
    gw = rng.standard_normal((5, 4)).astype(np.float32)
    nodes = [
        helper.make_node("Conv", ["x", "w", "b"], ["c"], group=2, kernel_shape=[3], pads=[2, 0], strides=[1],
                         dilations=[1]),
        _const("two", np.array([2], np.int64)),
        helper.make_node("ReduceMean", ["c"], ["m"], axes=[2], keepdims=0),
        helper.make_node("Gemm", ["m", "gw"], ["y"], transB=1),
    ]
    p = _save(tmp_path, nodes, [helper.make_tensor_value_info("x", TensorProto.FLOAT, [3, 4, 7])],
              [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)],
              [numpy_helper.from_array(w, "w"), numpy_helper.from_array(b, "b"), numpy_helper.from_array(gw, "gw")])
    _compare(p, {"x": rng.standard_normal((3, 4, 7)).astype(np.float32)})


def test_if_where_range_mask_and_integer_division(tmp_path):
    then = helper.make_graph([_const("t_out", np.array([7], np.int64))], "then", [],
                             [helper.make_tensor_value_info("t_out", TensorProto.INT64, None)])
    els = helper.make_graph([_const("e_out", np.array([9], np.int64))], "else", [],
                            [helper.make_tensor_value_info("e_out", TensorProto.INT64, None)])
    nodes = [
        helper.make_node("Shape", ["x"], ["s"]),
        _const("one", np.array(1, np.int64)),
        helper.make_node("Gather", ["s", "one"], ["T"], axis=0),
        _const("z", np.array(0, np.int64)),
        helper.make_node("Range", ["z", "T", "one"], ["rng"]),
        helper.make_node("Unsqueeze", ["lens", "one_ax"], ["l2"]),
        _const("one_ax", np.array([1], np.int64)),
        helper.make_node("GreaterOrEqual", ["rng", "l2"], ["pad"]),
        _const("fill", np.array(-1.0, np.float32)),
        helper.make_node("Where", ["pad", "fill", "x"], ["masked"]),
        _const("neg7", np.array(-7, np.int64)), _const("two", np.array(2, np.int64)),
        helper.make_node("Div", ["neg7", "two"], ["q"]),                    # ONNX truncates: -3, not -4
        helper.make_node("Equal", ["q", "neg7"], ["c"]),
        helper.make_node("If", ["c"], ["branch"], then_branch=then, else_branch=els),
        helper.make_node("Cast", ["branch"], ["bf"], to=1),
        helper.make_node("Cast", ["q"], ["qf"], to=1),
        helper.make_node("Add", ["masked", "qf"], ["m2"]),
        helper.make_node("Add", ["m2", "bf"], ["y"]),
    ]
    nodes = [nodes[i] for i in (0, 1, 2, 3, 4, 6, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18)]
    p = _save(tmp_path, nodes, [helper.make_tensor_value_info("x", TensorProto.FLOAT, [2, 5]),
                                helper.make_tensor_value_info("lens", TensorProto.INT64, [2])],
              [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)])
    _, out = _compare(p, {"x": np.arange(10, dtype=np.float32).reshape(2, 5), "lens": np.array([5, 2], np.int64)})
    assert out["y"][1, 3].item() == pytest.approx(-1 - 3 + 9)


def _swoosh_graph(tmp_path):
    nodes = [helper.make_node("Exp", ["x"], ["e"]), _const("one", np.array(1.0, np.float32)),
             helper.make_node("Add", ["e", "one"], ["a"]), helper.make_node("Log", ["a"], ["y"])]
    return _save(tmp_path, nodes, [helper.make_tensor_value_info("x", TensorProto.FLOAT, [4])],
                 [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)])


def test_exp_add_log_becomes_softplus_finite_where_exp_overflows(tmp_path):
    p = _swoosh_graph(tmp_path)
    mod, _ = _compare(p, {"x": np.array([-3.0, 0.0, 5.0, 30.0], np.float32)})
    assert mod.softplus_rewrites == 1
    x = torch.tensor([0.0, 50.0, 150.0, 400.0], requires_grad=True)   # exp(150) is inf in float32
    y = mod(x=x)["y"]
    y.sum().backward()
    assert torch.isfinite(y).all() and torch.isfinite(x.grad).all()
    assert y[2].item() == pytest.approx(150.0)


def test_exp_add_log_not_rewritten_when_exp_is_reused(tmp_path):
    nodes = [helper.make_node("Exp", ["x"], ["e"]), _const("one", np.array(1.0, np.float32)),
             helper.make_node("Add", ["e", "one"], ["a"]), helper.make_node("Log", ["a"], ["l"]),
             helper.make_node("Add", ["l", "e"], ["y"])]
    p = _save(tmp_path, nodes, [helper.make_tensor_value_info("x", TensorProto.FLOAT, [3])],
              [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)])
    mod, _ = _compare(p, {"x": np.array([-1.0, 0.0, 2.0], np.float32)})
    assert mod.softplus_rewrites == 0


def test_unknown_op_is_refused(tmp_path):
    p = _save(tmp_path, [helper.make_node("Hardmax", ["x"], ["y"])],  # (Erf was the example until #453 added it)
              [helper.make_tensor_value_info("x", TensorProto.FLOAT, [3])],
              [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)])
    with pytest.raises(NotImplementedError, match="Hardmax"):
        OnnxModule(p)


def test_weights_train_and_write_back_into_onnx(tmp_path):
    rng = np.random.default_rng(2)
    W = rng.standard_normal((3, 2)).astype(np.float32)
    p = _save(tmp_path, [helper.make_node("MatMul", ["x", "W"], ["y"])],
              [helper.make_tensor_value_info("x", TensorProto.FLOAT, [4, 3])],
              [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)], [numpy_helper.from_array(W, "W")])
    mod = OnnxModule(p)
    assert mod.names == ["W"]
    x = torch.from_numpy(rng.standard_normal((4, 3)).astype(np.float32))
    opt = torch.optim.SGD(mod.parameters(), lr=0.1)
    mod(x=x)["y"].pow(2).sum().backward()
    opt.step()
    out = tmp_path / "trained.onnx"
    mod.write_onnx(p, out)
    got = ort.InferenceSession(str(out), providers=["CPUExecutionProvider"]).run(None, {"x": x.numpy()})[0]
    np.testing.assert_allclose(got, (x @ mod.weights[0]).detach().numpy(), atol=1e-5)
    assert not np.allclose(numpy_helper.to_array(onnx.load(str(out)).graph.initializer[0]), W)


# -- loss ------------------------------------------------------------------------------------------------------------
@pytest.mark.parametrize("T,U", [(12, 4), (5, 5), (9, 0), (1, 0), (30, 11)])
def test_transducer_loss_matches_torchaudio_value_and_gradient(T, U):
    AF = pytest.importorskip("torchaudio.functional")
    torch.manual_seed(T * 31 + U)
    V = 7
    logits = (3 * torch.randn(T, U + 1, V)).requires_grad_()
    y = torch.randint(1, V, (U,))
    b, e = rnnt.lattice_logprobs(logits, y)
    ours = -rnnt.forward_score(b.double(), e.double())
    if U == 0:  # torchaudio needs a label; with none, the only path is T blanks
        ref = -torch.log_softmax(logits.double(), -1)[:, 0, 0].sum()
    else:
        ref = AF.rnnt_loss(logits[None], y[None].int(), torch.tensor([T]).int(), torch.tensor([U]).int(),
                           blank=0, reduction="sum")
    assert ours.item() == pytest.approx(ref.item(), rel=1e-5)
    g1, = torch.autograd.grad(ours, logits)
    g2, = torch.autograd.grad(ref, logits)
    assert torch.allclose(g1.float(), g2.float(), atol=1e-4)


def test_batched_loss_uses_each_utterances_own_lengths():
    torch.manual_seed(3)
    D, V = 8, 6
    proj = torch.nn.Linear(D, V)

    def join(e3, d3):
        return proj(torch.tanh(e3 + d3))

    enc = torch.randn(2, 10, D)
    dec = torch.randn(2, 4, D)
    labels = [torch.tensor([1, 2, 3]), torch.tensor([4])]
    lens = torch.tensor([10, 6])
    both = rnnt.rnnt_loss(enc, lens, dec, labels, join, checkpointed=True)
    one = rnnt.rnnt_loss(enc[1:, :6], lens[1:], dec[1:, :2], labels[1:], join, checkpointed=False)
    zero = rnnt.rnnt_loss(enc[:1], lens[:1], dec[:1], labels[:1], join, checkpointed=False)
    assert both.item() == pytest.approx((one.item() + zero.item()) / 2, rel=1e-6)


# -- the run's rules -------------------------------------------------------------------------------------------------
@pytest.mark.parametrize("conds,paused,want", [
    ((900, 1, 80, False), False, None),
    ((120, 1, 80, True), False, "in use"),
    ((900, 2, 80, True), False, "memory pressure warn"),
    ((900, 4, 80, True), False, "memory pressure critical"),
    ((900, 1, 25, False), False, "battery 25%"),
    ((900, 1, 26, False), False, None),
    ((900, 1, 35, False), True, "battery 35%"),      # paused: wait until above 40%
    ((900, 1, 41, False), True, None),
    ((900, 1, 10, True), False, None),               # on AC: battery level doesn't matter
    ((None, None, None, False), False, None),        # unreadable: don't block on a missing reading
])
def test_pause_rules(conds, paused, want):
    got = pause_reason(5, 25, 40, paused, conditions=conds)
    assert (got is None) if want is None else (want in got)


def _split(tmp_path, frames):
    feats = np.zeros((sum(frames), 80), np.float16)
    np.save(tmp_path / "train.feats.npy", feats)
    off = 0
    with open(tmp_path / "train.jsonl", "w") as fh:
        for i, f in enumerate(frames):
            fh.write(json.dumps({"clip": str(i), "offset": off, "frames": f, "tokens": [1]}) + "\n")
            off += f
    return Split(tmp_path, "train")


def test_batches_cover_every_clip_once_and_fit_the_padded_budget(tmp_path):
    rng = np.random.default_rng(4)
    frames = [int(v) for v in rng.integers(100, 2500, 200)] + [5000]   # one clip over budget gets its own batch
    s = _split(tmp_path, frames)
    batches = s.batches(4000, 16)
    seen = sorted(i for b in batches for i in b)
    assert seen == list(range(len(frames)))
    for b in batches:
        assert len(b) <= 16
        assert len(b) == 1 or len(b) * max(frames[i] for i in b) <= 4000


def test_spec_augment_masks_at_most_15_percent_of_time_and_keeps_shape():
    rng = np.random.default_rng(5)
    x = np.ones((1000, 80), np.float32)
    y = spec_augment(x, rng)
    assert y.shape == x.shape and x.min() == 1.0          # input untouched
    rows_zero = (y == 0).all(axis=1).sum()
    assert rows_zero <= 150


def test_decoder_contexts_start_with_no_token_then_blank():
    assert contexts([5, 9]) == [[-1, 0], [0, 5], [5, 9]]
    assert contexts([]) == [[-1, 0]]


def test_edit_distance_and_schedule():
    assert edit_distance("a b c".split(), "a x c d".split()) == 2
    assert edit_distance([], ["a"]) == 1
    assert lr_at(0, 100, 1e-3, 10) == pytest.approx(1e-4)
    assert lr_at(9, 100, 1e-3, 10) == pytest.approx(1e-3)
    assert lr_at(99, 100, 1e-3, 10) == pytest.approx(1e-4)   # floor at 10% of peak


def test_prepare_refuses_the_held_out_test_split(tmp_path):
    from vi_finetune.data import prepare
    with pytest.raises(ValueError, match="held out"):
        prepare(tmp_path, tmp_path / "bpe.model", tmp_path / "out", splits=("train", "test"))


def test_targets_read_numbers_as_words_and_upper_case():
    pytest.importorskip("num2words")
    from vi_finetune.data import target_text
    t = target_text("Năm 2015, giá tăng.")
    assert t == t.upper() and "2015" not in t and "," not in t
