"""#204: Serbian script table, transliteration and the script-independent normaliser. Tries to break them."""
import json
from types import SimpleNamespace

import pytest

from edacc_eval import serbian as sr
from edacc_eval.serbian import normalize_sr, to_cyrillic, to_latin


# --- the table -----------------------------------------------------------------------------------------------------

def test_table_has_the_30_letters_both_ways():
    t = sr.load_table()
    assert len(t.cyr_to_lat) == 30
    assert sorted(t.lat_to_cyr) == sorted(t.cyr_to_lat.values())
    assert set("qwxy") & t.latin_letters == set()


def test_split_rows_never_shadow_a_plain_word():
    t = sr.load_table()
    for lat, cyr in t.splits:
        assert to_latin(cyr) == lat  # each split row reads back to its own Latin


@pytest.mark.parametrize("line", ["letter\tа", "word\tа\ta", "letter\tА\ta", "letter\tа\tA"])
def test_a_bad_table_line_is_refused(tmp_path, line):
    p = tmp_path / "t.tsv"
    p.write_text(line + "\n", encoding="utf-8")
    with pytest.raises(ValueError):
        sr.load_table(p)


def test_a_repeated_letter_is_refused(tmp_path):
    p = tmp_path / "t.tsv"
    p.write_text("letter\tа\ta\nletter\tб\ta\n", encoding="utf-8")
    with pytest.raises(ValueError):
        sr.load_table(p)


# --- Cyrillic -> Latin ---------------------------------------------------------------------------------------------

@pytest.mark.parametrize("cyr,lat", [
    ("Љубав", "Ljubav"), ("ЉУБАВ", "LJUBAV"), ("Њујорк", "Njujork"), ("ЊЕГОШ", "NJEGOŠ"), ("Џеп", "Džep"),
    ("ЏЕП", "DŽEP"), ("ЉЉ", "LJLJ"), ("Љ", "Lj"), ("Љ.", "Lj."), ("ЉЉ.", "LJLJ."), ("ПЉ", "PLJ"),
    ("ђак ћуп чаша шума жаба", "đak ćup čaša šuma žaba"),
    ("Шенгенска зона, међутим", "Šengenska zona, međutim"),
])
def test_cyrillic_to_latin(cyr, lat):
    assert to_latin(cyr) == lat


def test_digits_punctuation_and_other_scripts_pass_through():
    assert to_latin("COVID-19, 3.5 km — „да“!") == "COVID-19, 3.5 km — „da“!"
    assert to_latin("Россия ы я") == "Rossiя ы я"  # Russian-only letters are not Serbian: left as they are


def test_decomposed_input_is_composed_first():
    assert to_latin("Ц̆") == to_latin("Ц̆")  # no crash on a stray combining mark
    assert to_cyrillic("č") == "ч"  # "č" typed as c + combining caron


# --- Latin -> Cyrillic ---------------------------------------------------------------------------------------------

@pytest.mark.parametrize("lat,cyr", [
    ("ljubav", "љубав"), ("Ljubav", "Љубав"), ("LJUBAV", "ЉУБАВ"), ("lJubav", "љубав"),
    ("njegoš", "његош"), ("NJEGOŠ", "ЊЕГОШ"), ("džep", "џеп"), ("DŽEP", "ЏЕП"), ("Džep", "Џеп"),
    ("odžak", "оџак"), ("nadžak", "наџак"),           # real џ after od/nad
    ("nadživeti", "надживети"), ("Nadživeti", "Надживети"), ("NADŽIVETI", "НАДЖИВЕТИ"),
    ("podžupan", "поджупан"), ("odžaliti", "оджалити"), ("nadžnjeti", "наджњети"),
    ("injekcija", "инјекција"), ("konjugacija", "конјугација"), ("konjunkcija", "конјункција"),
    ("vanjezički", "ванјезички"), ("konj", "коњ"), ("konja", "коња"),
    ("odjeća", "одјећа"), ("Djordje", "Дјордје"),     # dj is never đ
    ("đak", "ђак"),
])
def test_latin_to_cyrillic(lat, cyr):
    assert to_cyrillic(lat) == cyr


def test_ligature_code_points_read_as_two_letters():
    assert to_cyrillic("ǈubav ǋegoš ǆep Ǆ") == "Љубав Његош џеп Џ"
    assert to_latin("Љубав") == to_latin(to_cyrillic("ǈubav"))


@pytest.mark.parametrize("text", ["Washington", "Xbox", "New York", "Wi-Fi", "Häagen"])
def test_foreign_words_with_non_serbian_letters_stay_latin(text):
    assert to_cyrillic(text) == text  # the whole token, so "Wi-Fi" is not half Cyrillic


def test_mixed_sentence_keeps_only_the_foreign_word():
    assert to_cyrillic("Idem u New York sutra") == "Идем у New York сутра"


def test_foreign_word_of_serbian_letters_is_transliterated_letter_by_letter():
    # Documented: no dictionary, so "Hello" is treated as Serbian letters, like every Serbian word.
    assert to_cyrillic("Hello") == "Хелло"


@pytest.mark.parametrize("tok", ["ana@gmail.com", "https://rts.rs/vesti", "www.b92.net"])
def test_emails_and_links_stay_latin(tok):
    assert to_cyrillic(f"piši {tok} danas") == f"пиши {tok} данас"


def test_whitespace_digits_and_punctuation_are_untouched():
    s = "  Broj 42,\tdan\n„Da!“  "
    assert to_cyrillic(s) == "  Број 42,\tдан\n„Да!“  "


def test_word_with_digits_inside():
    assert to_cyrillic("B92 i COVID19") == "Б92 и ЦОВИД19"


@pytest.mark.parametrize("cyr", [
    "Љубав, Његош и Џеп иду у Ђаково.", "ЉУБАВ ЊЕГОШ ЏЕП", "надживети инјекција конјугација оџак",
    "У том погледу Шенгенска зона, међутим, функционише слично као једна држава.",
])
def test_round_trip_cyrillic_latin_cyrillic(cyr):
    assert to_cyrillic(to_latin(cyr)) == cyr


# д+ж, н+ј, л+ј read in Latin exactly as џ, њ, љ: Latin cannot tell them apart without the split rows.
LOSSY = {"дж", "нј", "лј"}


def test_round_trip_every_letter_pair():
    t = sr.load_table()
    for c in t.cyr_to_lat:
        for d in t.cyr_to_lat:
            for w in (c + d, (c + d).upper(), c.upper() + d):
                if (c + d) in LOSSY:
                    assert to_cyrillic(to_latin(w)).lower() == {"дж": "џ", "нј": "њ", "лј": "љ"}[c + d]
                else:
                    assert to_cyrillic(to_latin(w)) == w, w


def test_empty():
    assert to_latin("") == "" and to_cyrillic("") == ""


# --- normaliser ----------------------------------------------------------------------------------------------------

def test_the_same_words_in_either_script_normalise_equal():
    a = "У том погледу Шенгенска зона, међутим, функционише"
    b = "u tom pogledu šengenska zona međutim funkcioniše"
    assert normalize_sr(a) == normalize_sr(b) == b
    assert normalize_sr(a, "cyrillic") == normalize_sr(b, "cyrillic") == "у том погледу шенгенска зона међутим функционише"


def test_no_diacritics_folds_the_hooks():
    assert normalize_sr("Ćevapčići, đak, šuma, žaba", diacritics=False) == "cevapcici dak suma zaba"


def test_markers_and_apostrophes():
    assert normalize_sr("<unk> [smeh] o'kej") == "o kej"
    assert normalize_sr(None) == ""


# --- selection and scoring -----------------------------------------------------------------------------------------

def _clip(i, ref):
    return SimpleNamespace(clip_id=f"sr-test-{i}", reference=ref)


def test_selection_drops_digits_and_is_order_independent():
    clips = [_clip(i, "ima 3" if i % 4 == 0 else "nema") for i in range(40)]
    a = sr.select_clips(clips, 10)
    b = sr.select_clips(list(reversed(clips)), 10)
    assert a == b and len(a) == 10 and not any(sr.has_digit(c.reference) for c in a)


def test_scoring_is_script_independent(tmp_path):
    shard = tmp_path / "shard-001"
    shard.mkdir()
    rows = [{"clip_id": "a", "group": "g1", "reference": "Љубав је слепа.", "audio_seconds": 2.0},
            {"clip_id": "b", "group": "g2", "reference": "Џеп је празан.", "audio_seconds": 2.0}]
    (shard / "manifest.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows))
    res = tmp_path / "results"
    res.mkdir()
    lines = [{"clip_id": "a", "engine": "latin", "model": "m", "hypothesis": "Ljubav je slepa", "processing_seconds": 1},
             {"clip_id": "b", "engine": "latin", "model": "m", "hypothesis": "Džep je prazan", "processing_seconds": 1},
             {"clip_id": "a", "engine": "cyr", "model": "m", "hypothesis": "љубав је слепа", "processing_seconds": 1},
             {"clip_id": "b", "engine": "cyr", "model": "m", "hypothesis": "џеп је празна", "processing_seconds": 1},
             {"clip_id": "a", "engine": "half", "model": "m", "hypothesis": "x", "processing_seconds": 1}]
    (res / "sr-x.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in lines) + "not json\n")
    out = tmp_path / "r.md"
    scores = {s.label: s for s in sr.write_report(shard, res, out, tmp_path / "r.json")}
    assert scores["latin / m"].wer_latin.rate == 0 and scores["latin / m"].wer_cyrillic.rate == 0
    assert scores["cyr / m"].wer_latin.rate == pytest.approx(1 / 6)
    assert scores["cyr / m"].wer_cyrillic.rate == pytest.approx(1 / 6)
    assert scores["cyr / m"].cyrillic_output_share == 1.0
    assert "half / m" not in scores  # unfinished engines are left out, and named
    assert "half / m (1 clips)" in out.read_text()


def test_a_slow_engine_is_compared_on_its_own_clips(tmp_path, monkeypatch):
    monkeypatch.setattr(sr, "MIN_SUBSET", 2)
    shard = tmp_path / "shard-001"
    shard.mkdir()
    refs = {"a": "један", "b": "два", "c": "три"}
    (shard / "manifest.jsonl").write_text("".join(json.dumps({"clip_id": k, "group": k, "reference": v,
                                                              "audio_seconds": 1}, ensure_ascii=False) + "\n"
                                                  for k, v in refs.items()))
    res = tmp_path / "results"
    res.mkdir()
    lines = [{"clip_id": k, "engine": "full", "model": "m", "hypothesis": "x"} for k in refs]
    lines += [{"clip_id": k, "engine": "slow", "model": "m", "hypothesis": to_latin(refs[k])} for k in ("a", "b")]
    (res / "sr-x.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in lines))
    scores, clips, partial, subsets = sr.score_all(shard, res)
    assert [s.label for s in scores] == ["full / m"] and partial == {"slow / m": 2}
    sub = {s.label: s for s in subsets["slow / m"]}
    assert sub["slow / m"].clips == sub["full / m"].clips == 2
    assert sub["slow / m"].wer_latin.rate == 0 and sub["full / m"].wer_latin.rate == 1
    sr.write_report(shard, res, tmp_path / "r.md")
    assert "On the 2 clips slow / m finished" in (tmp_path / "r.md").read_text()


@pytest.mark.parametrize("ref,hyp,yes", [
    ("mesto", "mjesto", True), ("vreme", "vrijeme", True), ("deca", "djeca", True), ("mjesto", "mesto", True),
    ("mesto", "mjesta", False), ("njemu", "nemu", True), ("kuća", "kuča", False), ("je", "e", True), ("a", "b", False),
])
def test_yat_only(ref, hyp, yes):
    assert sr.yat_only(ref, hyp) is yes


def test_yat_share_is_counted_on_substitutions(tmp_path):
    shard = tmp_path / "shard-001"
    shard.mkdir()
    (shard / "manifest.jsonl").write_text(json.dumps({"clip_id": "a", "group": "g", "reference": "Ово место је лепо",
                                                      "audio_seconds": 1}, ensure_ascii=False) + "\n")
    res = tmp_path / "results"
    res.mkdir()
    (res / "sr-x.jsonl").write_text(json.dumps({"clip_id": "a", "engine": "e", "model": "m",
                                                "hypothesis": "Ovo mjesto je lijepa"}) + "\n")
    [s] = sr.write_report(shard, res, tmp_path / "r.md")
    assert s.wer_latin.errors == 2 and s.ijekavian_share == 0.5  # mjesto counts, lijepa (lepo) does not
