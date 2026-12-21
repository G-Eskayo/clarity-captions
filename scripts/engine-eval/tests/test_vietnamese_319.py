"""Vietnamese on Seal's own engine (#319): gipformer, an offline (non-streaming) zipformer, through the same ONNX → Core
ML path as Hebrew. These are the parts with no Core ML in them: the language entries, the normaliser, the offline
greedy decoder against fakes, the fixed-window encoder inputs and the recommendation rule."""
import unicodedata

import numpy as np
import pytest

from zipformer_coreml import decode as zd


# --- FLEURS and the normaliser ----------------------------------------------------------------------------------------

def test_vietnamese_is_a_fleurs_language_with_apples_dictation_locale():
    from edacc_eval.fleurs import LANGUAGES
    assert LANGUAGES["vi"].config == "vi_vn" and LANGUAGES["vi"].locales == ("vi-VN",)


def test_vietnamese_keeps_tone_marks_and_casefolds():
    from edacc_eval.normalize import normalize
    assert normalize("Hà Nội, thủ đô của Việt Nam!", "vi") == "hà nội thủ đô của việt nam"


def test_vietnamese_decomposed_and_composed_input_normalise_alike():
    from edacc_eval.normalize import normalize
    s = "Tiếng Việt"
    assert normalize(unicodedata.normalize("NFD", s), "vi") == normalize(s, "vi") == "tiếng việt"


def test_vietnamese_numbers_and_percent_are_read_out():
    from edacc_eval.normalize import normalize
    assert normalize("Năm 2023 có 15% dân số", "vi") == "năm hai nghìn lẻ hai mươi ba có mười lăm phần trăm dân số"


def test_vietnamese_thousands_dot_and_decimal_comma():
    from edacc_eval.normalize import normalize
    assert normalize("1.000.000 người", "vi") == "một triệu người"
    assert normalize("3,5 mét", "vi") == "ba phẩy năm mét"


def test_vietnamese_filler_hums_are_dropped_but_particles_are_words():
    from edacc_eval.normalize import normalize
    # "ừ" (yes) and "à", "ạ" (particles) are words; "ừm" and "hmm" are hums.
    assert normalize("ừm ừ vâng ạ hmm", "vi") == "ừ vâng ạ"


def _rows(ref, hyp):
    manifest = [{"clip_id": "c1", "reference": ref, "accent": "vi_vn", "group": "g1", "audio_seconds": 1.0}]
    results = [{"clip_id": "c1", "model": "m", "engine": "e", "repeat": 1, "hypothesis": hyp, "audio_seconds": 1.0,
                "processing_seconds": 0.1}]
    return manifest, results


def test_scoring_with_the_vietnamese_normaliser_counts_a_wrong_tone_and_lenient_ignores_it():
    from edacc_eval.normalize import normalize, strip_accents
    from edacc_eval.report_hebrew import score_hebrew
    m, r = _rows("Tôi đi chợ", "tôi đi chờ")
    cell = score_hebrew(m, r, normalizer=lambda t: normalize(t, "vi"), lenient=strip_accents)["vi_vn"].cells["m"]
    assert cell.wer.value == pytest.approx(1 / 3)
    assert cell.cer.value == pytest.approx(1 / 10)  # "tôi đi chợ": 10 characters with spaces, one wrong
    assert cell.lenient_wer.value == 0 and cell.lenient_cer.value == 0


def test_scoring_still_defaults_to_hebrew():
    from edacc_eval.report_hebrew import score_hebrew
    m, r = _rows("שלום", "שלום")
    assert score_hebrew(m, r)["vi_vn"].cells["m"].wer.value == 0


# --- offline decoding -------------------------------------------------------------------------------------------------

def test_encoder_inputs_for_an_offline_export_are_a_fixed_window_and_its_length():
    from zipformer_coreml.convert import encoder_inputs, is_offline
    config = {"model_type": "zipformer-transducer", "sample_rate": 16000}
    assert is_offline(config)
    assert encoder_inputs(config, frames=3000) == {"x": ((1, 3000, 80), np.float32), "x_lens": ((1,), np.int64)}
    assert not is_offline({"states": [], "feature_dim": 80})


def test_offline_windows_cover_every_frame_and_the_last_one_is_padded():
    assert zd.offline_windows(0, 3000) == []
    assert zd.offline_windows(2999, 3000) == [(0, 2999)]
    assert zd.offline_windows(3000, 3000) == [(0, 3000)]
    assert zd.offline_windows(7001, 3000) == [(0, 3000), (3000, 6000), (6000, 7001)]


def test_offline_encoder_input_pads_to_the_window_and_passes_the_true_length():
    frames = np.ones((5, 80), np.float32)
    x, n = zd.pad_window(frames, 8)
    assert x.shape == (1, 8, 80) and n.tolist() == [5]
    assert np.all(x[0, :5] == 1) and np.all(x[0, 5:] == 0)
    with pytest.raises(ValueError):
        zd.pad_window(np.ones((9, 80), np.float32), 8)


class FakeOffline:
    """An encoder whose output frame t carries a scripted token in channel 0, for `n` valid frames."""

    def __init__(self, tokens_per_frame, valid):
        self.script, self.valid = tokens_per_frame, valid
        self.contexts = []

    def encode(self, x, x_lens):
        out = np.zeros((1, len(self.script) + 3, 4), np.float32)  # 3 padded frames carrying junk
        out[0, :len(self.script), 0] = self.script
        out[0, len(self.script):, 0] = 9
        return out, np.array([self.valid])

    def decode(self, context):
        self.contexts.append(context.tolist())
        return np.array([[float(context[0, -1])]], np.float32)

    def join(self, enc, dec):
        logits = np.zeros((1, 10), np.float32)
        logits[0, int(enc[0, 0])] = 1.0
        return logits


def test_offline_greedy_reads_only_the_valid_frames_one_token_each():
    fake = FakeOffline([0, 5, 0, 7, 7], valid=5)
    toks = zd.greedy_offline(fake.encode(None, None), fake.decode, fake.join)
    assert toks == [5, 7, 7]  # the padded frames' 9s never appear
    assert fake.contexts == [[[-1, 0]], [[0, 5]], [[5, 7]], [[7, 7]]]


def test_offline_greedy_carries_the_context_across_windows():
    fake = FakeOffline([5, 0], valid=2)
    ctx = zd.initial_context()
    toks, ctx = zd.greedy_offline(fake.encode(None, None), fake.decode, fake.join, context=ctx, return_context=True)
    toks2 = zd.greedy_offline(fake.encode(None, None), fake.decode, fake.join, context=ctx)
    assert toks == [5] and toks2 == [5] and ctx.tolist() == [[0, 5]]


# --- naming and the recommendation rule ------------------------------------------------------------------------------

def test_model_names_keep_hebrews_and_give_vietnamese_its_own():
    from zipformer_coreml.report import HEBREW, VIETNAMESE
    from zipformer_coreml.run import model_name
    assert model_name("pal4") == "zipformer2-66m-he-coreml-pal4" == HEBREW.model_name("pal4")
    assert VIETNAMESE.model_name("pal4") == "gipformer1.5-68m-vi-coreml-pal4"


def _cell(cer, lo, hi):
    from edacc_eval.report_hebrew import HebrewCell, Rate
    r = Rate(cer, lo, hi)
    return HebrewCell(wer=r, cer=r, lenient_wer=r, lenient_cer=r, words=1, chars=1, sub=0, dele=0, ins=0, clips=1,
                      groups=1, audio_seconds=1, processing_seconds=1)


def test_vietnamese_picks_the_smallest_build_whose_interval_overlaps_the_onnx_fp32_reference():
    from zipformer_coreml.report import VIETNAMESE, choose
    p = VIETNAMESE
    scores = {s: {p.reference: _cell(0.06, 0.05, 0.07), p.apple: _cell(0.05, 0.04, 0.06),
                  p.model_name("fp16"): _cell(0.06, 0.05, 0.07), p.model_name("pal4"): _cell(0.065, 0.055, 0.075),
                  p.model_name("pal2"): _cell(0.30, 0.25, 0.35)} for s in p.sets}
    sizes = {"fp16": 135e6, "pal4": 38e6, "pal2": 22e6}
    # Apple is a little better here: that does not block the pack (ADR 0032: the next step is work that beats it),
    # it is reported, not used to pick the build.
    assert choose(scores, sizes, p) == "pal4"
    del scores[p.sets[0]][p.reference]
    assert choose(scores, sizes, p) is None  # no reference, no pick


def test_sherpa_model_files_default_to_int8_and_fp32_is_the_plain_export():
    from pathlib import Path
    from edacc_eval.sherpa_run import model_files
    assert model_files(Path("m"))["encoder"] == Path("m/encoder.int8.onnx")
    assert model_files(Path("m"), "fp32") == {p: Path(f"m/{p}.onnx") for p in ("encoder", "decoder", "joiner")}
    with pytest.raises(ValueError):
        model_files(Path("m"), "fp16")


def test_the_vietnamese_report_is_written_with_a_latency_folder(tmp_path):
    """Regression: a latency folder used to shadow the profile inside write() (#319)."""
    import json
    from zipformer_coreml.report import VIETNAMESE, write
    p = VIETNAMESE
    shard = tmp_path / "shards" / "vi" / "shard-001"
    shard.mkdir(parents=True)
    (tmp_path / "shards" / "vi" / "index.json").write_text(json.dumps({"shards": ["shard-001"]}))
    (shard / "manifest.jsonl").write_text(json.dumps({"clip_id": "c1", "reference": "Tôi đi chợ", "accent": "vi_vn",
                                                      "group": "g", "audio_seconds": 2.0}) + "\n")
    (tmp_path / "results").mkdir()
    lines = [{"clip_id": "c1", "model": m, "engine": e, "repeat": 1, "hypothesis": "tôi đi chợ", "audio_seconds": 2.0,
              "processing_seconds": 0.1}
             for m, e in [(p.reference, "sherpa-onnx"), (p.apple, "apple-dictation"), (p.model_name("pal4"), "coreml")]]
    (tmp_path / "results" / "r.jsonl").write_text("".join(json.dumps(x, ensure_ascii=False) + "\n" for x in lines))
    (tmp_path / "builds" / "pal4").mkdir(parents=True)
    (tmp_path / "builds" / "pal4" / "sizes.json").write_text(json.dumps({"Encoder": 40e6, "Decoder": 2e6}))
    (tmp_path / "lat").mkdir()
    (tmp_path / "lat" / "pal4.json").write_text(json.dumps({
        "variant": "pal4", "offline": True, "load_seconds": 1.0, "chunk_compute_ms_median": 70.0,
        "chunk_compute_ms_p95": 80.0, "x_realtime": 150.0, "peak_rss_mb": 600.0}))
    out = tmp_path / "r.md"
    assert write(tmp_path / "shards", tmp_path / "results", tmp_path / "builds", tmp_path / "lat", out,
                 profile=p) == "pal4"
    text = out.read_text()
    assert "FLEURS vi (read speech)" in text and "| Core ML 4-bit palettized | 1.00 s | 70 ms, 80 ms | 150× |" in text
