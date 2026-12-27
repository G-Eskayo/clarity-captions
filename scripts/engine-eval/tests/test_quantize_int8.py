"""#427: the int8 quantizer's selection of activation x activation MatMuls (needs onnx; skipped without it)."""
import pytest

onnx = pytest.importorskip("onnx")
from onnx import TensorProto, helper, numpy_helper  # noqa: E402

import numpy as np  # noqa: E402

import quantize_onnx_int8 as q  # noqa: E402


def _model():
    w = numpy_helper.from_array(np.ones((4, 4), np.float32), "W")
    c = helper.make_node("Constant", [], ["C"], value=numpy_helper.from_array(np.ones((4, 4), np.float32)))
    nodes = [c,
             helper.make_node("MatMul", ["x", "W"], ["a"], name="weighted"),
             helper.make_node("MatMul", ["a", "C"], ["b"], name="constant"),
             helper.make_node("MatMul", ["a", "b"], ["y"], name="attention")]
    g = helper.make_graph(nodes, "g", [helper.make_tensor_value_info("x", TensorProto.FLOAT, [4, 4])],
                          [helper.make_tensor_value_info("y", TensorProto.FLOAT, [4, 4])], [w])
    return helper.make_model(g, opset_imports=[helper.make_opsetid("", 17)], ir_version=8)


def test_only_matmuls_without_a_weight_are_listed():
    assert q.activation_matmuls(_model()) == ["attention"]


def test_quantized_model_still_runs_and_is_close(tmp_path):
    ort = pytest.importorskip("onnxruntime")
    src, dst = tmp_path / "m.onnx", tmp_path / "m.int8.onnx"
    onnx.save(_model(), src)
    q.main([str(src), str(dst), "--per-channel", "--qint8"])
    x = np.random.default_rng(0).standard_normal((4, 4)).astype(np.float32)
    ref = ort.InferenceSession(str(src)).run(None, {"x": x})[0]
    out = ort.InferenceSession(str(dst)).run(None, {"x": x})[0]
    assert np.allclose(ref, out, rtol=0.1, atol=0.5)
