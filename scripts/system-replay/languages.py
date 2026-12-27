"""Shipped-path accuracy per language (#332): FLEURS clips replayed through the app's own engine plan, controller and
caption lines (system-replay), scored with #318's rules next to the engine-only numbers for the same clips.

  python3 languages.py pick  --shard DIR --n 60 --out DIR          (16 kHz -> the 48 kHz the iPhone's mic delivers)
  system-replay batch --list DIR/list.jsonl --audio-dir DIR --out-dir DIR/sessions --locale ru-RU --parakeet ... --diarizer ...
  python3 languages.py score --lang ru --picked DIR --engine-only ru-swift.jsonl --out ru.json
  python3 languages.py score-cjk --lang zh --picked DIR --ours DIR/sessions-ours --apple DIR/sessions-apple \
      [--engine-only zh-coreml-xasr-pal6.jsonl --engine-only zh-apple.jsonl] --out zh.json      (#417, needs opencc)

A session that didn't run on Parakeet from start to end fails the run: it would be scoring another engine.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "engine-eval"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from edacc_eval.europe import APPLE_ENGINE, PARAKEET_ENGINE, has_digit, normalize_gap, paired_difference  # noqa: E402
from edacc_eval.serbian import to_latin  # noqa: E402
from edacc_eval.wer import align_counts  # noqa: E402
from replay import session_text  # noqa: E402


def pick(rows: list[dict], n: int) -> list[dict]:
    """The first n digit-free clips by sha1(clip_id): #318's order, so this is a fixed subset of what it scored."""
    free = [r for r in rows if not has_digit(r["reference"])]
    return sorted(free, key=lambda r: hashlib.sha1(r["clip_id"].encode()).hexdigest())[:n]


def ran_on_parakeet(log: dict) -> bool:
    seen = [e["name"] for e in log.get("enginesSeen", [])]
    return (log.get("plan", {}).get("engine") == "parakeet" and not log.get("fallbacks")
            and log.get("finalEngine", "").startswith("parakeet") and all(s.startswith("parakeet") for s in seen))


def score(lang: str, picked: list[dict], sessions: dict[str, dict], engine_only: list[dict]) -> dict:
    """Pooled WER of the app's caption lines, Parakeet alone and Apple, all on the same clips, with paired differences."""
    missing = [r["clip_id"] for r in picked if r["clip_id"] not in sessions]
    if missing:
        raise ValueError(f"{lang}: {len(missing)} sessions missing, first {missing[0]}")
    strays = [r["clip_id"] for r in picked if not ran_on_parakeet(sessions[r["clip_id"]])]
    if strays:
        raise ValueError(f"{lang}: {len(strays)} sessions did not stay on Parakeet, first {strays[0]}")
    alone: dict[str, dict[str, str]] = {PARAKEET_ENGINE: {}, APPLE_ENGINE: {}}
    for r in engine_only:
        if r["engine"] in alone and not r.get("error"):
            alone[r["engine"]][r["clip_id"]] = r["hypothesis"]

    def arm(text_of) -> dict[str, tuple[int, int]]:
        groups: dict[str, tuple[int, int]] = {}
        for r in picked:
            k = align_counts(normalize(r["reference"], lang), normalize(text_of(r["clip_id"]), lang))
            e, n = groups.get(r["group"], (0, 0))
            groups[r["group"]] = (e + k.errors, n + k.n)
        return groups

    def wer(g: dict) -> float:
        return sum(e for e, _ in g.values()) / sum(n for _, n in g.values())

    app = arm(lambda c: session_text(sessions[c]))
    out = {"language": lang, "clips": len(picked), "words": sum(n for _, n in app.values()), "app_wer": wer(app)}
    for name, engine in (("parakeet_alone", PARAKEET_ENGINE), ("apple", APPLE_ENGINE)):
        if all(r["clip_id"] in alone[engine] for r in picked):
            g = arm(lambda c: alone[engine][c])
            out[f"{name}_wer"] = wer(g)
            out[f"app_minus_{name}"] = list(paired_difference(app, g))
        else:
            out[f"{name}_wer"] = None
    return out


OURS_CTC = "fastconformer-ctc"   # FastConformerCTCBackend's name (#428)
APPLE_DICTATION = "apple-dictation"
OURS_OFFLINE = "offline-zipformer"   # OfflineZipformerBackend's name (#368)


def stayed_on(log: dict, plan_engine: str, name: str) -> bool:
    """The session ran on one engine from start to end: the plan's, every engine it saw, and the one it ended on."""
    seen = [e["name"] for e in log.get("enginesSeen", [])]
    return (log.get("plan", {}).get("engine") == plan_engine and not log.get("fallbacks")
            and log.get("finalEngine", "").startswith(name) and bool(seen) and all(s.startswith(name) for s in seen))


def score_hindi(picked: list[dict], ours: dict[str, dict], apple_rows: list[dict],
                whole_file_rows: list[dict] | None = None, seed: int = 428) -> dict:
    """#428: Hindi on the shipped path. Ours: the app's caption lines (system-replay sessions on our FastConformer).
    Apple: DictationTranscriber hi-IN on the whole clip (engine-eval rows), because the app's live engine,
    SpeechTranscriber, has no Hindi: Apple's best case, with no live-path cost. #323's normaliser
    (`normalize_wave4`: NFKC, candrabindu → anusvara, nukta dropped, punctuation incl. the danda removed), pooled WER
    and CER over FLEURS sentences, paired bootstrap 95% intervals. Optional whole-file rows of ours (by `model`) show
    what the live path costs."""
    from edacc_eval.europe import paired_difference as paired
    from edacc_eval.wave4 import _group_sums
    from edacc_eval.wer import bootstrap_ci
    missing = [r["clip_id"] for r in picked if r["clip_id"] not in ours]
    if missing:
        raise ValueError(f"hi: {len(missing)} sessions missing, first {missing[0]}")
    strays = [r["clip_id"] for r in picked if not stayed_on(ours[r["clip_id"]], "parakeet", OURS_CTC)]
    if strays:
        raise ValueError(f"hi: {len(strays)} sessions did not stay on {OURS_CTC}, first {strays[0]}")
    apple = {r["clip_id"]: r.get("hypothesis") or "" for r in apple_rows
             if r.get("engine") == APPLE_DICTATION and not r.get("error")}
    lacking = [r["clip_id"] for r in picked if r["clip_id"] not in apple]
    if lacking:
        raise ValueError(f"hi: {len(lacking)} clips have no Apple row, first {lacking[0]}")
    manifest = {r["clip_id"]: r for r in picked}

    def arm(hyps: dict[str, str]) -> dict:
        w, c = _group_sums(manifest, hyps, "hi", "wer"), _group_sums(manifest, hyps, "hi", "cer")
        rate = lambda g: sum(e for e, _ in g.values()) / sum(n for _, n in g.values())  # noqa: E731
        return {"wer": rate(w), "wer_ci": list(bootstrap_ci(w, seed=seed)), "cer": rate(c),
                "cer_ci": list(bootstrap_ci(c, seed=seed)), "_w": w, "_c": c}

    live = arm({cid: session_text(ours[cid]) for cid in manifest})
    app = arm({cid: apple[cid] for cid in manifest})
    d = paired(live["_w"], app["_w"], seed=seed)
    dc = paired(live["_c"], app["_c"], seed=seed)
    verdict = "ours" if d[2] < 0 else "Apple" if d[1] > 0 else "tie"
    out = {"language": "hi", "clips": len(picked), "sentences": len(live["_w"]),
           "words": sum(n for _, n in live["_w"].values()), "ours_live": live, "apple": app,
           "ours_live_minus_apple": list(d), "ours_live_minus_apple_cer": list(dc), "verdict": verdict,
           "whole_file": {}}
    by_model: dict[str, dict[str, str]] = {}
    for r in whole_file_rows or []:
        if r["clip_id"] in manifest and not r.get("error"):
            by_model.setdefault(r.get("model", r["engine"]), {})[r["clip_id"]] = r.get("hypothesis") or ""
    for model, hyps in sorted(by_model.items()):
        if set(hyps) != set(manifest):
            continue
        a = arm(hyps)
        a["minus_apple"] = list(paired(a["_w"], app["_w"], seed=seed))
        a["live_minus_whole_file"] = list(paired(live["_w"], a["_w"], seed=seed))
        out["whole_file"][model] = a
    for v in [out["ours_live"], out["apple"], *out["whole_file"].values()]:
        v.pop("_w"), v.pop("_c")
    return out


def score_cjk(lang: str, picked: list[dict], ours: dict[str, dict], apple: dict[str, dict],
              engine_only: list[dict] | None = None, ours_engine: str = "coreml") -> dict:
    """#417: both arms on the shipped path (the app's caption lines), scored by #385's character rules (edacc_eval.cjk:
    CER after NFKC, Traditional -> Simplified, numerals, no punctuation or spaces), pooled over FLEURS sentences, with
    95% bootstrap intervals and a paired difference (ours minus Apple). A session that left its engine, errored, or is
    missing fails the run. `engine_only`: #385's whole-file rows for the same clips, for the live-vs-file comparison.
    O(clips * characters^2) alignments, O(1,000 * sentences) per interval."""
    from edacc_eval import cjk
    from edacc_eval.wer import bootstrap_ci

    for arm, sessions, plan_engine, name in (("ours", ours, "parakeet", OURS_OFFLINE), ("apple", apple, "apple", "apple")):
        missing = [r["clip_id"] for r in picked if r["clip_id"] not in sessions]
        if missing:
            raise ValueError(f"{lang} {arm}: {len(missing)} sessions missing, first {missing[0]}")
        for r in picked:
            if sessions[r["clip_id"]].get("error"):
                raise ValueError(f"{lang} {arm}: {r['clip_id']} has an error ({sessions[r['clip_id']]['error']}): rerun it")
        strays = [r["clip_id"] for r in picked if not stayed_on(sessions[r["clip_id"]], plan_engine, name)]
        if strays:
            raise ValueError(f"{lang} {arm}: {len(strays)} sessions did not stay on {name}, first {strays[0]}")

    def groups(text_of) -> dict[str, tuple[int, int]]:
        out: dict[str, tuple[int, int]] = {}
        for r in picked:
            c = cjk.char_errors(r["reference"], text_of(r["clip_id"]), lang)
            e, n = out.get(r["group"], (0, 0))
            out[r["group"]] = (e + c.errors, n + c.n)
        return out

    def rate(g: dict) -> float:
        return sum(e for e, _ in g.values()) / sum(n for _, n in g.values())

    app = groups(lambda c: session_text(ours[c]))
    theirs = groups(lambda c: session_text(apple[c]))
    d = paired_difference(app, theirs, seed=385)
    winner, reason = cjk.verdict(*d)
    out = {"language": lang, "clips": len(picked), "sentences": len(app), "chars": sum(n for _, n in app.values()),
           "app_cer": rate(app), "app_cer_ci": list(bootstrap_ci(app, seed=385)),
           "apple_cer": rate(theirs), "apple_cer_ci": list(bootstrap_ci(theirs, seed=385)),
           "app_minus_apple": list(d), "winner": winner, "reason": reason,
           "fallbacks": {"ours": sum(len(ours[r["clip_id"]].get("fallbacks", [])) for r in picked),
                         "apple": sum(len(apple[r["clip_id"]].get("fallbacks", [])) for r in picked)}}
    alone: dict[str, dict[str, str]] = {ours_engine: {}, APPLE_ENGINE: {}}
    for r in engine_only or []:
        if r["engine"] in alone and not r.get("error"):
            alone[r["engine"]][r["clip_id"]] = r.get("hypothesis") or ""
    for key, engine in (("ours_alone", ours_engine), ("apple_alone", APPLE_ENGINE)):
        if engine_only is not None and all(r["clip_id"] in alone[engine] for r in picked):
            g = groups(lambda c: alone[engine][c])
            out[f"{key}_cer"] = rate(g)
            out[f"app_minus_{key}"] = list(paired_difference(app, g, seed=385))
    return out


def normalize(text: str | None, lang: str) -> str:
    """#318's rules. Serbian is compared in Latin, whichever script either side is in (#204)."""
    return normalize_gap(to_latin(text or "") if lang == "sr" else text, lang)


def _rows(path: Path) -> list[dict]:
    return [json.loads(l) for l in path.read_text(encoding="utf-8").splitlines() if l.strip()]


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("pick")
    p.add_argument("--shard", type=Path, required=True)
    p.add_argument("--n", type=int, default=60)
    p.add_argument("--out", type=Path, required=True)
    h = sub.add_parser("score-hi", help="#428: Hindi, ours live vs Apple DictationTranscriber whole-file")
    h.add_argument("--picked", type=Path, required=True)
    h.add_argument("--ours", type=Path, required=True, help="the sessions folder of our arm")
    h.add_argument("--apple", type=Path, required=True, help="engine-eval rows of apple-dictation hi-IN")
    h.add_argument("--whole-file", type=Path, action="append", default=[])
    h.add_argument("--out", type=Path, required=True)
    s = sub.add_parser("score")
    s.add_argument("--lang", required=True)
    s.add_argument("--picked", type=Path, required=True)
    s.add_argument("--engine-only", type=Path, required=True)
    s.add_argument("--out", type=Path, required=True)
    c = sub.add_parser("score-cjk", help="#417: ours and Apple both replayed; CER by #385's rules")
    c.add_argument("--lang", required=True)
    c.add_argument("--picked", type=Path, required=True)
    c.add_argument("--ours", type=Path, required=True, help="sessions folder of Seal's engine")
    c.add_argument("--apple", type=Path, required=True, help="sessions folder of Apple's engine")
    c.add_argument("--engine-only", type=Path, action="append", default=[], help="#385 result files, repeatable")
    c.add_argument("--ours-engine", default="coreml", help="the engine name of ours in the engine-only rows")
    c.add_argument("--out", type=Path, required=True)
    a = ap.parse_args(argv)
    if a.cmd == "score-cjk":
        def load(d: Path) -> dict[str, dict]:
            return {f.stem: json.loads(f.read_text()) for f in d.glob("*.json")}
        only = [r for p in a.engine_only for r in _rows(p)] if a.engine_only else None
        res = score_cjk(a.lang, _rows(a.picked / "picked.jsonl"), load(a.ours), load(a.apple), only, a.ours_engine)
        a.out.write_text(json.dumps(res, indent=1, ensure_ascii=False) + "\n")
        print(json.dumps(res, ensure_ascii=False))
        return 0
    if a.cmd == "pick":
        a.out.mkdir(parents=True, exist_ok=True)
        chosen = pick(_rows(a.shard / "manifest.jsonl"), a.n)
        for r in chosen:
            subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEF32@48000", "-c", "1", str(a.shard / r["file"]),
                            str(a.out / f"{r['clip_id']}.wav")], check=True)
        (a.out / "picked.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in chosen), encoding="utf-8")
        (a.out / "list.jsonl").write_text("".join(json.dumps({"id": r["clip_id"], "file": f"{r['clip_id']}.wav"}) + "\n" for r in chosen))
        print(f"{len(chosen)} clips, {sum(r['audio_seconds'] for r in chosen) / 60:.1f} min")
        return 0
    if a.cmd == "score-hi":
        ours = {f.stem: json.loads(f.read_text()) for f in a.ours.glob("*.json")}
        whole = [r for p in a.whole_file for r in _rows(p)]
        res = score_hindi(_rows(a.picked / "picked.jsonl"), ours, _rows(a.apple), whole)
        a.out.write_text(json.dumps(res, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
        print(json.dumps({k: res[k] for k in ("clips", "ours_live", "apple", "ours_live_minus_apple", "verdict")}))
        return 0
    sessions = {f.stem: json.loads(f.read_text()) for f in (a.picked / "sessions").glob("*.json")}
    res = score(a.lang, _rows(a.picked / "picked.jsonl"), sessions, _rows(a.engine_only))
    a.out.write_text(json.dumps(res, indent=1) + "\n")
    print(json.dumps(res))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
