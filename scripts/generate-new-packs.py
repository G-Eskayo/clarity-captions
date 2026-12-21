#!/usr/bin/env python3
"""Helper script to generate the Parakeet and Sortformer pack JSONs."""
import json
import sys
from pathlib import Path

MODELS = Path(__file__).resolve().parent / "models"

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
              credit: str, kind: str = "speech") -> dict:
    return {"id": pack_id, "kind": kind, "languages": languages, "engine": engine, "minAppBuild": min_app_build,
            "sizeOnDisk": sum(f["size"] for f in files), "files": files, "builds": {"coreml": files}, "credit": credit}

# Generate Parakeet pack
parakeet_files = read_sha256_list((MODELS / "ultra-pal6.sha256").read_text(encoding="utf-8"))
parakeet_languages = [
    "en-US", "es-ES", "fr-FR", "de-DE", "it-IT", "pt-BR",  # core languages
    "cs-CZ", "da-DK", "fi-FI", "hr-HR", "hu-HU", "nl-NL", "pl-PL", "ro-RO", "ru-RU", "sk-SK", "sv-SE", "uk-UA",  # sealOnlyLocales
]
parakeet_pack = pack_json(parakeet_files, pack_id="speech-parakeet-ultra-pal6-v1", languages=parakeet_languages,
                          engine="parakeet", kind="speech", min_app_build=11,
                          credit="Parakeet Ultra by NVIDIA")
(MODELS / "packs" / "speech-parakeet-ultra-pal6-v1.pack.json").write_text(json.dumps(parakeet_pack, indent=2, ensure_ascii=False) + "\n")
print(f"Generated: speech-parakeet-ultra-pal6-v1.pack.json ({parakeet_pack['sizeOnDisk'] // (1024*1024)} MB)")

# Generate Sortformer (diarizer) pack
sortformer_files = read_sha256_list((MODELS / "sortformer-pal6.sha256").read_text(encoding="utf-8"))
sortformer_pack = pack_json(sortformer_files, pack_id="diarizer-sortformer-pal6-v1", languages=[],
                            engine="sortformer", kind="diarizer", min_app_build=11,
                            credit="Sortformer speaker diarizer")
(MODELS / "packs" / "diarizer-sortformer-pal6-v1.pack.json").write_text(json.dumps(sortformer_pack, indent=2, ensure_ascii=False) + "\n")
print(f"Generated: diarizer-sortformer-pal6-v1.pack.json ({sortformer_pack['sizeOnDisk'] // (1024*1024)} MB)")
