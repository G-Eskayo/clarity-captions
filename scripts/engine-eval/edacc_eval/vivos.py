"""The VIVOS test set as a shard set (#319): the out-of-domain Vietnamese test for the VietASR fine-tune.

    python -m edacc_eval.vivos --corpus <vivos dir> --out <shards>/vivos

The fine-tune trained on FLEURS train (dev chose the epoch), so FLEURS test alone can't show that it generalises. VIVOS test is 760
clips read by 19 speakers. The bootstrap group is the speaker, so a confidence interval covers new voices, not new
sentences from the same ones. Same shard format as fleurs.py.

Licence: CC BY-NC-SA 4.0. Score with it only: never train on it, and never redistribute the audio or transcripts.
"""
from __future__ import annotations

import argparse
import json
import re
from dataclasses import dataclass
from pathlib import Path

from .shards import TARGET_SR, _to_16k_mono, assign_shards, shard_count

_ID = re.compile(r"([A-Za-z0-9]+)_[A-Za-z0-9]+")
_GENDERS = {"m": "male", "f": "female"}


@dataclass(frozen=True)
class VivosClip:
    clip_id: str
    speaker: str
    gender: str
    reference: str
    audio_seconds: float
    wav: Path


def read_prompts(path: Path) -> dict[str, str]:
    """prompts.txt: `<speaker>_<utterance> <TRANSCRIPT>` per line -> utterance id -> transcript."""
    out: dict[str, str] = {}
    for n, line in enumerate(Path(path).read_text(encoding="utf-8").splitlines(), start=1):
        if not line.strip():
            continue
        utt, _, text = line.strip().partition(" ")
        if not _ID.fullmatch(utt) or not text.strip() or utt in out:
            raise ValueError(f"{path} line {n}: bad id, no text or a duplicate: {line!r}")
        out[utt] = text.strip()
    return out


def _read_clips(test: Path) -> list[VivosClip]:
    import soundfile as sf

    prompts = read_prompts(test / "prompts.txt")
    genders = dict(line.split()[:2] for line in (test / "genders.txt").read_text().splitlines() if line.strip())
    waves = {p.stem: p for p in (test / "waves").glob("*/*.wav")}
    if missing := sorted(set(prompts) - set(waves)):
        raise FileNotFoundError(f"{len(missing)} prompt(s) without audio, e.g. {missing[0]}")
    if extra := sorted(set(waves) - set(prompts)):
        raise ValueError(f"{len(extra)} audio file(s) without a prompt, e.g. {extra[0]}")
    clips = []
    for utt, text in prompts.items():
        speaker = utt.split("_")[0]
        gender = _GENDERS.get(genders.get(speaker, "").lower())
        if gender is None:
            raise ValueError(f"no gender for speaker {speaker}")
        info = sf.info(waves[utt])
        clips.append(VivosClip(f"vivos-{utt}", speaker, gender, text, round(info.frames / info.samplerate, 3),
                               waves[utt]))
    return clips


def build_vivos_shards(corpus_dir: Path, out_dir: Path, target_hours: float = 1.0) -> dict:
    """Writes <out>/{index.json, shard-NNN/{audio/*.wav, manifest.jsonl}}; index.json last. Rerunnable."""
    import soundfile as sf

    out_dir = Path(out_dir)
    clips = _read_clips(Path(corpus_dir) / "test")
    n = shard_count(sum(c.audio_seconds for c in clips), target_hours)
    names = [f"shard-{k + 1:03d}" for k in range(n)]
    for name, members in zip(names, assign_shards(clips, n, key="speaker")):
        (out_dir / name / "audio").mkdir(parents=True, exist_ok=True)
        rows = []
        for c in members:
            wav = out_dir / name / "audio" / f"{c.clip_id}.wav"
            tmp = wav.with_suffix(".wav.tmp")
            sf.write(tmp, _to_16k_mono(c.wav.read_bytes()), TARGET_SR, format="WAV", subtype="PCM_16")
            tmp.replace(wav)
            rows.append({"clip_id": c.clip_id, "file": f"audio/{c.clip_id}.wav", "split": "test",
                         "speaker": c.speaker, "accent": "vivos", "gender": c.gender, "language": "vi",
                         "locale": ["vi-VN"], "group": c.speaker, "reference": c.reference,
                         "audio_seconds": c.audio_seconds})
        manifest = out_dir / name / "manifest.jsonl"
        tmp = manifest.with_suffix(".jsonl.tmp")
        tmp.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows), encoding="utf-8")
        tmp.replace(manifest)
    summary = {"language": "vi", "config": "vivos", "locales": ["vi-VN"], "n_shards": n, "clips": len(clips),
               "speakers": len({c.speaker for c in clips}),
               "audio_hours": round(sum(c.audio_seconds for c in clips) / 3600, 3), "shards": names,
               "target_hours": target_hours}
    (out_dir / "index.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    return summary


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--corpus", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--target-hours", type=float, default=1.0)
    a = ap.parse_args(argv)
    print(json.dumps(build_vivos_shards(a.corpus, a.out, a.target_hours), indent=2))


if __name__ == "__main__":
    main()
