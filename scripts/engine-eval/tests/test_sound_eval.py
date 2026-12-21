"""Sound-label comparison (#161): the app's own rule, the same names for both sides, no clip with a closed licence, and
laughter inside a conversation counted one way."""
from __future__ import annotations

import io
import json
import zipfile

import numpy as np
import pytest

from sound_eval import LABELS, MAPS, candidates, mapping
from sound_eval.data import MEETINGS, laughs, pick
from sound_eval.score import best_threshold, captions, evaluate, is_real_laugh, main, paired_difference, wilson

CC0 = "http://creativecommons.org/publicdomain/zero/1.0/"
BY, NC = "http://creativecommons.org/licenses/by/3.0/", "http://creativecommons.org/licenses/by-nc/3.0/"
NAMES = mapping("apple", "exact")


def test_the_captions_follow_the_apps_rule():
    rows = [[3, {"knock": 0.65}], [4.5, {"knock": 0.9}], [6, {"knock": 0.9}], [7.5, {"knock": 0.64}],
            [9, {"applause": 0.8, "knock": 0.7}], [10, {"speech": 1.0}]]
    assert captions(rows, NAMES, 0.65) == [(3, "knock"), (6, "knock"), (9, "applause"), (9, "knock")]


def test_both_classifiers_get_the_same_number_of_names_for_every_label():
    for width in ("exact", "wide"):
        a, y = (sorted(mapping(e, width).values()) for e in ("apple", "yamnet"))
        assert a == y and set(a) == set(LABELS)
    assert all(len(set(MAPS[e]["exact"].values())) == len(MAPS[e]["exact"]) for e in MAPS)


def test_only_openly_licensed_clips_are_picked_and_the_count_holds():
    rows = [{"fname": str(i), "labels": "Knock,Door"} for i in range(5)] + [{"fname": "9", "labels": "Speech"}]
    info = {str(i): {"license": x} for i, x in enumerate([CC0, NC, BY, CC0, CC0])} | {"9": {"license": CC0}}
    assert pick(rows, info, per_label=2) == {"0": ["knock"], "2": ["knock"]}


def test_dev_and_test_meetings_never_mix():
    assert not set(MEETINGS["dev"]) & set(MEETINGS["test"])


def test_laughs_come_from_every_speaker_and_nothing_else():
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("words/M1.A.words.xml", '<vocalsound nite:id="a" starttime="5" endtime="6" type="laugh"/>'
                                           '<vocalsound nite:id="b" starttime="7" endtime="8" type="cough"/>')
        z.writestr("words/M1.B.words.xml", '<vocalsound nite:id="c" starttime="1.5" endtime="2" type="laugh"/>')
        z.writestr("words/M12.A.words.xml", '<vocalsound nite:id="d" starttime="9" endtime="9" type="laugh"/>')
    assert laughs(zipfile.ZipFile(buf), "M1") == [(1.5, 2.0), (5.0, 6.0)]


def test_laughter_in_a_meeting_is_right_near_a_marked_laugh_and_a_false_alarm_elsewhere():
    assert is_real_laugh(12, 3, [(9.5, 9.9)])
    assert not is_real_laugh(12, 3, [(2, 4)]) and not is_real_laugh(12, 3, [(14, 15)])
    meeting = {"file": "m", "kind": "meeting", "seconds": 1800, "laughs": [(9.5, 9.9)]}
    rows = [[12, {"laughter": 0.9}], [100, {"laughter": 0.9}], [200, {"door_bell": 0.9}]]
    e = evaluate([meeting], {"m": {"window": 3, "rows": rows}}, NAMES, 0.65)
    assert (e["real_laughs_shown"], e["false_alarms"]["laughter"], e["false_per_hour"]) == (1, 1, 4.0)


def _files():
    clips = [{"file": x, "kind": "clip", "split": s, "labels": [x[:-1]], "seconds": 5} for s in ("dev", "test")
             for x in (f"{label}{s[0]}" for label in LABELS)]
    return clips + [{"file": f"m{s}", "kind": "meeting", "split": s, "seconds": 3600, "laughs": []} for s in ("dev", "test")]


def _result(engine, quiet):
    """Every clip scores 0.4 for its own sound; each meeting has five knocks at `quiet`."""
    back = {v: k for k, v in MAPS[engine]["exact"].items()}
    r = {f["file"]: {"window": 1, "rows": [[3, {back[f["labels"][0]]: 0.4}]]} for f in _files() if f["kind"] == "clip"}
    noise = [[10 * i, {back["knock"]: quiet}] for i in range(1, 6)]
    return r | {m: {"window": 1, "rows": noise} for m in ("mdev", "mtest")}


def test_the_threshold_is_the_best_one_that_stays_quiet_in_meetings():
    dev = [f for f in _files() if f["split"] == "dev"]
    assert best_threshold(dev, _result("apple", 0.2), NAMES) == 0.4
    assert best_threshold(dev, _result("apple", 0.5), NAMES) > 0.5     # silence beats five false knocks an hour


def test_a_file_the_classifier_skipped_stops_the_scoring():
    with pytest.raises(KeyError):
        evaluate(_files(), {}, NAMES, 0.65)


def test_the_report_is_made_from_the_results(tmp_path):
    (tmp_path / "manifest.json").write_text(json.dumps(_files()))
    for f, engine in (("apple-3.json", "apple"), ("apple-0.975.json", "apple"), ("yamnet.json", "yamnet")):
        (tmp_path / f).write_text(json.dumps(_result(engine, 0.2)))
    main(tmp_path, tmp_path / "o.json", tmp_path / "o.md")
    rows = (tmp_path / "o.md").read_text().splitlines()
    assert len(rows) == 2 + 12 and "0/1" in rows[2] and "1/1" in rows[3] and "0.40 (picked on dev)" in rows[3]


def test_wilson_never_claims_certainty_from_one_clip():
    lo, hi = wilson(1, 1)
    assert lo < 0.25 and hi == 1.0
    assert wilson(0, 0) == (0.0, 1.0)


def test_the_paired_difference_is_zero_against_itself_and_one_when_only_one_side_hears():
    clips, r = [f for f in _files() if f["split"] == "test"], _result("apple", 0.2)
    assert paired_difference(clips, (r, NAMES, 0.4), (r, NAMES, 0.4), 50) == (0, 0, 0)
    assert paired_difference(clips, (r, NAMES, 0.65), (r, NAMES, 0.4), 50) == (1, 1, 1)


def test_candidate_sounds_come_from_apples_list_once_each_and_never_touch_the_five():
    names = [a for _, apple in candidates.CANDIDATES.values() for a in apple]
    assert len(names) == len(set(names))
    assert not set(names) & set(mapping("apple", "wide"))


def test_a_fire_alarm_is_found_by_its_title_but_a_siren_or_a_ticking_clock_is_not():
    info = lambda title, *tags: {"title": title, "tags": list(tags)}  # noqa: E731
    assert candidates.labels_of({"Alarm"}, info("office_fire_alarm.wav")) == ["smoke_alarm"]
    assert candidates.labels_of({"Alarm"}, info("morning", "alarm-clock")) == ["alarm_clock"]
    assert candidates.labels_of({"Alarm", "Siren"}, info("siren", "fire-alarm")) == ["siren"]
    assert candidates.labels_of({"Clock"}, info("alarm clock ticking")) == []


def test_a_candidate_counts_as_caught_wrong_or_neither_and_meetings_are_kept_by_microphone():
    clip = {"kind": "clip", "seconds": 5, "classes": ["X"]}
    meeting = {"kind": "meeting", "seconds": 1800, "coughs": [(9.5, 9.9)]}
    files = [{**clip, "file": "a", "labels": ["dog"]}, {**clip, "file": "b", "labels": ["dog"]}, {**clip, "file": "c", "labels": []},
             {**meeting, "file": "m", "mic": "Mix-Headset"}, {**meeting, "file": "n", "mic": "Array1-01"}]
    result = {"a": [[3, {"dog_bark": 0.65}]], "b": [[3, {"dog_bark": 0.64}]], "c": [[3, {"dog": 0.9, "rain": 0.9}]],
              "m": [[12, {"cough": 0.9}], [100, {"cough": 0.9}]], "n": [[12, {"speech": 1.0}]]}
    e = candidates.evaluate(files, {k: {"window": 3, "rows": v} for k, v in result.items()}, 0.65)
    assert (e["dog"]["hits"], e["dog"]["clips"], e["dog"]["wrong_clips"], e["dog"]["other_clips"]) == (1, 2, 1, 1)
    assert e["rain"]["wrong_clips"] == 1
    assert e["coughing"]["meetings"]["Mix-Headset"] == {"captions": 2, "near_a_marked_cough": 1, "hours": 0.5}
    assert e["coughing"]["meetings"]["Array1-01"]["captions"] == 0
    with pytest.raises(KeyError):
        candidates.evaluate(files, {}, 0.65)        # a file the classifier skipped is an error, never a miss


def test_talk_is_as_loud_as_the_clip_and_nothing_overflows():
    pad = lambda x: np.concatenate([np.zeros(16000), x, np.zeros(48000)])  # noqa: E731
    clip, talk = pad(np.full(16000, 1000.0)), np.full(80000, 50.0)
    out = candidates.over_talk(clip, talk)
    assert out[0] == 1000 and out[20000] == 2000
    loud = candidates.over_talk(pad(np.full(16000, 32000.0)), talk)
    assert loud.max() == 32000 and loud.min() >= 0


def test_a_lasting_sound_starts_once_and_a_blip_never_counts():
    rows = [[i, {"music": c}] for i, c in enumerate([0.7, 0.1, 0.7, 0.7, 0.7, 0.65, 0.64, 0.9, 0.9])]
    assert [candidates.lasting(rows, ["music"], 0.65, n) for n in (1, 2, 4, 5)] == [3, 2, 1, 0]
