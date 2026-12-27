"""#427: int8 build of an fp32 ONNX export (MatMul weights to 8 bits, dynamic activations), as the sherpa-onnx /
onnx-asr int8 exports are made. Model files are data: read with onnx, never executed here.
    python -I quantize_onnx_int8.py <in.onnx> <out.int8.onnx> [--per-channel] [--weights-only] [--qint8]
--weights-only leaves alone every MatMul whose second input is not a stored weight (attention's activation x
activation products), which a plain dynamic quantize also turns into 8-bit integer maths. Prints both sizes."""
import argparse
from pathlib import Path


def activation_matmuls(model) -> list[str]:
    """Names of MatMul nodes with no initializer among their inputs. O(nodes)."""
    weights = {i.name for i in model.graph.initializer}
    consts = {o for n in model.graph.node if n.op_type == "Constant" for o in n.output}
    return [n.name for n in model.graph.node
            if n.op_type == "MatMul" and not any(x in weights or x in consts for x in n.input)]


def main(argv=None) -> None:
    import onnx
    from onnxruntime.quantization import QuantType, quantize_dynamic

    p = argparse.ArgumentParser()
    p.add_argument("src")
    p.add_argument("dst")
    p.add_argument("--per-channel", action="store_true")
    p.add_argument("--weights-only", action="store_true")
    p.add_argument("--qint8", action="store_true", help="signed 8-bit weights (default unsigned, as sherpa-onnx)")
    a = p.parse_args(argv)
    exclude = activation_matmuls(onnx.load(a.src, load_external_data=False)) if a.weights_only else []
    quantize_dynamic(model_input=a.src, model_output=a.dst, op_types_to_quantize=["MatMul"],
                     weight_type=QuantType.QInt8 if a.qint8 else QuantType.QUInt8, per_channel=a.per_channel,
                     nodes_to_exclude=exclude)
    print(Path(a.src).name, Path(a.src).stat().st_size, "->", Path(a.dst).name, Path(a.dst).stat().st_size,
          f"(left fp32: {len(exclude)} activation MatMuls)")


if __name__ == "__main__":
    main()
