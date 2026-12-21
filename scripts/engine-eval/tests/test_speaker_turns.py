"""The opposite errors of #91: a label rule that never shows anyone new must look bad here, not good."""
from __future__ import annotations

import math

from speaker_eval.reference import Phrase
from speaker_eval.turns import _quick_pairs, rate, score_turns


def lines(*spec):
    return [Phrase(s, e, who) for who, s, e in spec]


def run(ph, labels, emissions=(), audio=3600.0):
    return score_turns(ph, dict(enumerate(labels)), emissions, audio)


def test_one_label_for_everyone_fails_every_measure():
    ph = lines(("A", 0, 70), ("B", 70, 70.5), ("A", 70.5, 72), ("B", 72, 73), ("A", 73, 74), ("B", 74, 100))
    s = run(ph, [0] * 6)
    assert (s.missed_turns, s.turns) == (5, 5)
    assert (s.short_wrong, s.short) == (3, 3)        # the three middle lines of at most a second
    assert (s.quick_missed, s.quick) == (3, 3)       # lines 1-4; the 26 s line is not part of the quick exchange
    assert (s.late_wrong, s.late) == (1, 1)          # B arrives after 70 s and lands on A's label
    assert (s.merged, s.people) == (2, 2)


def test_perfect_labels_score_zero():
    ph = lines(("A", 0, 70), ("B", 70, 70.5), ("A", 70.5, 72), ("B", 72, 73), ("A", 73, 74), ("B", 74, 100))
    s = run(ph, [0, 1, 0, 1, 0, 1])
    assert (s.missed_turns, s.short_wrong, s.quick_missed, s.late_wrong, s.merged) == (0, 0, 0, 0, 0)
    assert s.turns == 5 and s.late == 1


def test_a_split_voice_is_not_a_merge():
    s = run(lines(("A", 0, 30), ("A", 30, 60), ("B", 60, 90)), [0, 1, 2])
    assert (s.merged, s.missed_turns, s.turns) == (0, 0, 1)


def test_unlabelled_lines_are_not_counted_as_merged():
    s = run(lines(("A", 0, 5), ("B", 5, 6), ("A", 6, 9)), [0, None, 0])
    assert (s.turns, s.short) == (0, 0)


def test_a_third_person_ends_a_quick_exchange_and_a_pause_too():
    ph = lines(("A", 0, 1), ("B", 1, 2), ("A", 2, 3), ("C", 3, 4), ("A", 4, 5))
    assert _quick_pairs(ph) == set()
    ph = lines(("A", 0, 1), ("B", 1, 2), ("A", 2, 3), ("B", 5, 6))
    assert _quick_pairs(ph) == set()


def test_a_late_joiners_label_that_only_a_split_used_before_is_judged_by_who_held_it_most():
    # Label 1 carried 3 s of A before C came: C's first line on it reads as A's.
    ph = lines(("A", 0, 61), ("A", 61, 64), ("C", 64, 64.4), ("C", 65, 67))
    s = run(ph, [0, 1, 1, 1])
    assert (s.late_wrong, s.late) == (1, 1)          # the 0.4 s line is too short to judge; the next one counts


def test_renames_count_changes_of_a_shown_label_only():
    ph = lines(("A", 0, 5), ("B", 5, 6))
    em = [dict(phrase=0, label=x) for x in (None, 0, 0, 1, None, 1, 0)] + [dict(phrase=1, label=1)]
    s = run(ph, [0, 1], em, audio=1800.0)
    assert s.renames == 2
    assert rate([s], "renames_per_hour") == 4.0
    assert math.isnan(rate([], "missed_turns"))
