"""Builds the app's model folder from a NeMo Parakeet TDT ONNX export (#331): the four Core ML graphs and the vocabulary
file `ParakeetCoreMLGraphs` (CaptionCore) opens, laid out as the shipped Ultra folder is.

    python -m parakeet_tdt.pack --export DIR --encoder Encoder-pal6.mlpackage --front-end Preprocessor.mlmodelc \
        --out ParakeetGreek --notice NOTICE.txt

- `Encoder`: `run convert --frames 1501` (15 s, the app's window) with its inputs and outputs renamed to the app's.
- `Decoder` (the text side: embedding and two LSTM layers) and `JointDecisionv3` (token, probability, duration, the 64
  best): written here in Core ML MIL from the ONNX weights, 16-bit. `verify` runs both against ONNX Runtime.
- `Preprocessor`: Ultra's own, copied. Both are Parakeet v3, whose front end has no trained weights.

No NeMo or PyTorch runs: the export is read as data. Time and memory O(weights)."""
from __future__ import annotations

import argparse
import json
import shutil
import subprocess
from pathlib import Path

import numpy as np

HIDDEN = 640
LAYERS = 2
ENCODER_WIDTH = 1024
DURATIONS = 5
TOP_K = 64
FRAME_STD = 0.02      # what this encoder's frames measure on real speech
MAX_LOGIT_GAP = 0.25  # 16-bit against 32-bit, on logits that reach the hundreds
RENAMES = {"audio_signal": "mel", "length": "mel_length", "outputs": "encoder", "encoded_lengths": "encoder_length"}


def read_vocab(path: Path) -> list[str]:
    """`vocab.txt` ("piece id" per line, the blank last) -> the pieces, by id. Refuses gaps, doubles and a missing blank:
    the app takes the blank's id from the number of pieces."""
    pieces: dict[int, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        piece, _, number = line.rpartition(" ")
        i = int(number)
        if i in pieces:
            raise ValueError(f"id {i} twice")
        pieces[i] = piece
    n = len(pieces) - 1
    if sorted(pieces) != list(range(n + 1)):
        raise ValueError("ids have gaps")
    if pieces[n] != "<blk>":
        raise ValueError(f"the last id is {pieces[n]!r}, not the blank")
    return [pieces[i] for i in range(n)]


def lstm_weights(w: np.ndarray, r: np.ndarray, b: np.ndarray, hidden: int = HIDDEN) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """One ONNX LSTM's W, R, B (gates i o f c, two biases) as Core ML's (gates i f o c, the biases added)."""
    order = [0, 2, 1, 3]

    def gates(m: np.ndarray) -> np.ndarray:
        parts = np.split(m, 4)
        return np.concatenate([parts[k] for k in order])

    if w.shape[0] != 1 or b.shape != (1, 8 * hidden):
        raise ValueError("one direction, with biases, expected")
    return gates(w[0]), gates(r[0]), gates(b[0][:4 * hidden] + b[0][4 * hidden:])


def read_weights(export: Path) -> dict:
    import onnx
    from onnx import numpy_helper
    graph = onnx.load(str(export / "decoder_joint-model.onnx")).graph
    init = {t.name: numpy_helper.to_array(t) for t in graph.initializer}
    lstms = [n for n in graph.node if n.op_type == "LSTM"]
    if len(lstms) != LAYERS:
        raise ValueError(f"{len(lstms)} LSTM layers")
    mats = {n.name.split("/")[2]: init[n.input[1]] for n in graph.node if n.op_type == "MatMul"}
    return {"embed": init["decoder.prediction.embed.weight"],
            "lstm": [lstm_weights(*(init[k] for k in n.input[1:4])) for n in lstms],
            "enc": (mats["enc"], init["joint.enc.bias"]), "pred": (mats["pred"], init["joint.pred.bias"]),
            "out": (mats["joint_net"], init["joint.joint_net.2.bias"])}


def _convert(program):
    import coremltools as ct
    return ct.convert(program, convert_to="mlprogram", minimum_deployment_target=ct.target.iOS17,
                      compute_precision=ct.precision.FLOAT16, skip_model_load=True)


def build_decoder(w: dict):
    import coremltools as ct
    from coremltools.converters.mil import Builder as mb
    from coremltools.converters.mil.mil import types
    state = (LAYERS, 1, HIDDEN)

    @mb.program(input_specs=[mb.TensorSpec((1, 1), types.int32), mb.TensorSpec((1,), types.int32),
                             mb.TensorSpec(state), mb.TensorSpec(state)], opset_version=ct.target.iOS17)
    def decoder(targets, target_length, h_in, c_in):
        x = mb.gather(x=w["embed"].astype(np.float32), indices=targets, axis=0)          # [1, 1, 640]: step, batch, width
        hs, cs = [], []
        for i, (ih, hh, bias) in enumerate(w["lstm"]):
            h, c = (mb.slice_by_index(x=s, begin=[i, 0, 0], end=[i + 1, 1, HIDDEN], squeeze_mask=[True, False, False])
                    for s in (h_in, c_in))
            x, h, c = mb.lstm(x=x, initial_h=h, initial_c=c, weight_ih=ih.astype(np.float32), weight_hh=hh.astype(np.float32),
                              bias=bias.astype(np.float32), output_sequence=True)
            hs.append(mb.expand_dims(x=h, axes=[0]))
            cs.append(mb.expand_dims(x=c, axes=[0]))
        # The host always sends one token; the length is an input only because the shipped model has it.
        keep = mb.cast(x=mb.minimum(x=target_length, y=np.array([1], np.int32)), dtype="fp32")
        return (mb.mul(x=mb.transpose(x=x, perm=[1, 2, 0]), y=keep, name="decoder"),
                mb.concat(values=hs, axis=0, name="h_out"), mb.concat(values=cs, axis=0, name="c_out"))

    return _convert(decoder)


def build_joint(w: dict):
    import coremltools as ct
    from coremltools.converters.mil import Builder as mb
    n_tokens = w["out"][0].shape[1] - DURATIONS

    @mb.program(input_specs=[mb.TensorSpec((1, ENCODER_WIDTH, 1)), mb.TensorSpec((1, HIDDEN, 1))], opset_version=ct.target.iOS17)
    def joint(encoder_step, decoder_step):
        def dense(x, m, **kw):
            return mb.linear(x=x, weight=m[0].T.astype(np.float32), bias=m[1].astype(np.float32), **kw)
        a = dense(mb.transpose(x=encoder_step, perm=[0, 2, 1]), w["enc"])
        b = dense(mb.transpose(x=decoder_step, perm=[0, 2, 1]), w["pred"])
        logits = dense(mb.relu(x=mb.add(x=a, y=b)), w["out"])                                      # [1, 1, tokens + 5]
        tokens = mb.slice_by_index(x=logits, begin=[0, 0, 0], end=[1, 1, n_tokens])
        steps = mb.slice_by_index(x=logits, begin=[0, 0, n_tokens], end=[1, 1, n_tokens + DURATIONS])
        best = mb.reduce_argmax(x=tokens, axis=-1, keep_dims=True)
        p = mb.gather_along_axis(x=mb.softmax(x=tokens, axis=-1), indices=best, axis=-1, name="token_prob")
        top, ids = mb.topk(x=tokens, k=TOP_K, axis=-1)
        return (mb.identity(x=best, name="token_id"), p,
                mb.reduce_argmax(x=steps, axis=-1, keep_dims=True, name="duration"),
                mb.identity(x=ids, name="top_k_ids"), mb.identity(x=top, name="top_k_logits"))

    return _convert(joint)


def rename_encoder(src: Path, dst: Path) -> None:
    """The converted encoder under the app's names. The weights are untouched."""
    import coremltools as ct
    model = ct.models.MLModel(str(src), skip_model_load=True)
    spec = model.get_spec()
    names = [f.name for f in list(spec.description.input) + list(spec.description.output)]
    if set(names) != set(RENAMES):
        raise ValueError(f"unexpected encoder names {names}")
    for old, new in RENAMES.items():
        ct.utils.rename_feature(spec, old, new)
    if dst.exists():
        shutil.rmtree(dst)
    ct.models.MLModel(spec, weights_dir=model.weights_dir, skip_model_load=True).save(str(dst))


def verify(export: Path, decoder: Path, joint: Path, steps: int = 40, seed: int = 331) -> dict:
    """Both graphs against ONNX Runtime over a chain of tokens (so the LSTM state is carried), on random frames as
    loud as real ones."""
    import coremltools as ct
    import onnxruntime as ort
    ref = ort.InferenceSession(str(export / "decoder_joint-model.onnx"), providers=["CPUExecutionProvider"])
    dec, jnt = (ct.models.MLModel(str(p), compute_units=ct.ComputeUnit.CPU_ONLY) for p in (decoder, joint))
    rng = np.random.default_rng(seed)
    blank = n_blank(ref)
    zero = np.zeros((LAYERS, 1, HIDDEN), np.float32)
    h, c, h2, c2 = zero, zero, zero, zero
    token, worst, same = None, 0.0, 0
    for i in range(steps):
        frame = rng.normal(0, FRAME_STD, (1, ENCODER_WIDTH, 1)).astype(np.float32)
        t = np.array([[blank if token is None else token]], np.int32)
        out, _, h, c = ref.run(None, {"encoder_outputs": frame, "targets": t, "target_length": np.array([1], np.int32),
                                      "input_states_1": h, "input_states_2": c})
        d = dec.predict({"targets": t, "target_length": np.array([1], np.int32), "h_in": h2, "c_in": c2})
        h2, c2 = d["h_out"].astype(np.float32), d["c_out"].astype(np.float32)
        j = jnt.predict({"encoder_step": frame, "decoder_step": d["decoder"].astype(np.float32)})
        logits = out.reshape(-1)
        n = len(logits) - DURATIONS
        want = int(logits[:n].argmax())
        ids, top = j["top_k_ids"].reshape(-1).astype(int), j["top_k_logits"].reshape(-1)
        worst = max(worst, float(np.abs(top - logits[ids]).max()))
        same += int(j["token_id"].reshape(-1)[0]) == want and int(j["duration"].reshape(-1)[0]) == int(logits[n:].argmax())
        token = int(rng.integers(0, n - 1))
    return {"steps": steps, "same_answer": same, "worst_logit_gap": round(worst, 4)}


def n_blank(session) -> int:
    """The blank's id: the last class before the durations (the export's shapes are dynamic, so it is read from a run)."""
    zero = np.zeros((LAYERS, 1, HIDDEN), np.float32)
    out = session.run(None, {"encoder_outputs": np.zeros((1, ENCODER_WIDTH, 1), np.float32), "targets": np.zeros((1, 1), np.int32),
                             "target_length": np.array([1], np.int32), "input_states_1": zero, "input_states_2": zero})[0]
    return out.shape[-1] - DURATIONS - 1


def compile_model(package: Path, out: Path) -> None:
    subprocess.run(["xcrun", "coremlcompiler", "compile", str(package), str(out)], check=True, stdout=subprocess.DEVNULL)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--export", type=Path, required=True)
    ap.add_argument("--encoder", type=Path, help="leave out to build and check only the decoder and joint")
    ap.add_argument("--front-end", type=Path)
    ap.add_argument("--notice", type=Path)
    ap.add_argument("--work", type=Path, required=True, help="folder for the .mlpackages")
    ap.add_argument("--out", type=Path)
    a = ap.parse_args(argv)
    a.work.mkdir(parents=True, exist_ok=True)
    w = read_weights(a.export)
    pieces = read_vocab(a.export / "vocab.txt")
    if w["embed"].shape[0] != len(pieces) + 1 or w["out"][0].shape[1] != len(pieces) + 1 + DURATIONS:
        raise SystemExit("the vocabulary and the weights disagree")
    decoder, joint = a.work / "Decoder.mlpackage", a.work / "JointDecisionv3.mlpackage"
    build_decoder(w).save(str(decoder))
    build_joint(w).save(str(joint))
    check = verify(a.export, decoder, joint)
    print(json.dumps(check))
    if check["same_answer"] != check["steps"] or check["worst_logit_gap"] > MAX_LOGIT_GAP:
        raise SystemExit("the Core ML decoder and joint don't answer as the ONNX ones do")
    if not a.encoder:
        return 0
    encoder = a.work / "Encoder.mlpackage"
    rename_encoder(a.encoder, encoder)
    if a.out.exists():
        shutil.rmtree(a.out)
    a.out.mkdir(parents=True)
    for package in (encoder, decoder, joint):
        compile_model(package, a.out)
    shutil.copytree(a.front_end, a.out / "Preprocessor.mlmodelc")
    (a.out / "parakeet_vocab.json").write_text(json.dumps({str(i): p for i, p in enumerate(pieces)}, ensure_ascii=False), encoding="utf-8")
    shutil.copyfile(a.notice, a.out / "NOTICE.txt")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
