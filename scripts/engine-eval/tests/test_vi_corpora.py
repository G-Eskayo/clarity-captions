"""Round-2 Vietnamese training data (#319): held-out sentences can't leak into training, dev is a fixed slice, merged
corpora keep every clip's frames. Each test tries to break one of those."""
import io
import json

import numpy as np
import pytest

torch = pytest.importorskip("torch")
pytest.importorskip("torchaudio")
spm = pytest.importorskip("sentencepiece")
sf = pytest.importorskip("soundfile")

from vi_finetune import corpora  # noqa: E402


@pytest.fixture(scope="module")
def bpe(tmp_path_factory):
    d = tmp_path_factory.mktemp("bpe")
    text = d / "t.txt"
    text.write_text("\n".join(["XIN CHÀO CÁC BẠN", "TÔI KHÔNG HIỂU BẠN NÓI", "MỘT HAI BA BỐN NĂM",
                               "CÁCH ĐỂ ĐI", "HÔM NAY TRỜI ĐẸP"] * 20), encoding="utf-8")
    spm.SentencePieceTrainer.train(input=str(text), model_prefix=str(d / "bpe"), vocab_size=40,
                                   character_coverage=1.0, model_type="unigram", minloglevel=2)
    return d / "bpe.model"


def _wav(seconds, sr=8000):
    buf = io.BytesIO()
    t = np.arange(int(seconds * sr)) / sr
    sf.write(buf, (0.1 * np.sin(2 * np.pi * 220 * t)).astype(np.float32), sr, format="WAV")
    return buf.getvalue()


def test_held_out_sentences_never_reach_training_whatever_their_punctuation(tmp_path, bpe):
    heldout = {corpora.text_key("Tôi không hiểu bạn nói.")}
    rows = [("a.mp3", _wav(1.5), "TÔI KHÔNG HIỂU, bạn nói!"),   # same sentence, other case and punctuation
            ("b.mp3", _wav(1.5), "cách để đi"),
            ("c.mp3", _wav(1.5), "  "),                          # empty after normalising
            ("d.mp3", b"not audio", "hôm nay trời đẹp"),         # unreadable
            ("e.mp3", _wav(31), "xin chào các bạn")]             # past the 30 s window
    s = corpora.prepare_fosd(rows, bpe, tmp_path, heldout=heldout)
    texts = [json.loads(line)["text"] for sp in ("train", "dev") for line in open(tmp_path / f"{sp}.jsonl")]
    assert texts == ["CÁCH ĐỂ ĐI"]
    assert s["dropped"] == {"a held-out test sentence": 1, "empty text": 1, "unreadable audio": 1,
                            "longer than 30 s": 1}


def test_real_heldout_list_covers_both_test_sets_and_holds_no_text():
    d = json.loads(corpora.HELDOUT.read_text(encoding="utf-8"))
    assert len(d["fleurs_test"]) == 347 and len(d["vivos_test"]) >= 700
    for h in d["fleurs_test"] + d["vivos_test"]:
        assert len(h) == 16 and int(h, 16) >= 0


def test_dev_slice_is_fixed_and_about_one_in_25():
    names = [f"FPTOpenSpeechData_Set001_V0.1_{i:06d}.mp3" for i in range(20000)]
    dev = [n for n in names if corpora.is_dev(n)]
    assert dev == [n for n in names if corpora.is_dev(n)]
    assert 0.03 < len(dev) / len(names) < 0.05


@pytest.mark.parametrize("frames,tokens,want", [(400, [1] * 100, None), (400, [1] * 101, "more tokens than encoder frames"),
                                                (3001, [1], "longer than 30 s"), (3000, [1], None), (10, [], "empty text")])
def test_keep_rules(frames, tokens, want):
    assert corpora.keep(frames, tokens, "k", set()) == want


def test_merge_rebases_offsets_and_keeps_every_frame(tmp_path):
    srcs = []
    for name, n in (("fleurs", 3), ("fosd", 2)):
        d = tmp_path / name
        d.mkdir()
        rows, feats, off = [], [], 0
        for i in range(n):
            f = np.full((5 + i, 80), float(len(srcs) * 10 + i), np.float16)
            rows.append({"clip": f"c{i}", "sentence": "s", "offset": off, "frames": len(f), "text": "X", "tokens": [1]})
            feats.append(f)
            off += len(f)
        corpora._write(d, "train", feats, rows)
        srcs.append(d)
    corpora.merge(srcs, tmp_path / "m")
    f = np.load(tmp_path / "m" / "train.feats.npy")
    rows = [json.loads(line) for line in open(tmp_path / "m" / "train.jsonl")]
    assert [r["clip"] for r in rows] == ["fleurs:c0", "fleurs:c1", "fleurs:c2", "fosd:c0", "fosd:c1"]
    for r, want in zip(rows, (0, 1, 2, 10, 11)):
        block = f[r["offset"]:r["offset"] + r["frames"]]
        assert block.shape[0] == r["frames"] and np.all(block == want)
    assert not (tmp_path / "m" / "dev.jsonl").read_text()
