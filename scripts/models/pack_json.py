"""Writes a Seal pack's pack.json (ADR 0029 §5, CaptionCore `LanguagePack`) from its committed sha256 list (#337).

    python3 -I scripts/models/pack_json.py he-zipformer-pal4 --id speech-he-zipformer-pal4-v1 --language he-IL \
        --engine zipformer --min-app-build 11 --credit "<one line>" > scripts/models/packs/<id>.pack.json

The sha256 list (scripts/models/<variant>.sha256, ADR 0025) stays the one source for which files a model has and
what they hash to; pack.json is the same list as JSON, plus the pack's id, languages and credit. The app checks every
file against it before first use. `builds.<runtime>` repeats `files` (cross-device-backend §3.4): `coreml` for the
Apple packs, `onnx` (`--runtime onnx`) for the Android packs Play Asset Delivery carries (#437). O(lines).
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

MODELS = Path(__file__).resolve().parent


def read_sha256_list(text: str) -> list[dict]:
    files = []
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        digest, size, rel = line.split(None, 2)
        if len(digest) != 64 or rel.startswith("/") or ".." in rel.split("/"):
            raise ValueError(f"bad line: {line}")
        files.append({"path": rel, "size": int(size), "sha256": digest})
    if not files:
        raise ValueError("the sha256 list is empty")
    paths = [f["path"] for f in files]
    if len(set(paths)) != len(paths):
        raise ValueError("a path is listed twice")
    return sorted(files, key=lambda f: f["path"])


def pack_json(files: list[dict], *, pack_id: str, languages: list[str], engine: str, min_app_build: int,
              credit: str, kind: str = "speech", runtime: str = "coreml") -> dict:
    return {"id": pack_id, "kind": kind, "languages": languages, "engine": engine, "minAppBuild": min_app_build,
            "sizeOnDisk": sum(f["size"] for f in files), "files": files, "builds": {runtime: files}, "credit": credit}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("variant", help="the name of scripts/models/<variant>.sha256")
    ap.add_argument("--id", required=True)
    ap.add_argument("--language", action="append", default=[], help="repeat per caption language; none for speaker labels")
    ap.add_argument("--engine", required=True, choices=["parakeet", "zipformer", "sortformer"])
    ap.add_argument("--kind", default="speech", choices=["speech", "diarizer"])
    ap.add_argument("--min-app-build", type=int, required=True)
    ap.add_argument("--credit", required=True)
    ap.add_argument("--runtime", default="coreml", choices=["coreml", "onnx"], help="onnx: an Android pack (#437)")
    a = ap.parse_args(argv)
    if (a.kind == "speech") != bool(a.language):
        ap.error("a speech pack names its languages; a diarizer pack has none")
    files = read_sha256_list((MODELS / f"{a.variant}.sha256").read_text(encoding="utf-8"))
    doc = pack_json(files, pack_id=a.id, languages=a.language, engine=a.engine, min_app_build=a.min_app_build,
                    credit=a.credit, kind=a.kind, runtime=a.runtime)
    sys.stdout.write(json.dumps(doc, indent=2, ensure_ascii=False) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
