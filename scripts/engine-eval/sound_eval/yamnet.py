"""YAMNet (LiteRT) over WAV files, in the same output format as scripts/sound-labels/apple-classify.swift.

  python -m sound_eval.yamnet yamnet.tflite OUT.json a.wav b.wav ...      # needs ai-edge-litert

The model is Google's, Apache 2.0, as MediaPipe hosts it; its class names are inside the file. It hears 0.975 s at a
time; windows overlap by half, as Apple's do.
"""
from __future__ import annotations

import json
import sys
import wave
import zipfile

import numpy as np

from . import MAPS

WINDOW = 15600      # samples at 16 kHz, the model's fixed input


def main(model: str, out: str, files: list[str]) -> None:
    from ai_edge_litert.interpreter import Interpreter
    with zipfile.ZipFile(model) as z:
        names = z.read("yamnet_label_list.txt").decode().splitlines()
    keep = {i: n for i, n in enumerate(names) if n in MAPS["yamnet"]["exact"] or n in MAPS["yamnet"]["wide"]}
    net = Interpreter(model_path=model)
    net.allocate_tensors()
    given, got = net.get_input_details()[0], net.get_output_details()[0]
    if got["shape"][-1] != len(names):
        sys.exit(f"{len(names)} names for {got['shape']} outputs")
    result = {}
    for f in files:
        with wave.open(f) as w:
            assert (w.getframerate(), w.getnchannels(), w.getsampwidth()) == (16000, 1, 2), f
            audio = np.frombuffer(w.readframes(w.getnframes()), np.int16).astype(np.float32) / 32768
        rows = []
        for i in range(0, len(audio) - WINDOW + 1, WINDOW // 2):
            net.set_tensor(given["index"], audio[i:i + WINDOW].reshape(given["shape"]))
            net.invoke()
            s = net.get_tensor(got["index"]).ravel()
            rows.append([round((i + WINDOW) / 16000, 3), {n: round(float(s[k]), 4) for k, n in keep.items() if s[k] >= .05}])
        if not rows:
            sys.exit(f"{f}: no windows")
        result[f] = {"window": WINDOW / 16000, "overlap": 0.5, "rows": rows}
    json.dump(result, open(out, "w"))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3:])
