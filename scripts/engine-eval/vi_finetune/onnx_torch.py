"""Run an ONNX graph as a trainable PyTorch module, our own interpreter (#319 fine-tune).

VietASR publishes only ONNX exports (no PyTorch checkpoint we may run code for), so fine-tuning reads the export as
data: every float initializer becomes an `nn.Parameter`, every node is replayed with the matching torch op in graph
order, and autograd gives the gradients. After training, `write_onnx` puts the new weights back into a copy of the
same graph, so the existing translator and scorers (`zipformer_coreml`) take the fine-tune unchanged. No upstream
model code runs.

Only the ops the VietASR (zipformer2, opset 13) encoder, decoder and joiner use are implemented, plus what the CTC
bases add (#453: Pad and LogSoftmax for Scicom's zipformer2 CTC, Erf and Mod for Omnilingual); anything else
raises. Dynamic-int8 graphs are first turned back into fp32 by `vi_finetune.dequant`. Shape arithmetic (Shape, Gather on shapes, Range...) stays on the CPU so it never waits on the GPU; float
data runs on the module's device. Time per call is O(nodes) Python dispatch plus the tensor work.
"""
from __future__ import annotations

from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

_DTYPES = {1: torch.float32, 6: torch.int32, 7: torch.int64, 9: torch.bool, 10: torch.float16, 11: torch.float64}


def _attrs(node) -> dict:
    from onnx import helper
    return {a.name: helper.get_attribute_value(a) for a in node.attribute}


def _ints(t: torch.Tensor) -> list[int]:
    return [int(v) for v in t.reshape(-1).tolist()]


def _norm_axis(a: int, rank: int) -> int:
    return a + rank if a < 0 else a


class OnnxModule(nn.Module):
    """forward(**inputs) -> dict of the graph outputs. Parameters are named by their ONNX initializer name
    (`self.names[i]` for `self.weights[i]`)."""

    def __init__(self, path: str | Path, trainable: bool = True):
        super().__init__()
        import onnx
        from onnx import numpy_helper
        model = onnx.load(str(path))
        g = model.graph
        self.input_names = [i.name for i in g.input]
        self.output_names = [o.name for o in g.output]
        self.names: list[str] = []
        params = []
        self._cpu_consts: dict[str, torch.Tensor] = {}
        for init in g.initializer:
            arr = numpy_helper.to_array(init)
            if arr.dtype == np.float32:
                self.names.append(init.name)
                params.append(nn.Parameter(torch.from_numpy(arr.copy()), requires_grad=trainable))
            else:
                self._cpu_consts[init.name] = torch.from_numpy(arr.copy())
        self.weights = nn.ParameterList(params)
        self._index = {n: i for i, n in enumerate(self.names)}
        self._graph = self._compile(g)
        self._frees = self._liveness(self._graph, set(self.output_names))

    # -- graph -----------------------------------------------------------------------------------------------------
    def _softplus_rewrites(self, g) -> tuple[set, dict]:
        """Exp -> Add(1) -> Log chains (how the export writes zipformer's Swoosh activations) become one softplus:
        the same value, but exp(x) overflows to inf for x > 88 and its gradient is then NaN. Returns the names of
        the node positions to skip and {Log node position: Exp input}. Only chains whose intermediates have one
        consumer."""
        from onnx import numpy_helper
        uses: dict[str, int] = {}
        for node in g.node:
            for i in node.input:
                uses[i] = uses.get(i, 0) + 1
        nodes = list(g.node)
        made = {o: k for k, n in enumerate(nodes) for o in n.output}
        skip, rewrite = set(), {}
        for pos, node in enumerate(nodes):
            if node.op_type != "Log":
                continue
            ka = made.get(node.input[0])
            add = nodes[ka] if ka is not None else None
            if add is None or add.op_type != "Add" or uses.get(add.output[0]) != 1:
                continue
            ke = next((made[i] for i in add.input if i in made and nodes[made[i]].op_type == "Exp"), None)
            exp = nodes[ke] if ke is not None else None
            other = [i for i in add.input if exp is None or i != exp.output[0]]
            if exp is None or uses.get(exp.output[0]) != 1 or len(other) != 1:
                continue
            one = nodes[made[other[0]]] if other[0] in made else None
            val = (numpy_helper.to_array(one.attribute[0].t) if one is not None and one.op_type == "Constant"
                   else self._cpu_consts.get(other[0]))
            if val is None or np.asarray(val).size != 1 or float(np.asarray(val).reshape(-1)[0]) != 1.0:
                continue
            skip |= {ke, ka}
            rewrite[pos] = exp.input[0]
        return skip, rewrite

    def _compile(self, g) -> list:
        from onnx import numpy_helper
        steps = []
        skip, rewrite = self._softplus_rewrites(g)
        self.softplus_rewrites = getattr(self, "softplus_rewrites", 0) + len(rewrite)
        for pos, node in enumerate(g.node):
            if pos in skip:
                continue
            if pos in rewrite:
                steps.append(("Softplus", [rewrite[pos]], list(node.output), {}))
                continue
            at = _attrs(node)
            if node.op_type == "Constant":
                arr = numpy_helper.to_array(at["value"])
                self._cpu_consts[node.output[0]] = torch.from_numpy(np.array(arr, copy=True))
                continue
            if node.op_type == "If":
                at = {"then": self._compile(at["then_branch"]), "then_out": [o.name for o in at["then_branch"].output],
                      "else": self._compile(at["else_branch"]), "else_out": [o.name for o in at["else_branch"].output]}
            if node.op_type not in _OPS:
                raise NotImplementedError(f"ONNX op {node.op_type} ({node.name})")
            steps.append((node.op_type, list(node.input), list(node.output), at))
        return steps

    @staticmethod
    def _uses(step) -> set:
        op, ins, outs, at = step
        names = {n for n in ins if n}
        if op == "If":
            for b in ("then", "else"):
                for s in at[b]:
                    names |= OnnxModule._uses(s)
                names |= set(at[b + "_out"])
        return names

    def _liveness(self, steps, keep: set) -> list[list[str]]:
        """For each top-level step, the values no later step reads: dropped from the environment right after, so
        only what autograd saved stays alive (a large share of the activations otherwise). O(nodes)."""
        last = {}
        for i, st in enumerate(steps):
            for n in self._uses(st):
                last[n] = i
        frees = [[] for _ in steps]
        for n, i in last.items():
            if n not in keep:
                frees[i].append(n)
        return frees

    def _run(self, steps, env: dict, frees: list | None = None) -> None:
        for k, (op, ins, outs, at) in enumerate(steps):
            args = [env[n] if n else None for n in ins]
            if op == "If":
                branch = "then" if bool(args[0].reshape(-1)[0]) else "else"
                self._run(at[branch], env)
                for o, src in zip(outs, at[branch + "_out"]):
                    env[o] = env[src]
                if frees is not None:
                    for n in frees[k]:
                        env.pop(n, None)
                continue
            res = _OPS[op](args, at)
            if isinstance(res, tuple):
                for o, r in zip(outs, res):
                    env[o] = r
            else:
                env[outs[0]] = res
            if frees is not None:
                del args, res
                for n in frees[k]:
                    env.pop(n, None)

    def forward(self, **inputs) -> dict:
        env: dict = dict(self._cpu_consts)
        for n, p in zip(self.names, self.weights):
            env[n] = p
        env.update(inputs)
        self._run(self._graph, env, self._frees)
        return {n: env[n] for n in self.output_names}

    # -- weights back into ONNX --------------------------------------------------------------------------------------
    def write_onnx(self, src: str | Path, dst: str | Path) -> None:
        """Copy the graph at `src` to `dst` with this module's current float weights. O(parameters)."""
        import onnx
        from onnx import numpy_helper
        model = onnx.load(str(src))
        for init in model.graph.initializer:
            if init.name in self._index:
                arr = self.weights[self._index[init.name]].detach().cpu().numpy().astype(np.float32)
                init.CopyFrom(numpy_helper.from_array(arr, init.name))
        onnx.save(model, str(dst))


# -- ops -------------------------------------------------------------------------------------------------------------
def _same(*xs):
    """Put every tensor on the device of the first non-CPU one (CPU shape tensors meet GPU data here)."""
    dev = next((x.device for x in xs if isinstance(x, torch.Tensor) and x.device.type != "cpu"), None)
    if dev is None:
        return xs
    return tuple(x.to(dev) if isinstance(x, torch.Tensor) and x.device != dev else x for x in xs)


def _binary(fn):
    def run(a, at):
        x, y = _same(a[0], a[1])
        return fn(x, y)
    return run


def _div(x, y):
    if x.is_floating_point() or y.is_floating_point():
        return x / y
    return torch.div(x, y, rounding_mode="trunc")


def _cast(a, at):
    return a[0].to(_DTYPES[at["to"]])


def _clip(a, at):
    x = a[0]
    lo = a[1] if len(a) > 1 and a[1] is not None else None
    hi = a[2] if len(a) > 2 and a[2] is not None else None
    return torch.clamp(x, min=None if lo is None else lo.item(), max=None if hi is None else hi.item())


def _unsqueeze(a, at):
    x = a[0]
    axes = _ints(a[1])
    rank = x.dim() + len(axes)
    for ax in sorted(_norm_axis(v, rank) for v in axes):
        x = x.unsqueeze(ax)
    return x


def _squeeze(a, at):
    x = a[0]
    if len(a) < 2 or a[1] is None:
        return x.squeeze()
    for ax in sorted((_norm_axis(v, x.dim()) for v in _ints(a[1])), reverse=True):
        x = x.squeeze(ax)
    return x


def _concat(a, at):
    xs = _same(*a)
    return torch.cat(xs, dim=at["axis"])


def _reshape(a, at):
    x, shape = a[0], _ints(a[1])
    shape = [x.shape[i] if s == 0 else s for i, s in enumerate(shape)]
    return x.reshape(shape)


def _transpose(a, at):
    perm = at.get("perm") or list(range(a[0].dim()))[::-1]
    return a[0].permute(*perm)


def _gather(a, at):
    x, idx = a[0], a[1]
    axis = _norm_axis(at.get("axis", 0), x.dim())
    if idx.device != x.device:
        idx = idx.to(x.device)
    idx = idx.long()
    idx = torch.where(idx < 0, idx + x.shape[axis], idx)
    out = torch.index_select(x, axis, idx.reshape(-1))
    return out.reshape(tuple(x.shape[:axis]) + tuple(idx.shape) + tuple(x.shape[axis + 1:]))


def _gather_elements(a, at):
    x, idx = a[0], a[1]
    axis = _norm_axis(at.get("axis", 0), x.dim())
    idx = idx.to(x.device).long()
    idx = torch.where(idx < 0, idx + x.shape[axis], idx)
    return torch.gather(x, axis, idx)


def _slice(a, at):
    x = a[0]
    starts, ends = _ints(a[1]), _ints(a[2])
    axes = _ints(a[3]) if len(a) > 3 and a[3] is not None else list(range(len(starts)))
    steps = _ints(a[4]) if len(a) > 4 and a[4] is not None else [1] * len(starts)
    index = [slice(None)] * x.dim()
    flips = []
    for s, e, ax, st in zip(starts, ends, axes, steps):
        ax = _norm_axis(ax, x.dim())
        n = x.shape[ax]
        if st == 0:
            raise ValueError("Slice step 0")
        if st > 0:
            s = max(0, min(n, s + n if s < 0 else s))
            e = max(0, min(n, e + n if e < 0 else e))
            index[ax] = slice(s, e, st)
        else:  # ONNX's negative steps (a reversal, #453 Scicom): start in [0, n-1], end in [-1, n-1]
            s = max(-1, min(n - 1, s + n if s < 0 else s))
            e = max(-1, min(n - 1, e + n if e < 0 else e))
            flips.append((ax, torch.arange(s, e, st, dtype=torch.long) if s > e else torch.zeros(0, dtype=torch.long)))
    out = x[tuple(index)]
    for ax, idx in flips:
        out = torch.index_select(out, ax, idx.to(out.device))
    return out


def _shape(a, at):
    return torch.tensor(list(a[0].shape), dtype=torch.int64)


def _constant_of_shape(a, at):
    from onnx import numpy_helper
    val = torch.from_numpy(np.array(numpy_helper.to_array(at["value"]), copy=True)) if "value" in at else \
        torch.zeros(1)
    return torch.full(_ints(a[0]), val.reshape(-1)[0].item(), dtype=val.dtype)


def _range(a, at):
    start, limit, delta = a
    dev = next((t.device for t in a if t.device.type != "cpu"), torch.device("cpu"))
    return torch.arange(start.item(), limit.item(), delta.item(), dtype=start.dtype, device=dev)


def _expand(a, at):
    x, shape = a[0], _ints(a[1])
    return x.expand(torch.broadcast_shapes(tuple(x.shape), tuple(shape)))


def _tile(a, at):
    return a[0].repeat(*_ints(a[1]))


def _where(a, at):
    c, x, y = _same(a[0], a[1], a[2])
    return torch.where(c, x, y)


def _max(a, at):
    xs = _same(*a)
    out = xs[0]
    for x in xs[1:]:
        out = torch.maximum(out, x)
    return out


def _gemm(a, at):
    A, B = _same(a[0], a[1])
    if at.get("transA", 0):
        A = A.t()
    if at.get("transB", 0):
        B = B.t()
    out = at.get("alpha", 1.0) * (A @ B)
    if len(a) > 2 and a[2] is not None:
        out = out + at.get("beta", 1.0) * a[2]
    return out


def _conv(a, at):
    x, w = a[0], a[1]
    b = a[2] if len(a) > 2 else None
    nd = w.dim() - 2
    if at.get("auto_pad", b"NOTSET") not in (b"NOTSET", "NOTSET"):
        raise NotImplementedError("Conv auto_pad")
    pads = list(at.get("pads", [0] * (2 * nd)))
    strides = list(at.get("strides", [1] * nd))
    dil = list(at.get("dilations", [1] * nd))
    group = at.get("group", 1)
    begin, end = pads[:nd], pads[nd:]
    if begin != end:
        fpad = []
        for i in reversed(range(nd)):
            fpad += [begin[i], end[i]]
        x = F.pad(x, fpad)
        begin = [0] * nd
    fn = F.conv1d if nd == 1 else F.conv2d
    return fn(x, w, b, stride=strides, padding=begin, dilation=dil, groups=group)


def _scatter_nd(a, at):
    if at.get("reduction", b"none") not in (b"none", "none"):
        raise NotImplementedError("ScatterND reduction")
    data, idx, upd = _same(a[0], a[1], a[2])
    k = idx.shape[-1]
    idx = idx.reshape(-1, k).long()
    upd = upd.reshape((-1,) + tuple(data.shape[k:]))
    return data.index_put(tuple(idx.t()), upd)


def _pad(a, at):
    """ONNX pads are [begin of every axis..., end of every axis...]; F.pad wants (begin, end) from the last axis."""
    x = a[0]
    pads = _ints(a[1])
    nd = x.dim()
    fpad = []
    for i in reversed(range(nd)):
        fpad += [pads[i], pads[i + nd]]
    while len(fpad) > 2 and fpad[-2:] == [0, 0]:  # leading axes left alone: reflect/replicate need it
        fpad = fpad[:-2]
    mode = at.get("mode", b"constant")
    mode = mode.decode() if isinstance(mode, bytes) else mode
    if mode == "constant":
        v = a[2].reshape(-1)[0].item() if len(a) > 2 and a[2] is not None else 0.0
        return F.pad(x, fpad, mode="constant", value=v)
    if mode not in ("reflect", "edge"):
        raise NotImplementedError(f"Pad mode {mode}")
    if any(p < 0 for p in fpad):
        raise NotImplementedError("Pad with negative pads outside constant mode")
    # torch's reflect/replicate pad the last k (1-3) axes of a (k+1)-D tensor: fold the leading axes into one
    k = len(fpad) // 2
    if k > 3:
        raise NotImplementedError("Pad reflect/edge on more than 3 axes")
    lead = tuple(x.shape[:nd - k])
    y = x.reshape((-1,) + tuple(x.shape[nd - k:]))
    out = F.pad(y, fpad, mode="reflect" if mode == "reflect" else "replicate")
    return out.reshape(lead + tuple(out.shape[1:]))


def _mod(a, at):
    x, y = _same(a[0], a[1])
    if at.get("fmod", 0):
        return torch.fmod(x, y)
    if x.is_floating_point() or y.is_floating_point():
        raise NotImplementedError("Mod with fmod=0 on floats")
    return torch.remainder(x, y)


def _softmax(a, at):
    return torch.softmax(a[0], dim=at.get("axis", -1))


def _reduce(fn):
    def run(a, at):
        x = a[0]
        axes = at.get("axes")
        if axes is None and len(a) > 1 and a[1] is not None:
            axes = _ints(a[1])
        keep = bool(at.get("keepdims", 1))
        if not axes:
            if at.get("noop_with_empty_axes", 0):
                return x
            axes = list(range(x.dim()))
        return fn(x, [_norm_axis(v, x.dim()) for v in axes], keep)
    return run


def _rmax(x, axes, keep):
    for ax in sorted(axes, reverse=True):
        x = x.amax(dim=ax, keepdim=keep)
    return x


_OPS = {
    "Add": _binary(torch.add), "Sub": _binary(torch.sub), "Mul": _binary(torch.mul), "Div": _binary(_div),
    "Pow": _binary(torch.pow), "Equal": _binary(torch.eq), "GreaterOrEqual": _binary(torch.ge),
    "Greater": _binary(torch.gt), "Less": _binary(torch.lt), "MatMul": _binary(torch.matmul),
    "Abs": lambda a, at: torch.abs(a[0]), "Neg": lambda a, at: torch.neg(a[0]), "Exp": lambda a, at: torch.exp(a[0]),
    "Log": lambda a, at: torch.log(a[0]), "Tanh": lambda a, at: torch.tanh(a[0]),
    "Sigmoid": lambda a, at: torch.sigmoid(a[0]), "Sign": lambda a, at: torch.sign(a[0]),
    "Relu": lambda a, at: torch.relu(a[0]), "Softplus": lambda a, at: F.softplus(a[0]), "Atan": lambda a, at: torch.atan(a[0]),
    "Cos": lambda a, at: torch.cos(a[0]), "Sin": lambda a, at: torch.sin(a[0]), "Sqrt": lambda a, at: torch.sqrt(a[0]),
    "Floor": lambda a, at: torch.floor(a[0]), "Not": lambda a, at: torch.logical_not(a[0]), "Identity": lambda a, at: a[0],
    "Cast": _cast, "Clip": _clip, "Unsqueeze": _unsqueeze, "Squeeze": _squeeze, "Concat": _concat,
    "Reshape": _reshape, "Transpose": _transpose, "Gather": _gather, "GatherElements": _gather_elements,
    "Slice": _slice, "Shape": _shape, "ConstantOfShape": _constant_of_shape, "Range": _range, "Expand": _expand,
    "Tile": _tile, "Where": _where, "Max": _max, "Gemm": _gemm, "Conv": _conv, "Softmax": _softmax, "ScatterND": _scatter_nd,
    "LogSoftmax": lambda a, at: torch.log_softmax(a[0], dim=at.get("axis", -1)), "Erf": lambda a, at: torch.erf(a[0]),
    "Pad": _pad, "Mod": _mod,
    "ReduceMean": _reduce(lambda x, ax, k: x.mean(dim=ax, keepdim=k)),
    "ReduceSum": _reduce(lambda x, ax, k: x.sum(dim=ax, keepdim=k)),
    "ReduceMax": _reduce(_rmax), "If": None,
}
