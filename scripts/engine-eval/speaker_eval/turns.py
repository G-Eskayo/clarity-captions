"""The errors a steadier label could cause, measured beside the split rate (#91).

Holding one voice on one label is easy if you stop showing anyone new, so every change to the smoother is also scored on
what it must not break. All of these compare neighbouring lines' final labels with who really spoke them (the reference
owns the lines, see reference.py), so none depends on a speaker mapping:

- missed turns: two lines in a row by different people that carry the same label;
- short replies: a line of at most SHORT seconds between two lines of other people ("yes", "right") that carries a
  neighbour's label;
- quick turns: the turns inside a back-and-forth (at least QUICK_LINES lines in a row, each at most QUICK_LINE seconds
  and starting within QUICK_GAP seconds of the line before, by exactly two people taking turns);
- late joiners: a person whose first line comes after someone else has spoken for LATE seconds: how often their first
  line of at least a second takes a label an earlier person already mostly holds;
- merged people: people with at least MERGE_SPEECH seconds of lines whose main label is also another such person's;
- renames: a line's label changing to another one after it was shown, per hour of audio (live flips and the final).
"""
from __future__ import annotations

from collections import Counter, defaultdict
from dataclasses import dataclass
from typing import Sequence

from .reference import Phrase

SHORT = 1.0
QUICK_LINES, QUICK_LINE, QUICK_GAP = 4, 3.0, 1.0
LATE = 60.0
MERGE_SPEECH = 20.0


@dataclass
class TurnScore:
    turns: int = 0
    missed_turns: int = 0
    short: int = 0
    short_wrong: int = 0
    quick: int = 0
    quick_missed: int = 0
    late: int = 0
    late_wrong: int = 0
    people: int = 0
    merged: int = 0
    renames: int = 0
    audio_s: float = 0.0


def _quick_pairs(phrases: Sequence[Phrase]) -> set[int]:
    """Indices i where lines i, i+1 are a turn inside a quick back-and-forth. O(lines)."""
    out: set[int] = set()
    i = 0
    while i < len(phrases):
        j = i
        while (j + 1 < len(phrases) and phrases[j].end - phrases[j].start <= QUICK_LINE
               and phrases[j + 1].end - phrases[j + 1].start <= QUICK_LINE
               and phrases[j + 1].start - phrases[j].end <= QUICK_GAP
               and phrases[j + 1].truth != phrases[j].truth
               and (j == i or phrases[j + 1].truth == phrases[j - 1].truth)):
            j += 1
        if j - i + 1 >= QUICK_LINES:
            out.update(range(i, j))
        i = max(j, i + 1)
    return out


def score_turns(phrases: Sequence[Phrase], labels: dict[int, int | None], emissions: Sequence[dict],
                audio_s: float) -> TurnScore:
    s = TurnScore(audio_s=audio_s)
    n = len(phrases)
    quick = _quick_pairs(phrases)
    for i in range(n - 1):
        a, b = labels.get(i), labels.get(i + 1)
        if phrases[i].truth == phrases[i + 1].truth or a is None or b is None:
            continue
        s.turns += 1
        s.missed_turns += a == b
        if i in quick:
            s.quick += 1
            s.quick_missed += a == b
    for i in range(1, n - 1):
        p = phrases[i]
        if p.end - p.start > SHORT or p.truth in (phrases[i - 1].truth, phrases[i + 1].truth) or labels.get(i) is None:
            continue
        s.short += 1
        s.short_wrong += labels[i] in (labels.get(i - 1), labels.get(i + 1))

    held: dict[int, Counter] = defaultdict(Counter)      # label -> who it has carried so far, in seconds
    seen: set[str] = set()
    waiting: set[str] = set()
    spoken = 0.0
    for i, p in enumerate(phrases):
        length = p.end - p.start
        if p.truth not in seen:
            seen.add(p.truth)
            if spoken >= LATE:
                waiting.add(p.truth)
        if p.truth in waiting and length >= 1.0 and labels.get(i) is not None:
            waiting.discard(p.truth)
            s.late += 1
            others = {k: v for k, v in held[labels[i]].items() if k != p.truth}
            s.late_wrong += bool(others) and max(others.values()) > held[labels[i]][p.truth]
        if labels.get(i) is not None:
            held[labels[i]][p.truth] += length
        spoken += length

    by_person: dict[str, Counter] = defaultdict(Counter)
    for i, p in enumerate(phrases):
        if labels.get(i) is not None:
            by_person[p.truth][labels[i]] += p.end - p.start
    mains = [max(c, key=lambda k: (c[k], -k)) for c in by_person.values() if sum(c.values()) >= MERGE_SPEECH]
    s.people = len(mains)
    s.merged = sum(v for v in Counter(mains).values() if v > 1)

    shown: dict[int, int] = {}
    for e in emissions:
        if e.get("label") is None:
            continue
        s.renames += e["phrase"] in shown and shown[e["phrase"]] != e["label"]
        shown[e["phrase"]] = e["label"]
    return s


RATES = {"missed_turns": ("missed_turns", "turns"), "short_reply_wrong": ("short_wrong", "short"),
         "quick_turns_missed": ("quick_missed", "quick"), "late_joiner_wrong": ("late_wrong", "late"),
         "people_merged": ("merged", "people")}


def rate(scores: Sequence[TurnScore], name: str) -> float:
    if name == "renames_per_hour":
        hours = sum(t.audio_s for t in scores) / 3600
        return sum(t.renames for t in scores) / hours if hours else float("nan")
    top, bottom = RATES[name]
    n = sum(getattr(t, bottom) for t in scores)
    return sum(getattr(t, top) for t in scores) / n if n else float("nan")
