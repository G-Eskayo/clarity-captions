"""#271 step 3: the Android Sortformer ONNX made smaller with ONNX Runtime's own quantizers. Tries to break the
recipes on a small graph built here: wrong recipe names, writing over the source, and outputs that drift."""
from __future__ import annotations

import numpy as np
import pytest

onnx = pytest.importorskip("onnx")
ort = pytest.importorskip("onnxruntime")
from onnx import TensorProto, helper, numpy_helper  # noqa: E402

from speaker_onnx.quantize import RECIPES, quantize  # noqa: E402


def _matmul_model(path, n=256):
    rng = np.random.default_rng(271)
    w = numpy_helper.from_array((rng.standard_normal((n, n)) / np.sqrt(n)).astype(np.float32), "w")
    g = helper.make_graph([helper.make_node("MatMul", ["x", "w"], ["y"])], "g",
                          [helper.make_tensor_value_info("x", TensorProto.FLOAT, [1, n])],
                          [helper.make_tensor_value_info("y", TensorProto.FLOAT, [1, n])], initializer=[w])
    m = helper.make_model(g, opset_imports=[helper.make_opsetid("", 17), helper.make_opsetid("com.microsoft", 1)])
    m.ir_version = 8
    onnx.save(m, str(path))


def _run(path, x):
    return ort.InferenceSession(str(path), providers=["CPUExecutionProvider"]).run(None, {"x": x})[0]


@pytest.mark.parametrize("recipe", sorted(RECIPES))
def test_each_recipe_is_smaller_and_stays_close(tmp_path, recipe):
    src, out = tmp_path / "m.onnx", tmp_path / f"m.{recipe}.onnx"
    _matmul_model(src)
    info = quantize(src, out, recipe)
    assert out.stat().st_size < src.stat().st_size * 0.5
    assert info["recipe"] == recipe and info["source_bytes"] == src.stat().st_size
    x = np.random.default_rng(1).standard_normal((1, 256)).astype(np.float32)
    ref, got = _run(src, x), _run(out, x)
    assert np.abs(got - ref).max() < 0.1 * np.abs(ref).max()


def test_unknown_recipe_and_overwriting_the_source_are_refused(tmp_path):
    src = tmp_path / "m.onnx"
    _matmul_model(src)
    with pytest.raises(ValueError):
        quantize(src, tmp_path / "o.onnx", "int3")
    with pytest.raises(ValueError):
        quantize(src, src, "int8-dynamic")
