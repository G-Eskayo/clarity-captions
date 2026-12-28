"""Malay fine-tune report (#453): paired against Apple and against stock Scicom, on the clips both finished."""
from vi_finetune import ms_report


def _rows():
    refs = {f"c{i}": "saya makan nasi goreng hari ini" for i in range(12)}
    manifest = [{"clip_id": k, "reference": v, "group": f"s{i // 2}", "language": "ms"}
                for i, (k, v) in enumerate(refs.items())]
    res = []
    for k in refs:
        res.append({"clip_id": k, "engine": "apple-dictation", "model": "apple-ms-MY",
                    "hypothesis": "saya makan nasi goreng hari itu"})          # 1 error in 6
        res.append({"clip_id": k, "engine": "sherpa-onnx", "model": "base",
                    "hypothesis": "saya makan nasi goreng hari itu"})          # 1 error
        if k != "c11":                                                         # the fine-tune missed one clip
            res.append({"clip_id": k, "engine": "sherpa-onnx", "model": "ft",
                        "hypothesis": "saya makan nasi goreng hari ini"})      # none
    return manifest, res


def test_fine_tune_is_paired_with_the_base_on_common_clips_only():
    manifest, res = _rows()
    s = ms_report.score(manifest, res, "base")
    assert s["vs_base"]["ft"]["clips"] == 11
    d, lo, hi = s["vs_base"]["ft"]["wer"]
    assert abs(d + 1 / 6) < 1e-9 and hi < 0
    assert "base" not in s["vs_base"]
    assert s["vs_apple"]["ft"]["diff"] < 0 and s["models"]["ft"]["wer"] == 0


def test_render_names_the_base_and_apple():
    manifest, res = _rows()
    md = ms_report.render(ms_report.score(manifest, res, "base"), len(manifest))
    assert "Minus `base`" in md and "(Apple)" in md and "(base)" in md
    assert md.index("| `ft` |") < md.index("| `base` |")  # best first
