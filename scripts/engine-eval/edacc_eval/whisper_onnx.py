"""#204: a Whisper encoder/decoder ONNX export (the Optimum / transformers.js layout: encoder_model + a merged
decoder with use_cache_branch) run by ONNX Runtime, greedy, with our own log-mel front end and byte-level BPE decode.

The export is read as data; no transformers, PyTorch or upstream Whisper code runs. The front end follows Whisper's
published recipe (16 kHz, 30 s window, 400-point Hann STFT, hop 160, Slaney mel filters, log10, clamp to max-8,
(x+4)/4); tests/test_whisper_onnx.py checks the pieces that can be checked without the model.
"""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np

SR, N_FFT, HOP, CHUNK = 16000, 400, 160, 30 * 16000


def _hz_to_mel(f):
    f = np.asarray(f, dtype=np.float64)
    lin = f / (200.0 / 3)
    log = 15.0 + np.log(np.maximum(f, 1e-10) / 1000.0) / (np.log(6.4) / 27.0)
    return np.where(f >= 1000.0, log, lin)


def _mel_to_hz(m):
    m = np.asarray(m, dtype=np.float64)
    lin = m * (200.0 / 3)
    log = 1000.0 * np.exp((np.log(6.4) / 27.0) * (m - 15.0))
    return np.where(m >= 15.0, log, lin)


def mel_filters(n_mels: int, n_fft: int = N_FFT, sr: int = SR) -> np.ndarray:
    """Slaney-scale, Slaney-normalised triangular filters, (n_mels, n_fft // 2 + 1), as librosa.filters.mel."""
    freqs = np.linspace(0, sr / 2, n_fft // 2 + 1)
    pts = _mel_to_hz(np.linspace(_hz_to_mel(0.0), _hz_to_mel(sr / 2), n_mels + 2))
    fdiff = np.diff(pts)
    ramps = pts[:, None] - freqs[None, :]
    lower = -ramps[:-2] / fdiff[:-1, None]
    upper = ramps[2:] / fdiff[1:, None]
    w = np.maximum(0, np.minimum(lower, upper))
    w *= (2.0 / (pts[2:n_mels + 2] - pts[:n_mels]))[:, None]
    return w.astype(np.float32)


def log_mel(audio: np.ndarray, n_mels: int) -> np.ndarray:
    """(1, n_mels, 3000) features for one clip of at most 30 s (padded with zeros to 30 s)."""
    x = np.zeros(CHUNK, dtype=np.float32)
    a = np.asarray(audio, dtype=np.float32)[:CHUNK]
    x[:len(a)] = a
    x = np.pad(x, N_FFT // 2, mode="reflect")
    window = (0.5 - 0.5 * np.cos(2 * np.pi * np.arange(N_FFT) / N_FFT)).astype(np.float32)  # periodic Hann
    n = 1 + (len(x) - N_FFT) // HOP
    frames = np.lib.stride_tricks.as_strided(x, (n, N_FFT), (x.strides[0] * HOP, x.strides[0]))
    power = np.abs(np.fft.rfft(frames * window, axis=1)) ** 2          # (n, 201)
    mel = mel_filters(n_mels) @ power[:-1].T                             # drop the last frame: 3000
    logm = np.log10(np.maximum(mel, 1e-10))
    logm = np.maximum(logm, logm.max() - 8.0)
    return ((logm + 4.0) / 4.0)[None].astype(np.float32)


def _byte_decoder() -> dict:
    """GPT-2's byte <-> printable-unicode map, inverted."""
    bs = list(range(ord("!"), ord("~") + 1)) + list(range(ord("¡"), ord("¬") + 1)) + list(range(ord("®"), ord("ÿ") + 1))
    cs = bs[:]
    n = 0
    for b in range(256):
        if b not in bs:
            bs.append(b)
            cs.append(256 + n)
            n += 1
    return {chr(c): b for b, c in zip(bs, cs)}


class BPEDecoder:
    def __init__(self, vocab_json: Path):
        self.id_to_token = {i: t for t, i in json.loads(Path(vocab_json).read_text(encoding="utf-8")).items()}
        self.bytes = _byte_decoder()

    def decode(self, ids) -> str:
        raw = bytearray()
        for i in ids:
            tok = self.id_to_token.get(int(i))
            if tok is None:
                continue  # special and timestamp tokens are not in vocab.json
            raw.extend(self.bytes[ch] for ch in tok)
        return raw.decode("utf-8", errors="replace").strip()


class WhisperOnnx:
    def __init__(self, folder: Path, language: str, threads: int = 8, max_tokens: int = 224):
        import onnxruntime as ort
        folder = Path(folder)
        cfg = json.loads((folder / "config.json").read_text())
        added = json.loads((folder / "added_tokens.json").read_text())
        opts = ort.SessionOptions()
        opts.intra_op_num_threads = threads
        self.enc = ort.InferenceSession(str(folder / "encoder_model_quantized.onnx"), opts,
                                        providers=["CPUExecutionProvider"])
        self.dec = ort.InferenceSession(str(folder / "decoder_model_merged_quantized.onnx"), opts,
                                        providers=["CPUExecutionProvider"])
        self.n_mels, self.layers = cfg["num_mel_bins"], cfg["decoder_layers"]
        self.heads, self.head_dim = cfg["decoder_attention_heads"], cfg["d_model"] // cfg["decoder_attention_heads"]
        self.prompt = [added["<|startoftranscript|>"], added[f"<|{language}|>"], added["<|transcribe|>"],
                       added["<|notimestamps|>"]]
        self.eot = added["<|endoftext|>"]
        self.first_special = min(added.values())
        self.max_tokens = max_tokens
        self.bpe = BPEDecoder(folder / "vocab.json")
        self.past_names = [i.name for i in self.dec.get_inputs() if i.name.startswith("past_key_values")]

    def transcribe(self, audio: np.ndarray) -> str:
        hidden = self.enc.run(None, {"input_features": log_mel(audio, self.n_mels)})[0]
        empty = np.zeros((1, self.heads, 0, self.head_dim), dtype=np.float32)
        past = {n: empty for n in self.past_names}
        ids, out = list(self.prompt), []
        feed_ids = np.array([ids], dtype=np.int64)
        out_names = [o.name for o in self.dec.get_outputs()]
        for step in range(self.max_tokens):
            res = dict(zip(out_names, self.dec.run(None, {"input_ids": feed_ids, "encoder_hidden_states": hidden,
                                                          "use_cache_branch": np.array([step > 0]), **past})))
            logits = res["logits"][0, -1]
            if step == 0:
                logits[self.eot] = -np.inf  # Whisper's begin-suppress: no empty transcript
            nxt = int(logits.argmax())
            if nxt == self.eot:
                break
            out.append(nxt)
            for n in self.past_names:
                pres = n.replace("past_key_values", "present")
                if step == 0 or ".decoder." in n:
                    past[n] = res[pres]  # the encoder cache is set once, on the first step
            feed_ids = np.array([[nxt]], dtype=np.int64)
        return self.bpe.decode([i for i in out if i < self.first_special])
