import pytest

from edacc_eval import punct_ru as p

REF = "Привет, Анна живёт в Москве."


def test_labels_change_case_and_mark_never_the_word():
    assert p.apply_label("москва", "UPPER_COMMA") == "Москва,"
    assert p.apply_label("сша", "UPPER_TOTAL_PERIOD") == "США."
    assert p.apply_label("ёлка", "LOWER_O") == "ёлка"
    assert p.words_only(p.apply_label("да", "LOWER_TIRE")) == ["да"]
    with pytest.raises(KeyError):
        p.apply_label("да", "LOWER_NEW")


def test_perfect_output_and_plain_output():
    c = p.clip_counts(REF, REF)
    assert c["comma"] == [1, 1, 1] and c["capital"] == [2, 2, 2] and c["boundary"] == [0, 0, 0]
    c = p.clip_counts(REF, "привет анна живет в москве")
    assert c["comma"] == [0, 0, 1] and c["capital"] == [0, 0, 2]


def test_a_dropped_word_costs_its_comma_and_an_invented_one_is_a_false_alarm():
    assert p.clip_counts(REF, "Анна живет в Москве.")["comma"] == [0, 0, 1]
    assert p.clip_counts(REF, "Привет, ну, Анна живет в Москве.")["comma"] == [1, 2, 1]


def test_a_misheard_word_keeps_its_mark():
    assert p.clip_counts(REF, "Привед, Анна живет в Москве.")["comma"] == [1, 1, 1]


def test_a_full_stop_in_the_middle_is_a_boundary_and_the_last_one_is_not():
    assert p.clip_counts("Да. Нет.", "Да. Нет.")["boundary"] == [1, 1, 1]
    assert p.clip_counts("Да нет.", "Да. Нет.")["boundary"] == [0, 1, 0]


def test_hyphens_are_not_marks_and_empty_output_scores_zero():
    assert p.parse("из-за дождя")[0][1] == "" and p.parse("он — врач")[0][1] == "other"
    assert p.clip_counts(REF, "") == {"comma": [0, 0, 1], "capital": [0, 0, 2], "boundary": [0, 0, 0],
                                      "question": [0, 0, 0]}


def test_compare_pairs_the_same_sentences():
    a = {f"g{i}": [1, 1, 1] for i in range(30)}
    b = {f"g{i}": [0, 1, 1] for i in range(30)}
    r = p.compare(a, b)
    assert r["f1"] == [1, 1, 1] and r["minus"] == [1, 1, 1]
