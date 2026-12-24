"""The NeMo FastConformer front end (#320) in numpy, and greedy CTC decoding. The mel is checked against onnx-asr's
ONNX export of NeMo's AudioToMelSpectrogramPreprocessor (nemo80), read as data with ONNX Runtime; that check skips
where onnx-asr isn't installed."""
import numpy as np
import pytest

from fastconformer_coreml import frontend
from fastconformer_coreml.ctc import Vocab, greedy

rng = np.random.default_rng(320)


def _speechlike(seconds: float) -> np.ndarray:
    t = np.arange(int(16000 * seconds)) / 16000
    x = 0.3 * np.sin(2 * np.pi * 220 * t) * (1 + np.sin(2 * np.pi * 3 * t)) + 0.05 * rng.standard_normal(len(t))
    return x.astype(np.float32)


def test_frame_count_is_nemo_center_padded():
    for n in (16000, 16159, 16160, 3 * 16000 + 7):
        feats, length = frontend.features(np.zeros(n, np.float32) + 0.01 * rng.standard_normal(n).astype(np.float32))
        assert length == n // 160  # NeMo get_seq_len: no +1, the last STFT frame is padding
        assert feats.shape == (80, length)


def test_per_feature_normalisation_gives_zero_mean_unit_std_rows():
    feats, length = frontend.features(_speechlike(2.0))
    np.testing.assert_allclose(feats.mean(axis=1), 0, atol=1e-4)
    np.testing.assert_allclose(feats.std(axis=1, ddof=1), 1, atol=1e-2)


def test_window_pads_with_zeros_after_the_valid_frames():
    feats, length = frontend.features(_speechlike(1.0), frames=300)
    assert feats.shape == (80, 300)
    assert length == 100
    assert np.all(feats[:, length:] == 0)
    with pytest.raises(ValueError):
        frontend.features(_speechlike(4.0), frames=300)


def test_silence_does_not_blow_up():
    feats, _ = frontend.features(np.zeros(8000, np.float32))
    assert np.all(np.isfinite(feats))


def test_matches_nemo80_preprocessor_export():
    ort = pytest.importorskip("onnxruntime")
    onnx_asr = pytest.importorskip("onnx_asr")
    from importlib.resources import files
    path = files(onnx_asr.preprocessors).joinpath("data").joinpath("nemo80.onnx")
    s = ort.InferenceSession(str(path), providers=["CPUExecutionProvider"])
    for seconds in (0.7, 3.3):
        x = _speechlike(seconds)
        want, wl = s.run(None, {"waveforms": x[None], "waveforms_lens": np.array([len(x)], np.int64)})
        got, gl = frontend.features(x)
        assert gl == int(wl[0])
        np.testing.assert_allclose(got, want[0, :, :gl], atol=2e-3)


# --- greedy CTC ---------------------------------------------------------------------------------------------------

VOCAB = "<unk> 0\n▁مر 1\nحبا 2\n▁بك 3\nم 4\n<blk> 5\n"


def test_vocab_reads_ids_and_finds_blank(tmp_path):
    p = tmp_path / "vocab.txt"
    p.write_text(VOCAB, encoding="utf-8")
    v = Vocab.load(p)
    assert v.blank == 5 and v.tokens[1] == "▁مر" and len(v.tokens) == 6


def test_greedy_collapses_repeats_and_drops_blanks(tmp_path):
    p = tmp_path / "vocab.txt"
    p.write_text(VOCAB, encoding="utf-8")
    v = Vocab.load(p)
    ids = [5, 1, 1, 5, 2, 2, 5, 5, 3, 5, 4, 4]
    lp = np.full((len(ids), 6), -10.0, np.float32)
    lp[np.arange(len(ids)), ids] = 0
    assert greedy(lp, v) == "مرحبا بكم"


def test_greedy_keeps_a_repeat_split_by_blank_and_respects_length(tmp_path):
    p = tmp_path / "vocab.txt"
    p.write_text(VOCAB, encoding="utf-8")
    v = Vocab.load(p)
    ids = [4, 5, 4, 1, 1]
    lp = np.full((len(ids), 6), -10.0, np.float32)
    lp[np.arange(len(ids)), ids] = 0
    assert greedy(lp, v, length=3) == "مم"


def test_provisional_arabic_normaliser_strips_tashkeel_alef_forms_digits_and_punctuation():
    from fastconformer_coreml.run import normalize_ar_provisional as n
    assert n("إِنَّ الكِتابَ، جـميلٌ!") == n("ان الكتاب جميل") == "ان الكتاب جميل"
    assert n("في عام ٢٠٢٠ أو آخر") == "في عام 2020 او اخر"
    assert n("على  مستشفى") == "علي مستشفي"


def test_output_frames_follow_the_model_subsampling():
    # #428: IndicConformer subsamples 4x (750 rows for a 3,000-frame window); NVIDIA's FastConformers 8x. Assuming 8x
    # cut every Hindi clip in half (54% WER on the first Core ML score).
    from fastconformer_coreml.shard import output_frames
    assert output_frames(3000, 4) == 750 and output_frames(3000, 8) == 375
    assert output_frames(101, 4) == 26 and output_frames(101, 8) == 13
    assert output_frames(1, 4) == 1 and output_frames(5, 4) == 2
