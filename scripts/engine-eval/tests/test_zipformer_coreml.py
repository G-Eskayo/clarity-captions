"""The zipformer's ONNX → MIL translator (#220), op by op against its own numpy reference, and compression. These
compile real Core ML models, so they need coremltools and onnx (the conversion venv) and macOS; elsewhere they skip."""
import platform

import numpy as np
import pytest

# --- the translator ---------------------------------------------------------------------------------------------------

onnx = pytest.importorskip("onnx")
ct = pytest.importorskip("coremltools")
needs_mac = pytest.mark.skipif(platform.system() != "Darwin", reason="Core ML predicts on macOS only")

from onnx import TensorProto, helper, numpy_helper  # noqa: E402

from zipformer_coreml import onnx_mil  # noqa: E402

F, I64, BOOL = TensorProto.FLOAT, TensorProto.INT64, TensorProto.BOOL


def _model(nodes, inputs, outputs, inits=()):
    g = helper.make_graph(nodes, "t", [helper.make_tensor_value_info(n, t, s) for n, t, s in inputs],
                          [helper.make_tensor_value_info(n, t, None) for n, t in outputs],
                          [numpy_helper.from_array(v, n) for n, v in inits])
    return helper.make_model(g, opset_imports=[helper.make_opsetid("", 13)])


def _run_both(m, feeds, atol=1e-4):
    ref = onnx_mil.evaluate(m, feeds)
    shapes = {k: (v.shape, v.dtype) for k, v in feeds.items()}
    prog = onnx_mil.to_program(m, shapes)
    ml = ct.convert(prog, convert_to="mlprogram", compute_precision=ct.precision.FLOAT32,
                    compute_units=ct.ComputeUnit.CPU_ONLY, minimum_deployment_target=ct.target.iOS18)
    got = ml.predict({k: (v.astype(np.int32) if v.dtype.kind in "iu" else v) for k, v in feeds.items()})
    for name, want in ref.items():
        want = np.asarray(want)
        np.testing.assert_allclose(np.asarray(got[name]).reshape(want.shape), want.astype(np.float64), atol=atol,
                                   err_msg=name)
    return ref


rng = np.random.default_rng(0)


@needs_mac
def test_elementwise_and_linear_ops_match_numpy():
    x = rng.standard_normal((1, 6, 8)).astype(np.float32)
    w = rng.standard_normal((8, 5)).astype(np.float32)
    nodes = [helper.make_node("MatMul", ["x", "w"], ["mm"]),
             helper.make_node("Sigmoid", ["mm"], ["s"]),
             helper.make_node("Mul", ["s", "mm"], ["sw"]),
             helper.make_node("Pow", ["sw", "two"], ["sq"]),
             helper.make_node("Abs", ["mm"], ["ab"]),
             helper.make_node("Add", ["ab", "one"], ["ab1"]),
             helper.make_node("Log", ["ab1"], ["lg"]),
             helper.make_node("Neg", ["lg"], ["ng"]),
             helper.make_node("Exp", ["ng"], ["ex"]),
             helper.make_node("Div", ["ex", "two"], ["dv"]),
             helper.make_node("Sub", ["dv", "sq"], ["sb"]),
             helper.make_node("Max", ["sb", "one"], ["mx"]),
             helper.make_node("Tanh", ["mx"], ["y"]),
             helper.make_node("Softmax", ["mm"], ["sm"], axis=-1),
             helper.make_node("ReduceMean", ["mm"], ["rm"], axes=[2], keepdims=1)]
    m = _model(nodes, [("x", F, [1, 6, 8])], [("y", F), ("sm", F), ("rm", F)],
               [("w", w), ("two", np.array(2.0, np.float32)), ("one", np.array(1.0, np.float32))])
    _run_both(m, {"x": x})


@needs_mac
def test_ops_the_vietnamese_alternatives_add_match_numpy():
    # #319: viet-asr's encoder has Greater and Identity, zzasdf's VietASR export ReduceMax; gipformer had none.
    # Run-time inputs on both sides, so they become MIL ops, not folded constants; ties included for Greater.
    x = np.round(rng.standard_normal((1, 6, 8)), 1).astype(np.float32)
    nodes = [helper.make_node("Identity", ["x"], ["xi"]),
             helper.make_node("ReduceMax", ["xi"], ["rmax"], axes=[2], keepdims=1),
             helper.make_node("ReduceMax", ["xi"], ["rmax0"], axes=[1], keepdims=0),
             helper.make_node("Greater", ["xi", "rmax"], ["gt_none"]),
             helper.make_node("Greater", ["xi", "zero"], ["gt"]),
             helper.make_node("Where", ["gt", "xi", "zero"], ["relu"]),
             helper.make_node("Cast", ["gt_none"], ["gt_f"], to=F)]
    m = _model(nodes, [("x", F, [1, 6, 8])], [("rmax", F), ("rmax0", F), ("relu", F), ("gt_f", F)],
               [("zero", np.array(0.0, np.float32))])
    ref = _run_both(m, {"x": x})
    assert not np.asarray(ref["gt_f"]).any()  # nothing is greater than its row's max: ties are not "greater"


@needs_mac
def test_pad_mask_from_max_of_run_time_lengths_uses_the_window_bound():
    # #319 zzasdf's VietASR export builds its padding mask as Range(ReduceMax(x_lens')) >= x_lens'. With x_lens a
    # run-time input that length is unknown, so a fixed-shape graph can't hold it. Batch 1 and a fixed window: the
    # max is at most what the window gives, and the mask must span the window, so ReduceMax takes the bound
    # (x_lens = the window) carried through the same integer arithmetic. The mask itself still reads x_lens.
    T = 20
    nodes = [helper.make_node("Sub", ["lens", "seven"], ["l1"]),
             helper.make_node("Div", ["l1", "two"], ["l2"]),
             helper.make_node("ReduceMax", ["l2"], ["mx"], keepdims=0),
             helper.make_node("Range", ["zero", "mx", "one"], ["rng"]),
             helper.make_node("Unsqueeze", ["l2", "ax1"], ["l3"]),
             helper.make_node("GreaterOrEqual", ["rng", "l3"], ["mask"]),
             helper.make_node("Cast", ["mask"], ["maskf"], to=F),
             helper.make_node("ReduceSum", ["x"], ["xs"], axes=[2], keepdims=0),
             helper.make_node("Add", ["xs", "pad"], ["y"])]
    inits = [("seven", np.array(7, np.int64)), ("two", np.array(2, np.int64)), ("zero", np.array(0, np.int64)),
             ("one", np.array(1, np.int64)), ("ax1", np.array([1], np.int64)), ("pad", np.zeros((1, 1), np.float32))]
    m = _model(nodes, [("x", F, [1, (T - 7) // 2, 3]), ("lens", I64, [1])], [("maskf", F), ("y", F)], inits)
    prog = onnx_mil.to_program(m, {"x": ((1, (T - 7) // 2, 3), np.float32), "lens": ((1,), np.int64)},
                               upper_bounds={"lens": np.array([T], np.int64)})
    ml = ct.convert(prog, convert_to="mlprogram", compute_precision=ct.precision.FLOAT32,
                    compute_units=ct.ComputeUnit.CPU_ONLY, minimum_deployment_target=ct.target.iOS18)
    x = rng.standard_normal((1, (T - 7) // 2, 3)).astype(np.float32)
    for n in (T, 15, 9):
        got = np.asarray(ml.predict({"x": x, "lens": np.array([n], np.int32)})["maskf"]).ravel()
        want = (np.arange((T - 7) // 2) >= (n - 7) // 2).astype(np.float32)
        np.testing.assert_array_equal(got, want, err_msg=f"x_lens {n}")
    with pytest.raises(onnx_mil.Unsupported, match="Range"):  # without the bound it is refused, not guessed
        onnx_mil.to_program(m, {"x": ((1, (T - 7) // 2, 3), np.float32), "lens": ((1,), np.int64)})


@needs_mac
def test_shape_arithmetic_folds_to_constants_and_reshapes_transpose_slice_work():
    x = rng.standard_normal((4, 1, 12)).astype(np.float32)
    nodes = [helper.make_node("Shape", ["x"], ["shp"]),
             helper.make_node("Gather", ["shp", "zero"], ["t"], axis=0),
             helper.make_node("Unsqueeze", ["t", "ax0"], ["t1"]),
             helper.make_node("Concat", ["t1", "three", "four"], ["newshape"], axis=0),
             helper.make_node("Reshape", ["x", "newshape"], ["r"]),
             helper.make_node("Transpose", ["r"], ["tr"], perm=[1, 0, 2]),
             helper.make_node("Slice", ["tr", "s_start", "s_end", "s_axes"], ["sl"]),
             helper.make_node("Slice", ["tr", "r_start", "r_end", "r_axes", "r_steps"], ["rev"]),
             helper.make_node("Squeeze", ["sl", "ax0"], ["sq"]),
             helper.make_node("Tile", ["sq", "reps"], ["tl"]),
             helper.make_node("Expand", ["x", "eshape"], ["ex"])]
    i64 = lambda *v: np.array(v, np.int64)  # noqa: E731
    m = _model(nodes, [("x", F, [4, 1, 12])], [("tr", F), ("sl", F), ("rev", F), ("tl", F), ("ex", F)],
               [("zero", np.array(0, np.int64)), ("ax0", i64(0)), ("three", i64(3)), ("four", i64(4)),
                ("s_start", i64(1, 1)), ("s_end", i64(2, 9223372036854775807)), ("s_axes", i64(0, 2)),
                ("r_start", i64(-1)), ("r_end", i64(-9223372036854775807)), ("r_axes", i64(1)), ("r_steps", i64(-1)),
                ("reps", i64(2, 1)), ("eshape", i64(2, 4, 3, 12))])
    _run_both(m, {"x": x})


@needs_mac
def test_integer_masks_where_cast_and_gathers_match_numpy():
    lens = np.array([5], np.int64)
    x = rng.standard_normal((1, 8, 3)).astype(np.float32)
    nodes = [helper.make_node("Range", ["r0", "r8", "r1"], ["rng"]),
             helper.make_node("Unsqueeze", ["lens", "ax1"], ["l2"]),
             helper.make_node("LessOrEqual", ["l2", "rng"], ["le"]),
             helper.make_node("Cast", ["le"], ["lei"], to=6),
             helper.make_node("Add", ["lens", "r8"], ["newlens"]),
             helper.make_node("Div", ["newlens", "r2"], ["half"]),
             helper.make_node("Equal", ["lei", "r1i"], ["eq"]),
             helper.make_node("Unsqueeze", ["eq", "ax2"], ["eq3"]),
             helper.make_node("Where", ["eq3", "neg", "x"], ["masked"]),
             helper.make_node("GatherElements", ["x", "gidx"], ["ge"], axis=1),
             helper.make_node("Gather", ["x", "gi"], ["g"], axis=1),
             helper.make_node("ReduceSum", ["x"], ["rs"], keepdims=0)]
    m = _model(nodes, [("x", F, [1, 8, 3]), ("lens", I64, [1])],
               [("lei", TensorProto.INT32), ("half", I64), ("masked", F), ("ge", F), ("g", F), ("rs", F)],
               [("r0", np.array(0, np.int64)), ("r8", np.array(8, np.int64)), ("r1", np.array(1, np.int64)),
                ("r2", np.array(2, np.int64)), ("r1i", np.array(1, np.int32)), ("ax1", np.array([1], np.int64)),
                ("ax2", np.array([2], np.int64)), ("neg", np.array(-1000.0, np.float32)),
                ("gidx", rng.integers(0, 8, (1, 4, 3)).astype(np.int64)), ("gi", np.array([7, 0, -1], np.int64))])
    _run_both(m, {"x": x, "lens": lens})


@needs_mac
def test_grouped_and_pointwise_convs_gemm_and_embedding_match_numpy():
    x = rng.standard_normal((1, 6, 20)).astype(np.float32)
    x2 = rng.standard_normal((1, 2, 9, 7)).astype(np.float32)
    y = np.array([[-1, 3]], np.int64)
    emb = rng.standard_normal((10, 4)).astype(np.float32)
    nodes = [helper.make_node("Conv", ["x", "dw", "db"], ["c1"], group=6, kernel_shape=[5], pads=[4, 0]),
             helper.make_node("Conv", ["x2", "w2", "b2"], ["c2"], kernel_shape=[3, 3], strides=[2, 1],
                              pads=[0, 1, 0, 1]),
             helper.make_node("Clip", ["y", "zero"], ["yc"]),
             helper.make_node("Gather", ["emb", "yc"], ["e"], axis=0),
             helper.make_node("GreaterOrEqual", ["y", "zero"], ["ok"]),
             helper.make_node("Cast", ["ok"], ["okf"], to=1),
             helper.make_node("Unsqueeze", ["okf", "ax2"], ["ok3"]),
             helper.make_node("Mul", ["e", "ok3"], ["em"]),
             helper.make_node("Relu", ["em"], ["er"]),
             helper.make_node("Reshape", ["er", "flat"], ["ef"]),
             helper.make_node("Gemm", ["ef", "gw", "gb"], ["gm"], transB=1)]
    m = _model(nodes, [("x", F, [1, 6, 20]), ("x2", F, [1, 2, 9, 7]), ("y", I64, [1, 2])],
               [("c1", F), ("c2", F), ("gm", F)],
               [("dw", rng.standard_normal((6, 1, 5)).astype(np.float32)), ("db", rng.standard_normal(6).astype(np.float32)),
                ("w2", rng.standard_normal((3, 2, 3, 3)).astype(np.float32)),
                ("b2", rng.standard_normal(3).astype(np.float32)), ("zero", np.array(0, np.int64)), ("emb", emb),
                ("ax2", np.array([2], np.int64)), ("flat", np.array([1, 8], np.int64)),
                ("gw", rng.standard_normal((5, 8)).astype(np.float32)), ("gb", rng.standard_normal(5).astype(np.float32))])
    ref = _run_both(m, {"x": x, "x2": x2, "y": y})
    assert ref["c1"].shape == (1, 6, 20) and ref["c2"].shape == (1, 3, 4, 7)


@needs_mac
def test_sign_matches_numpy():
    x = np.array([[-2.5, 0.0, 3.0, -0.1]], np.float32)
    m = _model([helper.make_node("Sign", ["x"], ["y"])], [("x", F, [1, 4])], [("y", F)])
    ref = _run_both(m, {"x": x})
    np.testing.assert_array_equal(ref["y"], [[-1, 0, 1, -1]])


@needs_mac
def test_trig_and_scatter_nd_fold_to_constants():
    """Atan, Sin, Cos and ScatterND appear only in the export's positional-encoding branch, on constants (#319)."""
    c = np.linspace(-2, 2, 8, dtype=np.float32).reshape(1, 8)
    x = rng.standard_normal((1, 8)).astype(np.float32)
    nodes = [helper.make_node("Atan", ["c"], ["at"]), helper.make_node("Sin", ["at"], ["s"]),
             helper.make_node("Cos", ["c"], ["co"]), helper.make_node("Add", ["s", "co"], ["sc"]),
             helper.make_node("ScatterND", ["sc", "idx", "upd"], ["sn"]),
             helper.make_node("Add", ["x", "sn"], ["y"])]
    m = _model(nodes, [("x", F, [1, 8])], [("y", F)],
               [("c", c), ("idx", np.array([[0, 1], [0, 6]], np.int64)), ("upd", np.array([10.0, -10.0], np.float32))])
    ref = _run_both(m, {"x": x})
    want = np.sin(np.arctan(c)) + np.cos(c)
    want[0, 1], want[0, 6] = 10.0, -10.0
    np.testing.assert_allclose(ref["y"], x + want, rtol=1e-5)
    prog = onnx_mil.to_program(m, {"x": ((1, 8), np.float32)})
    assert [o.op_type for f in prog.functions.values() for o in f.operations if o.op_type != "const"] == ["add",
                                                                                                         "identity"]


@needs_mac
def test_gather_on_a_run_time_bool_mask():
    """The gipformer's padding mask (x_lens is an input) is a bool tensor that is then gathered (#319)."""
    x = rng.standard_normal((1, 6)).astype(np.float32)
    lens = np.array([4], np.int64)
    nodes = [helper.make_node("GreaterOrEqual", ["pos", "lens"], ["pad"]),          # (1, 6) bool, live
             helper.make_node("Gather", ["pad", "zero"], ["row"], axis=0),          # (6,) bool
             helper.make_node("Gather", ["pad", "cols"], ["some"], axis=1),         # (1, 3) bool
             helper.make_node("Where", ["row", "zf", "x"], ["y"]),
             helper.make_node("Cast", ["some"], ["z"], to=F),
             helper.make_node("Sub", ["lens", "one_i"], ["last"]),                # a run-time index
             helper.make_node("Gather", ["mask_c", "last"], ["w"], axis=1),       # into a constant bool mask
             helper.make_node("Cast", ["w"], ["wf"], to=F),
             helper.make_node("Slice", ["pad", "r_start", "r_end", "r_axes", "r_steps"], ["rev"]),  # flip: a gather
             helper.make_node("Cast", ["rev"], ["revf"], to=F)]
    m = _model(nodes, [("x", F, [1, 6]), ("lens", I64, [1])], [("y", F), ("z", F), ("wf", F), ("revf", F)],
               [("pos", np.arange(6, dtype=np.int64).reshape(1, 6)), ("zero", np.array(0, np.int64)),
                ("cols", np.array([0, 4, 5], np.int64)), ("zf", np.array(0.0, np.float32)),
                ("one_i", np.array([1], np.int64)), ("mask_c", np.array([[True, False, True, True, False, True]])),
                ("r_start", np.array([-1], np.int64)), ("r_end", np.array([-100], np.int64)),
                ("r_axes", np.array([1], np.int64)), ("r_steps", np.array([-1], np.int64))])
    ref = _run_both(m, {"x": x, "lens": lens})
    np.testing.assert_allclose(ref["y"], np.where(np.arange(6) >= 4, 0.0, x)[None][0])
    np.testing.assert_array_equal(ref["z"], [[0, 1, 1]])
    np.testing.assert_array_equal(ref["wf"], [[1]])
    np.testing.assert_array_equal(ref["revf"], [[1, 1, 0, 0, 0, 0]])


@needs_mac
def test_expand_to_zero_rows_then_concat_is_a_no_op():
    """Each gipformer downsampler pads the time axis with copies of the last frame, (ds - T % ds) % ds of them; at a
    T that already divides, that is an Expand to 0 rows, and the Concat must leave x as it is (#319)."""
    x = rng.standard_normal((3, 1, 4)).astype(np.float32)
    nodes = [helper.make_node("Slice", ["x", "m1", "big", "zero"], ["last"]),
             helper.make_node("Expand", ["last", "shape0"], ["pad"]),
             helper.make_node("Concat", ["x", "pad"], ["y"], axis=0)]
    m = _model(nodes, [("x", F, [3, 1, 4])], [("y", F)],
               [("m1", np.array([-1], np.int64)), ("big", np.array([2**62], np.int64)),
                ("zero", np.array([0], np.int64)), ("shape0", np.array([0, 1, 4], np.int64))])
    ref = _run_both(m, {"x": x})
    np.testing.assert_array_equal(ref["y"], x)


def _rel_shift_model(heads, t):
    """The zipformer's relative-position shift: out[r, j] = x[r, (t - 1 - r % t) + j], a GatherElements whose index
    is a constant (heads * t, t) tensor. Stored, the gipformer's came to about 25 MB per build (#319)."""
    r = np.arange(heads * t)[:, None]
    idx = (t - 1 - r % t) + np.arange(t)[None, :]
    m = _model([helper.make_node("GatherElements", ["x", "idx"], ["y"], axis=1)], [("x", F, [heads * t, 2 * t - 1])],
               [("y", F)], [("idx", idx.astype(np.int64))])
    return m, idx


@needs_mac
def test_a_constant_index_that_steps_by_one_along_its_last_axis_matches_numpy():
    m, idx = _rel_shift_model(3, 70)
    x = rng.standard_normal((210, 139)).astype(np.float32)
    ref = _run_both(m, {"x": x})
    np.testing.assert_array_equal(ref["y"], np.take_along_axis(x, idx, axis=1))


def test_a_constant_index_that_steps_along_its_last_axis_is_built_at_run_time_not_stored():
    m, idx = _rel_shift_model(3, 70)
    prog = onnx_mil.to_program(m, {"x": ((210, 139), np.float32)})
    biggest = max(np.size(o.outputs[0].val) for f in prog.functions.values() for o in f.operations
                  if o.op_type == "const" and o.outputs[0].val is not None)
    assert biggest <= idx.shape[0], "only the per-row offsets are stored, not the whole index"
    # and coremltools' own constant folding (which the fp16 weights need) must not store it again
    from zipformer_coreml import convert as zc
    ml = zc._convert(prog, "fp16")
    stored = max(np.size(o.outputs[0].val) for f in ml._mil_program.functions.values() for o in f.operations
                 if o.op_type == "const" and o.outputs[0].val is not None)
    assert stored <= idx.shape[0]


@needs_mac
def test_an_irregular_constant_index_is_still_stored_and_correct():
    idx = rng.integers(0, 9, (4, 80)).astype(np.int64)
    m = _model([helper.make_node("GatherElements", ["x", "idx"], ["y"], axis=1)], [("x", F, [4, 9])], [("y", F)],
               [("idx", idx)])
    x = rng.standard_normal((4, 9)).astype(np.float32)
    np.testing.assert_array_equal(_run_both(m, {"x": x})["y"], np.take_along_axis(x, idx, axis=1))


def _if_model(threshold):
    """y = If(Shape(x)[1] >= threshold, x + one, x * two): the branches read x and `one` / `two` from the outer graph,
    as the gipformer export's positional-encoding Ifs do (#319)."""
    then_g = helper.make_graph([helper.make_node("Add", ["x", "one"], ["t_out"])], "then", [],
                               [helper.make_tensor_value_info("t_out", F, None)])
    else_g = helper.make_graph([helper.make_node("Mul", ["x", "two"], ["e_out"])], "else", [],
                               [helper.make_tensor_value_info("e_out", F, None)])
    nodes = [helper.make_node("Shape", ["x"], ["shp"]),
             helper.make_node("Gather", ["shp", "one_i"], ["t"], axis=0),
             helper.make_node("GreaterOrEqual", ["t", "thr"], ["cond"]),
             helper.make_node("If", ["cond"], ["y"], then_branch=then_g, else_branch=else_g)]
    return _model(nodes, [("x", F, [1, 6])], [("y", F)],
                  [("one", np.array(1.0, np.float32)), ("two", np.array(2.0, np.float32)),
                   ("one_i", np.array(1, np.int64)), ("thr", np.array(threshold, np.int64))])


@needs_mac
@pytest.mark.parametrize("threshold, branch", [(5, "then"), (7, "else")])
def test_if_on_a_shape_condition_inlines_the_chosen_branch(threshold, branch):
    x = rng.standard_normal((1, 6)).astype(np.float32)
    ref = _run_both(_if_model(threshold), {"x": x})
    np.testing.assert_allclose(ref["y"], x + 1 if branch == "then" else x * 2, rtol=1e-6)


def test_if_inlines_no_op_of_the_branch_not_taken():
    prog = onnx_mil.to_program(_if_model(5), {"x": ((1, 6), np.float32)})
    ops = [o.op_type for f in prog.functions.values() for o in f.operations]
    assert "add" in ops and "mul" not in ops


def test_if_on_a_run_time_condition_is_refused():
    then_g = helper.make_graph([helper.make_node("Identity", ["x"], ["t_out"])], "then", [],
                               [helper.make_tensor_value_info("t_out", F, None)])
    m = _model([helper.make_node("If", ["c"], ["y"], then_branch=then_g, else_branch=then_g)],
               [("x", F, [2]), ("c", BOOL, [1])], [("y", F)])
    with pytest.raises(onnx_mil.Unsupported, match="If"):
        onnx_mil.to_program(m, {"x": ((2,), np.float32), "c": ((1,), np.int32)})


def test_an_unknown_op_on_a_live_tensor_is_named():
    m = _model([helper.make_node("Erf", ["x"], ["y"])], [("x", F, [2])], [("y", F)])
    with pytest.raises(onnx_mil.Unsupported, match="Erf"):
        onnx_mil.to_program(m, {"x": ((2,), np.float32)})


@needs_mac
def test_compression_leaves_the_2d_front_end_at_full_precision():
    """At 4 and 2 bits a compressed front end silenced the encoder (#220); compression must skip it."""
    from zipformer_coreml import convert as zc
    nodes = [helper.make_node("Conv", ["x", "w2"], ["c2"], kernel_shape=[3, 3], pads=[1, 1, 1, 1]),
             helper.make_node("Reshape", ["c2", "flat"], ["f"]),
             helper.make_node("MatMul", ["f", "w"], ["y"])]
    m = _model(nodes, [("x", F, [1, 1, 8, 8])], [("y", F)],
               [("w2", rng.standard_normal((64, 1, 3, 3)).astype(np.float32)), ("flat", np.array([1, 4096], np.int64)),
                ("w", rng.standard_normal((4096, 32)).astype(np.float32))])
    base = zc._convert(onnx_mil.to_program(m, {"x": ((1, 1, 8, 8), np.float32)}), "fp16")
    assert zc.front_end_ops(base) == [o.name for f in base._mil_program.functions.values() for o in f.operations
                                       if o.op_type == "conv"]
    pal = zc.compress(base, "pal4")
    ops = [o.op_type for f in pal._mil_program.functions.values() for o in f.operations]
    assert ops.count("constexpr_lut_to_dense") == 1, "only the linear weight is palettized"
