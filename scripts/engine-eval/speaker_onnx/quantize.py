"""python -I -m speaker_onnx.quantize SRC OUT --recipe R   (#271 step 3)

The Android Sortformer ONNX made smaller with ONNX Runtime's own quantizers, data-free (no calibration audio):

  int8-dynamic  weights int8 per channel, activations quantized on the fly (quantize_dynamic, MatMul/Conv/...)
  wo8           weight-only 8-bit MatMul (MatMulNBits, block 128); activations stay float
  wo4           weight-only 4-bit MatMul (MatMulNBits, block 32, symmetric); activations stay float

Writes OUT and prints a JSON line (recipe, sizes, seconds). Scored like any engine: box-speakers.sh LABEL=<label>.
"""
from __future__ import annotations

import argparse
import json
import time
from pathlib import Path

RECIPES = {
    "int8-dynamic": {"kind": "dynamic"},
    "wo8": {"kind": "nbits", "bits": 8, "block_size": 128, "is_symmetric": False},
    "wo4": {"kind": "nbits", "bits": 4, "block_size": 32, "is_symmetric": True},
}


def quantize(src: Path | str, out: Path | str, recipe: str) -> dict:
    src, out = Path(src), Path(out)
    if recipe not in RECIPES:
        raise ValueError(f"unknown recipe {recipe!r}; one of {sorted(RECIPES)}")
    if src.resolve() == out.resolve():
        raise ValueError("OUT must not be the source model")
    r = RECIPES[recipe]
    out.parent.mkdir(parents=True, exist_ok=True)
    t0 = time.monotonic()
    if r["kind"] == "dynamic":
        from onnxruntime.quantization import QuantType, quantize_dynamic
        quantize_dynamic(str(src), str(out), weight_type=QuantType.QInt8, per_channel=True)
    else:
        import onnx
        from onnxruntime.quantization.matmul_nbits_quantizer import MatMulNBitsQuantizer
        q = MatMulNBitsQuantizer(onnx.load(str(src)), bits=r["bits"], block_size=r["block_size"],
                                 is_symmetric=r["is_symmetric"])
        q.process()
        q.model.save_model_to_file(str(out), use_external_data_format=False)
    return {"recipe": recipe, "source": str(src), "source_bytes": src.stat().st_size, "out": str(out),
            "out_bytes": out.stat().st_size, "seconds": round(time.monotonic() - t0, 1)}


def main(argv=None) -> int:
    p = argparse.ArgumentParser(prog="speaker_onnx.quantize")
    p.add_argument("src")
    p.add_argument("out")
    p.add_argument("--recipe", required=True, choices=sorted(RECIPES))
    a = p.parse_args(argv)
    print(json.dumps(quantize(a.src, a.out, a.recipe)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
