"""Undoing onnxruntime's dynamic int8 quantization as data (#319): an int8-only export (viet-asr) becomes an fp32 graph
our translator reads, with the weights the int8 export carries. Tries to break it: per-tensor and per-column weight
scales, nonzero zero points, a quantized embedding read through Gather, and dead nodes left behind."""
import numpy as np
import pytest

onnx = pytest.importorskip("onnx")

from onnx import TensorProto, helper, numpy_helper  # noqa: E402

from zipformer_coreml import dequantize, onnx_mil  # noqa: E402

F, I64, I8 = TensorProto.FLOAT, TensorProto.INT64, TensorProto.INT8
rng = np.random.default_rng(1)


def _ort_dynamic_matmul(x: str, w_q: np.ndarray, w_scale: np.ndarray, w_zp: np.ndarray, out: str, tag: str):
    """The nodes and initializers quantize_dynamic emits for one MatMul (x fp32, W int8)."""
    nodes = [helper.make_node("DynamicQuantizeLinear", [x], [f"{tag}_xq", f"{tag}_xs", f"{tag}_xzp"]),
             helper.make_node("MatMulInteger", [f"{tag}_xq", f"{tag}_wq", f"{tag}_xzp", f"{tag}_wzp"], [f"{tag}_mmi"]),
             helper.make_node("Cast", [f"{tag}_mmi"], [f"{tag}_cast"], to=F),
             helper.make_node("Mul", [f"{tag}_xs", f"{tag}_ws"], [f"{tag}_scales"]),
             helper.make_node("Mul", [f"{tag}_cast", f"{tag}_scales"], [out])]
    inits = [numpy_helper.from_array(w_q, f"{tag}_wq"), numpy_helper.from_array(w_scale, f"{tag}_ws"),
             numpy_helper.from_array(w_zp, f"{tag}_wzp")]
    return nodes, inits


def _graph():
    w1 = rng.integers(-127, 128, (6, 5)).astype(np.int8)
    s1, z1 = np.array(0.02, np.float32), np.array(0, np.int8)
    w2 = rng.integers(-127, 128, (5, 4)).astype(np.int8)
    s2, z2 = np.full((4,), 0.03, np.float32) * np.arange(1, 5, dtype=np.float32), np.array(3, np.int8)
    emb = rng.integers(-127, 128, (10, 6)).astype(np.int8)
    es, ez = np.array(0.05, np.float32), np.array(-2, np.int8)
    n1, i1 = _ort_dynamic_matmul("e", w1, s1, z1, "h", "a")
    n2, i2 = _ort_dynamic_matmul("h", w2, s2, z2, "y", "b")
    nodes = [helper.make_node("Gather", ["emb_q", "ids"], ["e_q"], axis=0),
             helper.make_node("DequantizeLinear", ["e_q", "emb_s", "emb_zp"], ["e"])] + n1 + n2
    inits = i1 + i2 + [numpy_helper.from_array(emb, "emb_q"), numpy_helper.from_array(es, "emb_s"),
                       numpy_helper.from_array(ez, "emb_zp")]
    g = helper.make_graph(nodes, "q", [helper.make_tensor_value_info("ids", I64, [3])],
                          [helper.make_tensor_value_info("y", F, None)], inits)
    m = helper.make_model(g, opset_imports=[helper.make_opsetid("", 13)])
    want = {"W1": (w1.astype(np.float32) - z1) * s1, "W2": (w2.astype(np.float32) - z2) * s2,
            "E": (emb.astype(np.float32) - ez) * es}
    return m, want


def test_rewrite_leaves_no_integer_ops_and_computes_the_dequantized_float_graph():
    m, w = _graph()
    out = dequantize.dequantize(m)
    ops = {n.op_type for n in out.graph.node}
    assert ops.isdisjoint({"DynamicQuantizeLinear", "MatMulInteger", "DequantizeLinear", "Cast"}), ops
    assert ops == {"Gather", "MatMul"}  # the scale Muls and quantizers are dead and pruned
    ids = np.array([0, 7, 3], np.int64)
    got = onnx_mil.evaluate(out, {"ids": ids})["y"]
    want = (w["E"][ids] @ w["W1"]) @ w["W2"]
    np.testing.assert_allclose(got, want, rtol=1e-5, atol=1e-5)


def test_float_graph_is_unchanged_and_unknown_quantized_patterns_are_refused():
    m, _ = _graph()
    once = dequantize.dequantize(m)
    assert dequantize.dequantize(once).SerializeToString() == once.SerializeToString()
    # a MatMulInteger whose weight is a run-time tensor cannot be folded: refuse rather than guess
    bad = helper.make_graph(
        [helper.make_node("DynamicQuantizeLinear", ["x"], ["xq", "xs", "xz"]),
         helper.make_node("MatMulInteger", ["xq", "xq", "xz", "xz"], ["m"]),
         helper.make_node("Cast", ["m"], ["y"], to=F)], "b",
        [helper.make_tensor_value_info("x", F, [2, 2])], [helper.make_tensor_value_info("y", F, None)])
    with pytest.raises(ValueError, match="MatMulInteger"):
        dequantize.dequantize(helper.make_model(bad, opset_imports=[helper.make_opsetid("", 13)]))


def test_pruning_keeps_what_an_if_branch_reads_from_the_outer_graph():
    # The zipformer's six If nodes read outer tensors inside their branches (a Constant above them); pruning by the
    # If's own inputs alone dropped it and onnxruntime refused the graph.
    m, w = _graph()
    g = m.graph
    branch = lambda name: helper.make_graph(  # noqa: E731
        [helper.make_node("Add", ["y", "outer_c"], [name])], name, [], [helper.make_tensor_value_info(name, F, None)])
    g.node.extend([helper.make_node("Constant", [], ["outer_c"], value=numpy_helper.from_array(np.float32(2.0))),
                   helper.make_node("Constant", [], ["cond"], value=numpy_helper.from_array(np.array(True))),
                   helper.make_node("If", ["cond"], ["z"], then_branch=branch("t"), else_branch=branch("e"))])
    del g.output[:]
    g.output.extend([helper.make_tensor_value_info("z", F, None)])
    out = dequantize.dequantize(m)
    assert "outer_c" in {o for n in out.graph.node for o in n.output}
    known = {i.name for i in out.graph.input} | {i.name for i in out.graph.initializer}
    for n in out.graph.node:  # topologically sorted, every outer read made above it
        assert dequantize._reads(n) <= known, (n.op_type, dequantize._reads(n) - known)
        known |= set(n.output)
