"""The ops the NeMo FastConformer ONNX export needs on top of the zipformer's (#320): LayerNormalization, Pad, Split,
Less, And, Not, LogSoftmax. Each numpy reference is checked against ONNX Runtime (the spec as run), and each MIL
translation against that numpy reference on Core ML. Needs the conversion venv (coremltools, onnx, onnxruntime) and
macOS; elsewhere it skips."""
import platform

import numpy as np
import pytest

onnx = pytest.importorskip("onnx")
ct = pytest.importorskip("coremltools")
ort = pytest.importorskip("onnxruntime")
needs_mac = pytest.mark.skipif(platform.system() != "Darwin", reason="Core ML predicts on macOS only")

from onnx import TensorProto, helper, numpy_helper  # noqa: E402

from zipformer_coreml import onnx_mil  # noqa: E402

F, I64, BOOL = TensorProto.FLOAT, TensorProto.INT64, TensorProto.BOOL
rng = np.random.default_rng(320)


def _model(nodes, inputs, outputs, inits=(), opset=17):
    g = helper.make_graph(nodes, "t", [helper.make_tensor_value_info(n, t, s) for n, t, s in inputs],
                          [helper.make_tensor_value_info(n, t, None) for n, t in outputs],
                          [numpy_helper.from_array(v, n) for n, v in inits])
    return helper.make_model(g, opset_imports=[helper.make_opsetid("", opset)])


def _ort(m, feeds):
    s = ort.InferenceSession(m.SerializeToString(), providers=["CPUExecutionProvider"])
    return dict(zip([o.name for o in s.get_outputs()], s.run(None, feeds)))


def _check(m, feeds, atol=1e-4, mil=True):
    """numpy reference == ONNX Runtime, then (optionally) Core ML == numpy reference."""
    ref = onnx_mil.evaluate(m, feeds)
    want = _ort(m, feeds)
    for name, w in want.items():
        assert np.shape(ref[name]) == np.shape(w), name
        np.testing.assert_allclose(np.asarray(ref[name], np.float64), np.asarray(w, np.float64), atol=atol,
                                   err_msg=f"numpy vs ORT: {name}")
    if not mil:
        return ref
    prog = onnx_mil.to_program(m, {k: (v.shape, v.dtype) for k, v in feeds.items()})
    ml = ct.convert(prog, convert_to="mlprogram", compute_precision=ct.precision.FLOAT32,
                    compute_units=ct.ComputeUnit.CPU_ONLY, minimum_deployment_target=ct.target.iOS18)
    got = ml.predict({k: (v.astype(np.int32) if v.dtype.kind in "iu" else v) for k, v in feeds.items()})
    for name, w in want.items():
        np.testing.assert_allclose(np.asarray(got[name], np.float64).reshape(np.shape(w)),
                                   np.asarray(w, np.float64), atol=atol, err_msg=f"Core ML vs ORT: {name}")
    return ref


@needs_mac
def test_layer_normalization_last_axis_with_scale_and_bias():
    x = (rng.standard_normal((1, 7, 16)) * 3 + 2).astype(np.float32)
    g = rng.standard_normal(16).astype(np.float32)
    b = rng.standard_normal(16).astype(np.float32)
    m = _model([helper.make_node("LayerNormalization", ["x", "g", "b"], ["y"], axis=-1, epsilon=1e-5)],
               [("x", F, [1, 7, 16])], [("y", F)], [("g", g), ("b", b)])
    _check(m, {"x": x})


@needs_mac
def test_layer_normalization_without_bias_and_positive_axis():
    x = rng.standard_normal((2, 3, 8)).astype(np.float32)
    g = rng.standard_normal(8).astype(np.float32)
    m = _model([helper.make_node("LayerNormalization", ["x", "g"], ["y"], axis=2, epsilon=1e-3)],
               [("x", F, [2, 3, 8])], [("y", F)], [("g", g)])
    _check(m, {"x": x})


@needs_mac
def test_layer_normalization_over_two_trailing_axes():
    x = rng.standard_normal((2, 3, 4, 5)).astype(np.float32)
    g = rng.standard_normal((4, 5)).astype(np.float32)
    b = rng.standard_normal((4, 5)).astype(np.float32)
    m = _model([helper.make_node("LayerNormalization", ["x", "g", "b"], ["y"], axis=-2)],
               [("x", F, [2, 3, 4, 5])], [("y", F)], [("g", g), ("b", b)])
    _check(m, {"x": x})


@needs_mac
def test_pad_constant_mode_asymmetric_and_with_value():
    # FastConformer pads the depthwise conv's time axis (and the relative-position shift) like this.
    x = rng.standard_normal((1, 4, 6)).astype(np.float32)
    pads = np.array([0, 0, 2, 0, 1, 3], np.int64)  # begin per axis, then end per axis
    m = _model([helper.make_node("Pad", ["x", "pads", "v"], ["y"], mode="constant"),
                helper.make_node("Pad", ["x", "pads"], ["z"])],
               [("x", F, [1, 4, 6])], [("y", F), ("z", F)], [("pads", pads), ("v", np.array(-1.5, np.float32))])
    _check(m, {"x": x})


@needs_mac
def test_pad_with_negative_pads_crops():
    x = rng.standard_normal((1, 3, 9)).astype(np.float32)
    m = _model([helper.make_node("Pad", ["x", "pads"], ["y"])], [("x", F, [1, 3, 9])], [("y", F)],
               [("pads", np.array([0, 0, -2, 0, 1, 1], np.int64))])
    _check(m, {"x": x})


def test_pad_rejects_modes_it_does_not_translate():
    x = rng.standard_normal((1, 3, 4)).astype(np.float32)
    m = _model([helper.make_node("Pad", ["x", "pads"], ["y"], mode="reflect")], [("x", F, [1, 3, 4])], [("y", F)],
               [("pads", np.array([0, 0, 1, 0, 0, 1], np.int64))])
    with pytest.raises(onnx_mil.Unsupported):
        onnx_mil.evaluate(m, {"x": x})


@needs_mac
def test_split_with_sizes_has_several_outputs():
    # The GLU in every conformer conv module splits channels in two; the feed-forward split is uneven elsewhere.
    x = rng.standard_normal((1, 10, 5)).astype(np.float32)
    m = _model([helper.make_node("Split", ["x", "sizes"], ["a", "b", "c"], axis=1),
                helper.make_node("Sigmoid", ["b"], ["sb"]),
                helper.make_node("Mul", ["a", "c"], ["ac"])],
               [("x", F, [1, 10, 5])], [("ac", F), ("sb", F)], [("sizes", np.array([3, 4, 3], np.int64))])
    _check(m, {"x": x})


@needs_mac
def test_split_equal_parts_without_sizes_negative_axis():
    x = rng.standard_normal((1, 6, 8)).astype(np.float32)
    m = _model([helper.make_node("Split", ["x"], ["a", "b"], axis=-1),
                helper.make_node("Sub", ["a", "b"], ["y"])], [("x", F, [1, 6, 8])], [("y", F)])
    _check(m, {"x": x})


@needs_mac
def test_split_whose_outputs_are_all_returned():
    x = rng.standard_normal((2, 4)).astype(np.float32)
    m = _model([helper.make_node("Split", ["x"], ["a", "b"], axis=1)], [("x", F, [2, 4])], [("a", F), ("b", F)])
    _check(m, {"x": x})


@needs_mac
def test_less_and_not_build_a_mask_used_by_where():
    # The attention and conv padding masks: Less(Range, length) → Not → And → Where(mask, -10000, scores).
    x = rng.standard_normal((1, 6)).astype(np.float32)
    lim = np.array([[0.2]], np.float32)
    m = _model([helper.make_node("Less", ["x", "lim"], ["lt"]),
                helper.make_node("Less", ["neg1", "x"], ["gt"]),
                helper.make_node("And", ["lt", "gt"], ["both"]),
                helper.make_node("Not", ["both"], ["mask"]),
                helper.make_node("Where", ["mask", "big", "x"], ["y"])],
               [("x", F, [1, 6])], [("y", F)],
               [("lim", lim), ("neg1", np.array(-1.0, np.float32)), ("big", np.array(-1e4, np.float32))])
    _check(m, {"x": x})


def test_less_and_not_fold_on_integer_constants():
    # With fixed shapes the length mask is all shape arithmetic: it must fold in numpy, never reach MIL.
    r = np.arange(5, dtype=np.int64)
    m = _model([helper.make_node("Less", ["r", "n"], ["lt"]), helper.make_node("Not", ["lt"], ["nt"]),
                helper.make_node("And", ["nt", "t"], ["y"])],
               [("r", I64, [5])], [("y", BOOL)], [("n", np.array(3, np.int64)), ("t", np.ones(5, bool))])
    _check(m, {"r": r}, mil=False)


@needs_mac
def test_log_softmax_matches_and_is_stable_on_large_logits():
    x = (rng.standard_normal((1, 5, 1025)) * 30).astype(np.float32)
    x[0, 0, 0] = 500.0
    m = _model([helper.make_node("LogSoftmax", ["x"], ["y"], axis=-1)], [("x", F, [1, 5, 1025])], [("y", F)])
    ref = _check(m, {"x": x}, atol=1e-3)
    assert np.all(np.isfinite(ref["y"]))


def test_log_softmax_on_a_middle_axis_in_numpy():
    x = rng.standard_normal((2, 3, 4)).astype(np.float32)
    m = _model([helper.make_node("LogSoftmax", ["x"], ["y"], axis=1)], [("x", F, [2, 3, 4])], [("y", F)])
    _check(m, {"x": x}, mil=False)


@needs_mac
def test_to_program_folds_a_fixed_input_given_as_a_constant():
    # The encoder's `length` input is fixed for a fixed window: given as a constant, its mask arithmetic folds away
    # and the Core ML model takes only the features.
    x = rng.standard_normal((1, 6)).astype(np.float32)
    m = _model([helper.make_node("Range", ["zero", "six", "one"], ["r"]),
                helper.make_node("Less", ["r", "length"], ["valid"]),
                helper.make_node("Where", ["valid", "x", "zf"], ["y"])],
               [("x", F, [1, 6]), ("length", I64, [])], [("y", F)],
               [("zero", np.array(0, np.int64)), ("six", np.array(6, np.int64)), ("one", np.array(1, np.int64)),
                ("zf", np.array(0.0, np.float32))])
    length = np.array(4, np.int64)
    want = _ort(m, {"x": x, "length": length})["y"]
    prog = onnx_mil.to_program(m, {"x": (x.shape, x.dtype)}, constants={"length": length})
    ml = ct.convert(prog, convert_to="mlprogram", compute_precision=ct.precision.FLOAT32,
                    compute_units=ct.ComputeUnit.CPU_ONLY, minimum_deployment_target=ct.target.iOS18)
    assert [i.name for i in ml.get_spec().description.input] == ["x"]
    np.testing.assert_allclose(ml.predict({"x": x})["y"].reshape(want.shape), want, atol=1e-6)


# --- #428: IndicConformer's export also has Floor (the subsampled length) and Sqrt (its layer norms, unfused) ---

@needs_mac
def test_floor_on_run_time_floats_including_negatives_and_exact_halves():
    x = np.array([[-2.5, -1.0, -0.5, 0.0, 0.49, 0.5, 1.0, 2.999, 1e6 + 0.5]], np.float32)
    m = _model([helper.make_node("Floor", ["x"], ["y"])], [("x", F, list(x.shape))], [("y", F)])
    ref = _check(m, {"x": x})
    np.testing.assert_array_equal(ref["y"], np.floor(x))


@needs_mac
def test_floor_in_a_subsampled_length_chain_as_nemo_exports_it():
    # NeMo's calc_length: floor((L + 2*pad - k) / stride + 1), three times, cast back to int64.
    nodes, prev = [helper.make_node("Cast", ["length"], ["l0"], to=F)], "l0"
    inits = [("two", np.array(2.0, np.float32)), ("minus1", np.array(-1.0, np.float32)), ("one", np.array(1.0, np.float32))]
    for k in range(3):
        nodes += [helper.make_node("Add", [prev, "minus1"], [f"a{k}"]),
                  helper.make_node("Div", [f"a{k}", "two"], [f"d{k}"]),
                  helper.make_node("Add", [f"d{k}", "one"], [f"p{k}"]),
                  helper.make_node("Floor", [f"p{k}"], [f"f{k}"])]
        prev = f"f{k}"
    nodes.append(helper.make_node("Cast", [prev], ["out"], to=I64))
    m = _model(nodes, [("length", I64, [1])], [("out", I64)], inits)
    for L in (1, 2, 7, 8, 9, 101, 1500, 2999, 3000):
        ref = _check(m, {"length": np.array([L], np.int64)})
        n = L
        for _ in range(3):
            n = (n - 1) // 2 + 1
        assert int(np.asarray(ref["out"]).ravel()[0]) == n, L


@needs_mac
def test_sqrt_matches_on_positive_values_and_zero():
    x = np.abs(rng.standard_normal((2, 5)).astype(np.float32)) * 10
    x[0, 0] = 0.0
    m = _model([helper.make_node("Sqrt", ["x"], ["y"])], [("x", F, list(x.shape))], [("y", F)])
    _check(m, {"x": x})


def test_floor_and_sqrt_fold_on_constants():
    m = _model([helper.make_node("Floor", ["c"], ["f"]), helper.make_node("Sqrt", ["c2"], ["s"])], [], [("f", F), ("s", F)],
               [("c", np.array([1.5, -1.5], np.float32)), ("c2", np.array([4.0, 9.0], np.float32))])
    ref = onnx_mil.evaluate(m, {})
    np.testing.assert_array_equal(ref["f"], [1.0, -2.0])
    np.testing.assert_array_equal(ref["s"], [2.0, 3.0])
