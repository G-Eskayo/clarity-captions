"""#342: punctuation and capitals for a speech model that writes plain lowercase Russian (Vosk).

    python -m edacc_eval.punct_ru --work <ru-small dir> --out <md> --json-out <json> [--questions <FLEURS tsv>...]

RUPunct small (MIT) labels each word with the mark that follows it and its casing; the words themselves never change
(checked on every clip). Scored on the engines' real output against FLEURS's printed text, next to the punctuation
Parakeet writes itself. A FLEURS clip is one sentence, so its first capital and last full stop are free for any system:
they are left out of the comma and capital scores and reported apart. O(clips x words^2 + resamples x sentences).
"""
from __future__ import annotations

import argparse
import json
import random
import re
import time
import unicodedata
from pathlib import Path

WORD = re.compile(r"\w+")
MARKS = {"PERIOD": ".", "COMMA": ",", "QUESTION": "?", "TIRE": " —", "VOSKL": "!", "DVOETOCHIE": ":", "PERIODCOMMA": ";",
         "DEFIS": "-", "QUESTIONVOSKL": "?!", "MNOGOTOCHIE": "...", "O": ""}
RUPUNCT = "RUPunct small"


# --- restoring -----------------------------------------------------------------------------------------------------

def apply_label(word: str, label: str) -> str:
    """The model card's process_token, as a table: <LOWER|UPPER|UPPER_TOTAL>_<mark>."""
    case, _, mark = label.rpartition("_")
    word = {"LOWER": word, "UPPER": word[:1].upper() + word[1:], "UPPER_TOTAL": word.upper()}[case]
    return word + MARKS[mark]


class Punctuator:
    def __init__(self, folder: Path, threads: int = 4):
        import onnxruntime as ort
        from tokenizers import Tokenizer
        folder = Path(folder)
        self.tok = Tokenizer.from_file(str(folder / "tokenizer.json"))
        if self.tok.truncation:  # would silently leave the end of a long text without marks
            raise ValueError(f"tokenizer truncates: {self.tok.truncation}")
        self.labels = {int(k): v for k, v in json.loads((folder / "upstream-config.json").read_text())["id2label"].items()}
        o = ort.SessionOptions()
        o.intra_op_num_threads = threads
        self.sess = ort.InferenceSession(str(folder / "rupunct_small_int8.onnx"), o, providers=["CPUExecutionProvider"])

    def __call__(self, text: str) -> str:
        import numpy as np
        words = text.split()
        if not words:
            return ""
        enc = self.tok.encode(words, is_pretokenized=True)
        ids = np.array([enc.ids], np.int64)
        logits = self.sess.run(None, {"input_ids": ids, "attention_mask": np.ones_like(ids),
                                      "token_type_ids": np.zeros_like(ids)})[0][0]
        first: dict = {}
        for k, w in enumerate(enc.word_ids):  # a word's label is its first piece's (aggregation_strategy="first")
            if w is not None:
                first.setdefault(w, k)
        return " ".join(apply_label(w, self.labels[int(logits[first[i]].argmax())]) if i in first else w
                        for i, w in enumerate(words))


# --- scoring -------------------------------------------------------------------------------------------------------

def parse(text: str) -> list[tuple[str, str, bool]]:
    """[(word, following mark, starts with a capital)]; mark is one of "", ",", ".", "?", "other"."""
    text = unicodedata.normalize("NFKC", text or "")
    spans = list(WORD.finditer(text))
    out = []
    for i, m in enumerate(spans):
        gap = text[m.end(): spans[i + 1].start() if i + 1 < len(spans) else len(text)]
        mark = ("?" if "?" in gap else "." if re.search(r"[.!…]", gap) else "," if "," in gap
                else "other" if re.search(r"[;:]|\s[-–—]\s", gap) else "")
        out.append((m.group().casefold().replace("ё", "е"), mark, m.group()[0].isupper()))
    return out


def align(a: list, b: list) -> list[tuple[int, int]]:
    """Index pairs of a minimum-edit word alignment (matches and substitutions)."""
    d = [[i + j if not i or not j else 0 for j in range(len(b) + 1)] for i in range(len(a) + 1)]
    for i in range(1, len(a) + 1):
        for j in range(1, len(b) + 1):
            d[i][j] = min(d[i - 1][j - 1] + (a[i - 1] != b[j - 1]), d[i - 1][j] + 1, d[i][j - 1] + 1)
    i, j, pairs = len(a), len(b), []
    while i and j:
        if d[i][j] == d[i - 1][j - 1] + (a[i - 1] != b[j - 1]):
            i, j = i - 1, j - 1
            pairs.append((i, j))
        elif d[i][j] == d[i - 1][j] + 1:
            i -= 1
        else:
            j -= 1
    return pairs[::-1]


KINDS = ("comma", "capital", "boundary", "question")


def clip_counts(reference: str, hypothesis: str) -> dict:
    """kind -> [hits, in hypothesis, in reference]. comma: every comma. capital: capitals after the clip's first word.
    boundary: full stops and question marks before the clip's last word. question: question marks anywhere.
    A mark on a word the engine dropped is a miss; one on a word it invented is a false alarm."""
    r, h = parse(reference), parse(hypothesis)
    pairs = align([w for w, _, _ in r], [w for w, _, _ in h])
    tests = {"comma": lambda x, i, n: x[i][1] == ",", "capital": lambda x, i, n: i > 0 and x[i][2],
             "boundary": lambda x, i, n: i < n - 1 and x[i][1] in ".?" and x[i][1] != "",
             "question": lambda x, i, n: x[i][1] == "?"}
    return {k: [sum(t(r, i, len(r)) and t(h, j, len(h)) for i, j in pairs), sum(t(h, j, len(h)) for j in range(len(h))),
                sum(t(r, i, len(r)) for i in range(len(r)))] for k, t in tests.items()}


def f1(c) -> float:
    return 2 * c[0] / (c[1] + c[2]) if c[1] + c[2] else float("nan")


def add(xs) -> list:
    return [sum(v) for v in zip(*xs)] or [0, 0, 0]


def compare(a: dict, b: dict | None, n_boot: int = 1000, seed: int = 342) -> dict:
    """a, b: sentence group -> counts. F1 of a with its 95% interval, and a minus b paired over the same sentences."""
    keys = sorted(a)
    rng = random.Random(seed)
    samples = [[keys[rng.randrange(len(keys))] for _ in keys] for _ in range(n_boot)]
    q = lambda xs: (sorted(xs)[int(0.025 * n_boot)], sorted(xs)[int(0.975 * n_boot) - 1])  # noqa: E731
    fa = [f1(add(a[k] for k in s)) for s in samples]
    tot = add(a.values())
    out = {"f1": [f1(tot), *q(fa)], "precision": tot[0] / tot[1] if tot[1] else None,
           "recall": tot[0] / tot[2] if tot[2] else None, "in_reference": tot[2]}
    if b is not None:
        diff = [x - f1(add(b[k] for k in s)) for x, s in zip(fa, samples)]
        out["minus"] = [f1(tot) - f1(add(b.values())), *q(diff)]
    return out


def words_only(text: str) -> list[str]:
    return [w for w, _, _ in parse(text)]


def question_lines(tsvs) -> tuple[list[str], list[str]]:
    """Distinct FLEURS sentences (raw transcription column) ending in "?", and an equal number that don't."""
    seen = {}
    for p in tsvs:
        for line in Path(p).read_text(encoding="utf-8").splitlines():
            cols = line.split("\t")
            if len(cols) >= 7:
                seen[cols[2].strip()] = True
    ask = sorted(t for t in seen if t.rstrip('"»” ').endswith("?"))
    plain = sorted(t for t in seen if "?" not in t)
    random.Random(342).shuffle(plain)
    return ask, plain[: len(ask)]


def run(work: Path, tsvs=()) -> dict:
    from .results import load_results
    from .ru_small import PARAKEET
    from .shards import read_manifest
    manifest = read_manifest(work / "shards/ru/shard-001")
    clips = {m["clip_id"]: m for m in manifest}
    rows, _ = load_results(sorted((work / "results").glob("*.jsonl")))
    by: dict = {}
    for r in rows:
        by.setdefault(r["model"], {}).setdefault(r["clip_id"], r["hypothesis"])
    punct = Punctuator(work / "models/rupunct-small")
    punct("прогрев модели перед замером")
    changed, secs, n_words = [], 0.0, 0

    def restore(t: str) -> str:
        nonlocal secs, n_words
        t0 = time.perf_counter()
        out = punct(t)
        secs += time.perf_counter() - t0
        n_words += len(t.split())
        if words_only(out) != words_only(t):
            changed.append((t, out))
        return out

    lower = lambda t: " ".join(WORD.findall(unicodedata.normalize("NFKC", t).lower()))  # noqa: E731
    systems = {
        "Parakeet iPhone build, its own": (by[PARAKEET["coreml"]], None),
        "Parakeet Android build, its own": (by[PARAKEET["onnx"]], None),
        f"Vosk big 4-bit (iPhone) + {RUPUNCT}": ({c: restore(t) for c, t in by["vosk-big-ru-coreml-pal4"].items()},
                                                 "Parakeet iPhone build, its own"),
        f"Vosk big int8 (Android) + {RUPUNCT}": ({c: restore(t) for c, t in by["vosk-big-ru-onnx-int8"].items()},
                                                 "Parakeet Android build, its own"),
        f"Perfect words + {RUPUNCT}": ({c: restore(lower(m["reference"])) for c, m in clips.items()}, None)}
    groups: dict = {}
    for name, (hyps, _) in systems.items():
        if set(hyps) != set(clips):
            raise ValueError(f"{name}: {len(hyps)} of {len(clips)} clips")
        g: dict = {k: {} for k in KINDS}
        for c, m in clips.items():
            for k, v in clip_counts(m["reference"], hyps[c]).items():
                old = g[k].get(m["group"], [0, 0, 0])
                g[k][m["group"]] = [x + y for x, y in zip(old, v)]
        groups[name] = g
    table = {}
    for name, (hyps, ref) in systems.items():
        table[name] = {k: compare(groups[name][k], groups[ref][k] if ref else None) for k in ("comma", "capital")}
        table[name]["ends_right"] = sum(bool(h := parse(hyps[c])) and h[-1][1] == parse(m["reference"])[-1][1]
                                        for c, m in clips.items()) / len(clips)
        table[name]["starts_capital"] = sum(bool(h := parse(hyps[c])) and h[0][2] for c in clips) / len(clips)
        table[name]["false_boundaries"] = add(groups[name]["boundary"].values())
    # Text only: several sentences in one caption, and questions
    uniq = list({m["group"]: m["reference"] for m in manifest}.values())
    joined = [" ".join(uniq[i:i + 3]) for i in range(0, len(uniq) - 2, 3)]
    b = add(clip_counts(t, restore(lower(t)))["boundary"] for t in joined)
    ask, plain = question_lines(tsvs)
    is_q = lambda t: "?" in restore(lower(t))  # noqa: E731
    samples = [{"reference": clips[c]["reference"], "parakeet": systems["Parakeet iPhone build, its own"][0][c],
                "vosk": systems[f"Vosk big 4-bit (iPhone) + {RUPUNCT}"][0][c]} for c in sorted(clips)[:12]]
    return {"clips": len(clips), "sentences": len(uniq), "table": table, "words_changed": len(changed),
            "changed_examples": changed[:5], "ms_per_clip_words": 1000 * secs / n_words,
            "joined": {"texts": len(joined), "precision": b[0] / b[1] if b[1] else None, "recall": b[0] / b[2], "f1": f1(b)},
            "questions": {"asked": len(ask), "caught": sum(map(is_q, ask)), "statements": len(plain),
                          "false": sum(map(is_q, plain)), "missed_examples": [t for t in ask if not is_q(t)][:8]},
            "samples": samples}


def render(r: dict) -> str:
    p = lambda x: "–" if x is None else f"{100 * x:.0f}%"  # noqa: E731
    ci = lambda t: f"{100 * t[0]:.1f} ({100 * t[1]:.1f}–{100 * t[2]:.1f})"  # noqa: E731
    d = lambda t: "–" if t is None else f"{100 * t[0]:+.1f} ({100 * t[1]:+.1f} to {100 * t[2]:+.1f})"  # noqa: E731
    out = ["# Russian punctuation and capitals: RUPunct small on Vosk, against Parakeet's own", "",
           "Generated by `python -m edacc_eval.punct_ru` (#342). Do not edit by hand.", "",
           f"{r['clips']} FLEURS ru clips. F1 is out of 100, higher is better, with 95% intervals; the differences are "
           "paired with the Parakeet build for the same device. Capitals leave out each clip's first word.", "",
           "| System | Commas F1 | Minus Parakeet | Capitals F1 | Minus Parakeet | Right final mark | Starts with a capital |",
           "|---|---|---|---|---|---:|---:|"]
    for n, t in r["table"].items():
        out.append(f"| {n} | {ci(t['comma']['f1'])} | {d(t['comma'].get('minus'))} | {ci(t['capital']['f1'])} | "
                   f"{d(t['capital'].get('minus'))} | {p(t['ends_right'])} | {p(t['starts_capital'])} |")
    j, q = r["joined"], r["questions"]
    out += ["", f"- Words changed by the punctuation model: {r['words_changed']}.",
            f"- Time: {r['ms_per_clip_words']:.2f} ms a word on the Mini's CPU (4 threads).",
            f"- Three sentences joined ({j['texts']} texts, perfect words): sentence breaks found {p(j['recall'])}, "
            f"right when placed {p(j['precision'])}.",
            f"- Questions (text only, {q['asked']} FLEURS questions): {q['caught']} caught; {q['false']} of "
            f"{q['statements']} statements wrongly marked as questions."]
    return "\n".join(out) + "\n"


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--work", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--json-out", type=Path)
    ap.add_argument("--questions", type=Path, nargs="*", default=[])
    a = ap.parse_args(argv)
    r = run(a.work, a.questions)
    a.out.write_text(render(r), encoding="utf-8")
    if a.json_out:
        a.json_out.write_text(json.dumps(r, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(render(r))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
