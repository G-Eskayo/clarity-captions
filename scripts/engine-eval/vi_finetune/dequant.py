"""Turn a dynamic-int8 ONNX graph back into fp32, and quantize a fine-tune the same way again (#453).

Some bases are published only in 8 bits (Scicom's Tiny-Malaysian-STT-CTC: `model.int8.onnx`). onnxruntime's
`quantize_dynamic` writes every quantized MatMul as

    x -> DynamicQuantizeLinear -> (xq, x_scale, x_zero)
    MatMulInteger(xq, Wq, x_zero, W_zero) -> Cast(float) -> Mul(., x_scale * W_scale) -> y

`dequantize` replaces each such chain with `MatMul(x, W)`, where W = (Wq - W_zero) * W_scale, exactly the weights the
int8 model computes with (per tensor or per output column). Activations go back to fp32, which is what training
needs; nothing else in the graph changes. A quantized op in any other shape is refused, not guessed at.
`requantize` runs `quantize_dynamic` again (MatMul only, per tensor; signed int8 weights as in the Scicom file, or
unsigned as sherpa-onnx made Omnilingual's), for the Android build of a fine-tune. O(nodes + weights).

    python -m vi_finetune.dequant <model.int8.onnx> <model.fp32.onnx>
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np

QUANT_OPS = {"MatMulInteger", "DynamicQuantizeLinear", "ConvInteger", "QLinearMatMul", "QLinearConv",
             "DequantizeLinear", "QuantizeLinear"}


def dequantize(src: str | Path, dst: str | Path) -> dict:
    import onnx
    from onnx import helper, numpy_helper
    model = onnx.load(str(src))
    g = model.graph
    init = {i.name: i for i in g.initializer}
    made = {o: n for n in g.node for o in n.output}
    users: dict[str, list] = {}
    for n in g.node:
        for i in n.input:
            users.setdefault(i, []).append(n)

    drop, new_nodes, new_inits, done_w = set(), {}, [], {}

    def fail(n, why):
        raise ValueError(f"unknown quantized pattern at {n.op_type} {n.name or n.output[0]}: {why}")

    for n in g.node:
        if n.op_type != "MatMulInteger":
            continue
        if len(n.input) != 4:
            fail(n, "MatMulInteger without both zero points")
        xq, wq, xz, wz = n.input
        dql = made.get(xq)
        if dql is None or dql.op_type != "DynamicQuantizeLinear" or dql.output[0] != xq or dql.output[2] != xz:
            fail(n, "activation not from DynamicQuantizeLinear")
        if wq not in init or wz not in init:
            fail(n, "weights not constant")
        cast = users.get(n.output[0], [])
        if len(cast) != 1 or cast[0].op_type != "Cast":
            fail(n, "integer product not cast")
        mul = users.get(cast[0].output[0], [])
        if len(mul) != 1 or mul[0].op_type != "Mul":
            fail(n, "cast product not scaled")
        mul = mul[0]
        scale_name = [i for i in mul.input if i != cast[0].output[0]]
        smul = made.get(scale_name[0]) if len(scale_name) == 1 else None
        if smul is None or smul.op_type != "Mul" or dql.output[1] not in smul.input:
            fail(n, "scale not activation scale times weight scale")
        ws = [i for i in smul.input if i != dql.output[1]]
        if len(ws) != 1 or ws[0] not in init:
            fail(n, "weight scale not constant")
        Wq = numpy_helper.to_array(init[wq]).astype(np.float32)
        Wz = numpy_helper.to_array(init[wz]).astype(np.float32)
        Ws = numpy_helper.to_array(init[ws[0]]).astype(np.float32)
        if Wz.ndim > 1 or Ws.ndim > 1:
            fail(n, "scale or zero point of rank > 1")
        W = (Wq - Wz) * Ws  # per tensor (scalars) or per output column (1-D, broadcast over rows)
        wname = wq[: -len("_quantized")] if wq.endswith("_quantized") else wq + "_fp32"
        if wname not in done_w:
            done_w[wname] = True
            new_inits.append(numpy_helper.from_array(W.astype(np.float32), wname))
        new_nodes[id(mul)] = helper.make_node("MatMul", [dql.input[0], wname], [mul.output[0]],
                                              name=(n.name or wname) + "_fp32")
        drop |= {id(n), id(cast[0]), id(mul)}

    nodes = [new_nodes.get(id(n), n) for n in g.node if id(n) not in drop or id(n) in new_nodes]
    nodes = _prune(nodes, {o.name for o in g.output})  # the DynamicQuantizeLinears and scale Muls nothing reads now
    left = {n.op_type for n in nodes} & QUANT_OPS
    if left:
        raise ValueError(f"unknown quantized pattern: {sorted(left)} left after dequantizing")
    read = _reads(nodes)
    inits = [i for i in g.initializer if i.name in read] + [i for i in new_inits if i.name in read]
    del g.node[:]
    g.node.extend(nodes)
    del g.initializer[:]
    g.initializer.extend(inits)
    left_int = [i.name for i in inits if numpy_helper.to_array(i).dtype in (np.int8, np.uint8)]
    if left_int:
        raise ValueError(f"unknown quantized pattern: 8-bit constants left: {left_int[:3]}")
    for p in list(model.metadata_props):
        if p.key == "onnx.infer":
            model.metadata_props.remove(p)
    onnx.checker.check_model(model)
    onnx.save(model, str(dst))
    return {"matmuls": len(new_nodes), "weights": len(new_inits), "nodes": len(nodes)}


def _reads(nodes) -> set:
    """Every value the nodes read, subgraphs (If branches) included: they read outer values too."""
    out = set()
    for n in nodes:
        out |= set(n.input)
        for a in n.attribute:
            if a.g is not None and a.g.node:
                out |= _reads(a.g.node) | {o.name for o in a.g.output}
    return out


def _prune(nodes, outputs: set) -> list:
    """Drop nodes none of whose outputs is read, until none is left (ONNX nodes have no side effects)."""
    while True:
        read = _reads(nodes) | outputs
        keep = [n for n in nodes if any(o in read for o in n.output)]
        if len(keep) == len(nodes):
            return keep
        nodes = keep


def requantize(src: str | Path, dst: str | Path, unsigned: bool = False) -> None:
    """Signed 8-bit weights (Scicom's file), or unsigned with `unsigned` (sherpa-onnx's Omnilingual int8)."""
    from onnxruntime.quantization import QuantType, quantize_dynamic
    quantize_dynamic(str(src), str(dst), op_types_to_quantize=["MatMul"], per_channel=False,
                     weight_type=QuantType.QUInt8 if unsigned else QuantType.QInt8)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("src", type=Path)
    ap.add_argument("dst", type=Path)
    ap.add_argument("--requantize", action="store_true", help="fp32 -> dynamic int8 instead")
    ap.add_argument("--uint8", action="store_true", help="with --requantize: unsigned weights (Omnilingual)")
    a = ap.parse_args(argv)
    if a.requantize:
        requantize(a.src, a.dst, unsigned=a.uint8)
        print(json.dumps({"requantized": str(a.dst)}))
    else:
        print(json.dumps(dequantize(a.src, a.dst)))


if __name__ == "__main__":
    main()
