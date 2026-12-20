"""Undo onnxruntime's dynamic int8 quantization, as data, so an int8-only export reads like an fp32 one (#319).

    python -m zipformer_coreml.dequantize <in.int8.onnx> <out.onnx>

viet-asr publishes only `*.int8.onnx` (onnxruntime `quantize_dynamic`). Our translator reads fp32 graphs, so each
quantized MatMul is folded back:

    DynamicQuantizeLinear(x) -> MatMulInteger(xq, Wq, xzp, Wzp) -> Cast(float) -> Mul(·, x_scale * W_scale)
    becomes MatMul(x, (Wq - Wzp) * W_scale)

and DequantizeLinear of a constant int8 table read through Gather (the decoder's embedding) becomes a Gather from the
dequantized table. The weights are exactly the int8 export's (no precision is gained or lost on them); activations are
no longer rounded to 8 bits, which is what Core ML's own weight-only builds do anyway. Nodes left without consumers
are pruned. Anything quantized that doesn't match these shapes is refused, not guessed. Reads ONNX only: no
upstream model code runs.
"""
from __future__ import annotations

import sys

import numpy as np
import onnx
from onnx import helper, numpy_helper

QUANT_OPS = {"DynamicQuantizeLinear", "MatMulInteger", "DequantizeLinear", "QuantizeLinear", "ConvInteger",
             "QLinearMatMul", "QLinearConv"}


def _deq(q: np.ndarray, scale: np.ndarray, zp: np.ndarray) -> np.ndarray:
    return ((q.astype(np.float32) - zp.astype(np.float32)) * scale.astype(np.float32)).astype(np.float32)


def _reads(n) -> set[str]:
    """Every tensor a node reads, including outer-scope names read inside its subgraphs (If branches)."""
    out = set(n.input)
    for a in n.attribute:
        for sub in ([a.g] if a.type == onnx.AttributeProto.GRAPH else list(a.graphs)):
            made = {i.name for i in sub.input} | {i.name for i in sub.initializer}
            for m in sub.node:
                made |= set(m.output)
            for m in sub.node:
                out |= {i for i in _reads(m) if i not in made}
    return out


def dequantize(model: onnx.ModelProto) -> onnx.ModelProto:
    m = onnx.ModelProto()
    m.CopyFrom(model)
    g = m.graph
    init = {i.name: numpy_helper.to_array(i) for i in g.initializer}
    prod = {o: n for n in g.node for o in n.output}
    cons: dict[str, list] = {}
    for n in g.node:
        for i in n.input:
            cons.setdefault(i, []).append(n)
    replace: dict[int, list] = {}   # id(node) -> nodes that take its place ([] = drop)
    new_inits: dict[str, np.ndarray] = {}

    for n in g.node:
        if n.op_type == "MatMulInteger":
            a, w, _azp, wzp = (list(n.input) + ["", "", "", ""])[:4]
            dq = prod.get(a)
            uses = cons.get(n.output[0], [])
            cast = uses[0] if len(uses) == 1 and uses[0].op_type == "Cast" else None
            mul = cons.get(cast.output[0], []) if cast else []
            mul = mul[0] if len(mul) == 1 and mul[0].op_type == "Mul" else None
            scales = None
            if mul is not None:
                other = [i for i in mul.input if i != cast.output[0]]
                scales = prod.get(other[0]) if len(other) == 1 else None
            w_scale = [i for i in scales.input if i in init] if scales is not None and scales.op_type == "Mul" else []
            x_scale_ok = scales is not None and dq is not None and dq.output[1] in scales.input
            if (w not in init or dq is None or dq.op_type != "DynamicQuantizeLinear" or mul is None
                    or len(w_scale) != 1 or not x_scale_ok):
                raise ValueError(f"MatMulInteger {n.name or n.output[0]}: not the dynamic-quantization pattern")
            zp = init[wzp] if wzp else np.zeros((), init[w].dtype)
            name = w + "_dequantized"
            new_inits[name] = _deq(init[w], init[w_scale[0]], zp)
            replace[id(n)] = [helper.make_node("MatMul", [dq.input[0], name], [mul.output[0]],
                                               name=(n.name or n.output[0]) + "_float")]
            replace[id(cast)] = []
            replace[id(mul)] = []
        elif n.op_type == "DequantizeLinear":
            x, s, z = (list(n.input) + ["", "", ""])[:3]
            zp = init[z] if z else np.zeros((), np.int8)
            if x in init and s in init:
                new_inits[n.output[0]] = _deq(init[x], init[s], zp)
                replace[id(n)] = []
                continue
            gat = prod.get(x)
            if gat is None or gat.op_type != "Gather" or gat.input[0] not in init or s not in init \
                    or np.asarray(init[s]).size != 1:
                raise ValueError(f"DequantizeLinear {n.name or n.output[0]}: input is not a constant table")
            name = gat.input[0] + "_dequantized"
            new_inits[name] = _deq(init[gat.input[0]], init[s], zp)
            g2 = helper.make_node("Gather", [name, gat.input[1]], [n.output[0]], name=(gat.name or x) + "_float")
            g2.attribute.extend(gat.attribute)
            replace[id(n)] = [g2]
            replace[id(gat)] = []
        elif n.op_type in QUANT_OPS - {"DynamicQuantizeLinear"}:
            raise ValueError(f"{n.op_type} {n.name or n.output[0]}: not handled")

    if not replace:
        return m
    nodes = []
    for n in g.node:
        nodes.extend(replace.get(id(n), [n]))
    # prune nodes whose outputs nothing reads (the quantizers, the scale products)
    outputs = {o.name for o in g.output}
    while True:
        read = {i for n in nodes for i in _reads(n)} | outputs
        keep = [n for n in nodes if any(o in read for o in n.output)]
        if len(keep) == len(nodes):
            break
        nodes = keep
    read = {i for n in nodes for i in _reads(n)} | outputs
    del g.node[:]
    g.node.extend(nodes)
    kept = [i for i in g.initializer if i.name in read and i.name not in new_inits]
    del g.initializer[:]
    g.initializer.extend(kept + [numpy_helper.from_array(v, k) for k, v in new_inits.items() if k in read])
    del g.value_info[:]  # stale int types for the replaced tensors
    return m


def main(argv=None):
    a = argv if argv is not None else sys.argv[1:]
    if len(a) != 2:
        sys.exit(__doc__)
    m = dequantize(onnx.load(a[0]))
    left = {n.op_type for n in m.graph.node} & QUANT_OPS
    if left:
        sys.exit(f"quantized ops left: {sorted(left)}")
    onnx.save(m, a[1])
    print(a[1], sum(len(i.raw_data) for i in m.graph.initializer), "bytes of weights")


if __name__ == "__main__":
    main()
