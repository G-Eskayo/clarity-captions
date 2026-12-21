"""The Android build of a zipformer transducer export: int8 encoder and joiner, fp32 decoder (#319).

    python -m zipformer_coreml.int8 <onnx dir> [--check <published int8 dir>]

Writes `encoder.int8.onnx` and `joiner.int8.onnx` next to the fp32 files, with onnxruntime dynamic quantization of
every MatMul to signed 8-bit weights: icefall's own export recipe (`export-onnx.py`), the one k2-fsa used for the
published VietASR and gipformer int8 files. `decoder.int8.onnx` is a link to `decoder.onnx`, as in the published
VietASR int8 tarball (its decoder is the fp32 file). `--check` compares every quantized weight against a published
int8 export of the same base model, so the recipe is proven to be the same one before it is used on a fine-tune.
O(weights).
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path

QUANTIZED = ("encoder", "joiner")


def quantize(onnx_dir: Path) -> dict:
    from onnxruntime.quantization import QuantType, quantize_dynamic
    onnx_dir = Path(onnx_dir)
    sizes = {}
    for p in QUANTIZED:
        out = onnx_dir / f"{p}.int8.onnx"
        tmp = onnx_dir / f"{p}.int8.onnx.tmp"
        quantize_dynamic(model_input=str((onnx_dir / f"{p}.onnx").resolve()), model_output=str(tmp),
                         op_types_to_quantize=["MatMul"], weight_type=QuantType.QInt8)
        tmp.replace(out)
        sizes[out.name] = out.stat().st_size
    dec = onnx_dir / "decoder.int8.onnx"
    if not dec.exists():
        os.symlink("decoder.onnx", dec)
    sizes[dec.name] = dec.resolve().stat().st_size
    return sizes


def _int8_weights(path: Path) -> dict:
    import onnx
    from onnx import numpy_helper
    m = onnx.load(str(path))
    return {i.name: numpy_helper.to_array(i) for i in m.graph.initializer if i.data_type == onnx.TensorProto.INT8}


def compare(ours: Path, published: Path) -> dict:
    """Quantized weights of two int8 files: how many, how many identical, the largest difference in int8 steps."""
    a, b = _int8_weights(ours), _int8_weights(published)
    shared = sorted(set(a) & set(b))
    same = sum(1 for n in shared if a[n].shape == b[n].shape and (a[n] == b[n]).all())
    worst = max((int(abs(a[n].astype(int) - b[n].astype(int)).max()) for n in shared if a[n].shape == b[n].shape),
                default=0)
    return {"ours": len(a), "published": len(b), "shared": len(shared), "identical": same, "max_step_diff": worst}


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("onnx_dir", type=Path)
    ap.add_argument("--check", type=Path, help="a published int8 export of the same base model")
    a = ap.parse_args(argv)
    out = {"sizes": quantize(a.onnx_dir)}
    if a.check:
        out["check"] = {}
        for p in QUANTIZED:
            pub = next(iter(sorted(Path(a.check).glob(f"{p}*.int8.onnx"))))
            out["check"][p] = compare(a.onnx_dir / f"{p}.int8.onnx", pub)
    print(json.dumps(out, indent=2))


if __name__ == "__main__":
    main()
