"""#427: a held-out Tagalog set that is not FLEURS, from the Silencio Philippines Pack sample
(`SilencioNetwork/tagalog-filipino-speech`, CC BY-NC 4.0: scoring only, never training).

90 unscripted clips (16 speakers, mostly phones, mean 81 s), human transcripts, word timings from a forced aligner.
Clips are cut into segments of at most `max_seconds` at pauses between aligned words, as a live caption engine sees
speech after voice detection; the reference of a segment is its human words. As for FLEURS (europe.select_clips),
segments whose reference has a digit are left out. The bootstrap unit is the speaker.

Same shard format as fleurs.py: <out>/index.json, <out>/shard-001/{audio/*.wav, manifest.jsonl}. Audio and
transcripts stay on the data drive; only error rates go in the repo.
"""
from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

from .shards import TARGET_SR

PAD = 0.25  # seconds of audio kept either side of a segment's words, never past the middle of the gap


@dataclass(frozen=True)
class Segment:
    start: float
    end: float
    words: tuple


def segment_words(words: list[dict], duration: float, max_seconds: float = 20.0, pause: float = 0.5,
                  min_seconds: float = 3.0) -> list[Segment]:
    """Greedy cut of aligned words: a new segment starts at a pause >= `pause` s once the segment is >= `min_seconds`,
    and always before a word that would take it past `max_seconds`. Boundaries sit in the gaps (the word edge plus
    PAD, at most the gap's middle). Words with no usable timing are dropped from both sides (the reference loses them
    too). O(words)."""
    ws = [w for w in words if w.get("text", "").strip() and w.get("start") is not None and w.get("end") is not None
          and float(w["end"]) >= float(w["start"])]
    ws.sort(key=lambda w: float(w["start"]))
    groups: list[list[dict]] = []
    for w in ws:
        if groups:
            cur = groups[-1]
            gap = float(w["start"]) - float(cur[-1]["end"])
            span = float(cur[-1]["end"]) - float(cur[0]["start"])
            if float(w["end"]) - float(cur[0]["start"]) > max_seconds or (gap >= pause and span >= min_seconds):
                groups.append([w])
                continue
            cur.append(w)
        else:
            groups.append([w])
    out = []
    for k, g in enumerate(groups):
        s, e = float(g[0]["start"]), float(g[-1]["end"])
        lo = 0.0 if k == 0 else (float(groups[k - 1][-1]["end"]) + s) / 2
        hi = duration if k == len(groups) - 1 else (e + float(groups[k + 1][0]["start"])) / 2
        out.append(Segment(max(lo, s - PAD, 0.0), min(hi, e + PAD, duration), tuple(w["text"] for w in g)))
    return out


def build_shard(parquet_dir: Path, out_dir: Path, revision: str, max_seconds: float = 20.0) -> dict:
    """Reads every *.parquet in parquet_dir (rows: audio{bytes}, speaker_id, gender, duration, words). Rerunnable."""
    import pyarrow.parquet as pq
    import soundfile as sf
    from .europe import has_digit
    from .fleurs import _to_16k_mono

    out_dir = Path(out_dir)
    shard = out_dir / "shard-001"
    (shard / "audio").mkdir(parents=True, exist_ok=True)
    rows_out, n_clips, speakers, dropped_words, digits = [], 0, set(), 0, 0
    cols = ["audio", "speaker_id", "gender", "duration", "words"]
    for f in sorted(Path(parquet_dir).glob("*.parquet")):
        pf = pq.ParquetFile(f)
        for rg in range(pf.num_row_groups):
            for row in pf.read_row_group(rg, columns=cols).to_pylist():  # a row group at a time (~20 clips)
                audio = _to_16k_mono(row["audio"]["bytes"])
                dur = len(audio) / TARGET_SR
                segs = segment_words(row["words"] or [], dur, max_seconds)
                dropped_words += len(row["words"] or []) - sum(len(s.words) for s in segs)
                clip = f"tl-silencio-{n_clips:03d}"
                for k, s in enumerate(segs):
                    cid = f"{clip}-{k:03d}"
                    if has_digit(" ".join(s.words)):
                        digits += 1
                        continue
                    wav = shard / "audio" / f"{cid}.wav"
                    tmp = wav.with_suffix(".wav.tmp")
                    sf.write(tmp, audio[int(s.start * TARGET_SR):int(s.end * TARGET_SR)], TARGET_SR, format="WAV",
                             subtype="PCM_16")
                    tmp.replace(wav)
                    rows_out.append({"clip_id": cid, "file": f"audio/{cid}.wav", "split": "test",
                                     "speaker": row["speaker_id"], "accent": "silencio-ph",
                                     "gender": (row["gender"] or "").lower(), "language": "tl", "locale": [],
                                     "group": row["speaker_id"], "reference": " ".join(s.words),
                                     "audio_seconds": round(s.end - s.start, 3), "source_clip": clip})
                n_clips += 1
                speakers.add(row["speaker_id"])
    manifest = shard / "manifest.jsonl"
    tmp = manifest.with_suffix(".jsonl.tmp")
    tmp.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows_out), encoding="utf-8")
    tmp.replace(manifest)
    summary = {"language": "tl", "set": "silencio", "source": f"SilencioNetwork/tagalog-filipino-speech@{revision}",
               "licence": "CC BY-NC 4.0 (scoring only)", "source_clips": n_clips, "clips": len(rows_out), "excluded_digits": digits,
               "speakers": len(speakers), "dropped_words": dropped_words, "max_seconds": max_seconds,
               "audio_hours": round(sum(r["audio_seconds"] for r in rows_out) / 3600, 3), "shards": ["shard-001"],
               "group": "speaker"}
    (out_dir / "index.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    return summary
