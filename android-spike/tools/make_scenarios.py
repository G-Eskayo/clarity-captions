#!/usr/bin/env python3
"""Writes fixtures/scenarios.json for spike #362: TailCommitter decodes, many of them in Hebrew and Vietnamese.

Every scenario is fed to the same Swift code on the Mac and on Android; the outputs must match byte for byte.
Run: python3 -I tools/make_scenarios.py > fixtures/scenarios.json
"""
import json
import sys
import unicodedata

NFC = lambda s: unicodedata.normalize("NFC", s)
NFD = lambda s: unicodedata.normalize("NFD", s)


def ingest(ws, end, *words):
    return {"op": "ingest", "windowStart": ws, "audioEnd": end, "words": [list(w) for w in words]}


def finish(ws, *words):
    return {"op": "finish", "windowStart": ws, "words": [list(w) for w in words]}


def agree(name, a, b, ws=0.0):
    """Two decodes: commit what agrees between word lists a and b (same times)."""
    times = [(0.1 + 0.4 * i, 0.4 + 0.4 * i) for i in range(max(len(a), len(b)))]
    da = [(t, *times[i]) for i, t in enumerate(a)]
    db = [(t, *times[i]) for i, t in enumerate(b)]
    return {"name": name, "steps": [ingest(ws, 4.0, *da), ingest(ws, 4.5, *db), finish(ws, *db)]}


he_plain = ["שלום", "לכולם", "מה", "שלומכם", "היום"]
he_niqqud = ["שָׁלוֹם", "לְכֻלָּם", "מַה", "שְׁלוֹמְכֶם", "הַיּוֹם"]
vi = ["Tôi", "đang", "học", "tiếng", "Việt", "được", "không"]

scenarios = [
    # Ports of TailCommitterTests (ASCII), the baseline.
    {"name": "first-decode", "steps": [ingest(0, 3.0, ("hello", 0.1, 0.4), ("there", 0.5, 0.8))]},
    {"name": "two-agree", "steps": [ingest(0, 2.0, ("hello", 0.1, 0.4), ("there", 0.5, 0.8)),
                                    ingest(0, 2.5, ("hello", 0.1, 0.4), ("there", 0.5, 0.8), ("friend", 2.0, 2.3))]},
    {"name": "disagree-middle", "steps": [ingest(0, 3, ("a", 0.0, 0.2), ("big", 0.3, 0.5), ("dog", 0.6, 0.8)),
                                          ingest(0, 3.5, ("a", 0.0, 0.2), ("bag", 0.3, 0.5), ("dog", 0.6, 0.8))]},
    {"name": "window-offset", "steps": [ingest(10, 12, ("x", 0.2, 0.5)), ingest(10, 12.5, ("x", 0.2, 0.5))]},
    {"name": "realign-context", "steps": [ingest(0, 2, ("good", 0.0, 0.3), ("morning", 0.4, 0.8)),
                                          ingest(0, 2.5, ("good", 0.0, 0.3), ("morning", 0.4, 0.8)),
                                          ingest(0.2, 3.0, ("Morning.", 0.0, 0.85), ("all", 1.6, 1.9))]},
    # Hebrew, right to left, with and without vowel points (combining marks).
    agree("he-plain", he_plain, he_plain),
    agree("he-niqqud", he_niqqud, he_niqqud),
    # Re-decode drops the niqqud: the alignment key keeps marks, so these are different words to the committer.
    agree("he-niqqud-vs-plain", he_niqqud, he_plain),
    # Hebrew punctuation (maqaf, geresh, gershayim) between decodes.
    agree("he-punct", ["בית־ספר", "צ׳יפס", "צה״ל"], ["בית-ספר", "צ'יפס", "צה\"ל"]),
    # Vietnamese: precomposed (NFC) vs decomposed (NFD) spellings of the same words. Swift's String == compares
    # canonically, so these agree in Swift; a Kotlin port using String.equals would not.
    agree("vi-nfc", [NFC(w) for w in vi], [NFC(w) for w in vi]),
    agree("vi-nfc-vs-nfd", [NFC(w) for w in vi], [NFD(w) for w in vi]),
    agree("vi-case", [NFC(w) for w in vi], [NFC(w).upper() for w in vi]),
    # Re-align on text after a jitter, in Vietnamese NFD (the key path, not just the agree path).
    {"name": "vi-realign-nfd", "steps": [
        ingest(0, 2, (NFC("Việt"), 0.0, 0.3), (NFC("Nam"), 0.4, 0.8)),
        ingest(0, 2.5, (NFC("Việt"), 0.0, 0.3), (NFC("Nam"), 0.4, 0.8)),
        ingest(0.2, 3.0, (NFD("việt"), -0.15, 0.1), (NFD("nam,"), 0.2, 0.62), (NFD("đẹp"), 1.6, 1.9)),
        ingest(0.2, 3.6, (NFD("việt"), -0.15, 0.1), (NFD("nam,"), 0.2, 0.62), (NFC("đẹp"), 1.6, 1.9))]},
    # Outside the Basic Multilingual Plane (emoji, a supplementary CJK ideograph) and a zero-width joiner.
    agree("astral", ["👍", "𠜎", "👩\u200d👩\u200d👧", "ok"], ["👍", "𠜎", "👩\u200d👩\u200d👧", "OK!"]),
    # Turkish dotted I and Greek final sigma: lowercasing that depends on the locale elsewhere.
    agree("case-edge", ["İstanbul", "ΟΔΟΣ", "Straße"], ["i̇stanbul", "οδος", "STRASSE"]),
    # Code-switching inside one window, Hebrew and English.
    agree("he-en-mix", ["אני", "using", "Seal", "כל", "יום"], ["אני", "using", "seal", "כל", "יום"]),
    # Long deterministic streams through the real hop loop (window starts, pauses, forced commits).
    {"name": "synthetic-en", "synthetic": {"seed": 362, "hops": 400,
                                          "vocabulary": ["the", "a", "caption", "is", "live", "now", "and", "we", "talk", "slowly"]}},
    {"name": "synthetic-he", "synthetic": {"seed": 4, "hops": 400, "vocabulary": he_plain + he_niqqud}},
    {"name": "synthetic-vi", "synthetic": {"seed": 84, "hops": 400, "vocabulary": [NFC(w) for w in vi] + [NFD(w) for w in vi]}},
]

json.dump(scenarios, sys.stdout, ensure_ascii=False, indent=1)
sys.stdout.write("\n")
