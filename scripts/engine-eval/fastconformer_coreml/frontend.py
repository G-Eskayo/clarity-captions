"""NeMo's AudioToMelSpectrogramPreprocessor for the per-language FastConformers (#320), in numpy: 16 kHz, preemphasis
0.97, symmetric Hann 400 centred in a 512 FFT, hop 160, `torch.stft(center=True)` zero padding, power spectrum, 80
Slaney mels (0-8 kHz), log(x + 2^-24), then per-feature normalisation over the valid frames (unbiased std + 1e-5).
Frames past the valid ones are 0, NeMo's pad value. No dither (inference).

O(n) time and memory in the samples."""
from __future__ import annotations

import math

import numpy as np

SR, N_FFT, WIN, HOP, PREEMPH = 16000, 512, 400, 160, 0.97
LOG_GUARD, STD_EPS = 2.0 ** -24, 1e-5


def slaney_filterbank(n_mels: int = 80, sr: int = SR, n_fft: int = N_FFT) -> np.ndarray:
    """librosa.filters.mel(sr, n_fft, n_mels, fmin=0, fmax=sr/2, htk=False, norm="slaney"), (n_mels, n_fft/2+1)."""
    f_sp, min_log_hz = 200.0 / 3.0, 1000.0
    min_log_mel, log_step = min_log_hz / f_sp, math.log(6.4) / 27.0

    def hz_to_mel(hz):
        return min_log_mel + math.log(hz / min_log_hz) / log_step if hz >= min_log_hz else hz / f_sp

    def mel_to_hz(m):
        return min_log_hz * math.exp(log_step * (m - min_log_mel)) if m >= min_log_mel else f_sp * m

    lo, hi = hz_to_mel(0.0), hz_to_mel(sr / 2)
    pts = np.array([mel_to_hz(lo + i * (hi - lo) / (n_mels + 1)) for i in range(n_mels + 2)])
    freqs = np.arange(n_fft // 2 + 1) * sr / n_fft
    fdiff = np.diff(pts)
    ramps = pts[:, None] - freqs[None, :]
    lower = -ramps[:-2] / fdiff[:-1, None]
    upper = ramps[2:] / fdiff[1:, None]
    fb = np.maximum(0, np.minimum(lower, upper))
    return fb * (2.0 / (pts[2:] - pts[:-2]))[:, None]


_FB = {}
_WINDOW = np.pad(0.5 * (1 - np.cos(2 * np.pi * np.arange(WIN) / (WIN - 1))), ((N_FFT - WIN) // 2,) * 2)


def features(audio: np.ndarray, frames: int | None = None, n_mels: int = 80) -> tuple[np.ndarray, int]:
    """(n_mels, T) float32 features and the valid frame count `len(audio) // 160`. With `frames`, the result is
    zero-padded to that fixed window (ValueError if the audio needs more)."""
    x = np.asarray(audio, np.float64).ravel()
    valid = len(x) // HOP  # NeMo get_seq_len: (n + 2*256 - 512) // 160, the last STFT frame is masked
    if frames is not None and valid > frames:
        raise ValueError(f"{len(x)} samples need {valid} frames, more than the window's {frames}")
    y = np.concatenate([x[:1], x[1:] - PREEMPH * x[:-1]])
    padded = np.pad(y, (N_FFT // 2, N_FFT // 2))
    view = np.lib.stride_tricks.sliding_window_view(padded, N_FFT)[::HOP][:valid]
    spec = np.fft.rfft(view * _WINDOW, n=N_FFT)
    power = spec.real ** 2 + spec.imag ** 2
    fb = _FB.setdefault(n_mels, slaney_filterbank(n_mels))
    logmel = np.log(power @ fb.T + LOG_GUARD).T                      # (n_mels, valid)
    mean = logmel.mean(axis=1, keepdims=True)
    std = logmel.std(axis=1, ddof=1, keepdims=True) if valid > 1 else np.zeros_like(mean)
    norm = (logmel - mean) / (std + STD_EPS)
    out = np.zeros((n_mels, frames or valid), np.float32)
    out[:, :valid] = norm
    return out, valid
