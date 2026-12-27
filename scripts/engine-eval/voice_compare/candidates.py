"""TTS voice candidates: HuggingFace/vendor, license, language coverage.

Excludes non-commercial licenses per ADR 0007 (paid app constraint).
Focus: free and Apache-licensed open TTS only (Kokoro, free Piper voices).
Paid Piper voices deferred per the Decision in the ticket.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Mapping, Set, Optional


@dataclass(frozen=True)
class TTSModel:
    """A text-to-speech (voice) candidate for evaluation."""
    name: str
    hf_repo: Optional[str]                # HF repo if applicable, None for Apple native
    license: str
    supported_languages: Set[str]         # ISO 639-1 codes for which voices exist
    is_commercial_ok: bool
    model_size_bytes: Optional[int] = None  # Total size (all voices + config), None if not measured
    is_apple_native: bool = False         # True for AVSpeechSynthesizer
    notes: str = ""


# TTS voice candidates, sorted by commercial viability.
CANDIDATES: Mapping[str, TTSModel] = {
    "apple": TTSModel(
        name="AVSpeechSynthesizer",
        hf_repo=None,
        license="Apple",
        is_commercial_ok=True,
        is_apple_native=True,
        supported_languages={
            "en", "es", "fr", "de", "it", "pt", "ro", "ru",
            "ja", "ko", "zh", "th", "ar", "he",
        },
        notes="iOS native, no licensing; ship-ready voice quality baseline",
    ),
    "kokoro": TTSModel(
        name="Kokoro",
        hf_repo="hexgrad/Kokoro-82M",
        license="Apache-2.0",
        is_commercial_ok=True,
        supported_languages={"en", "es", "fr", "de", "it", "ja", "ko", "zh", "pt"},
        notes="82 M params, real-time on modern phones, natural-sounding",
    ),
    "piper_free": TTSModel(
        name="Piper (free voices)",
        hf_repo="rhasspy/piper",
        license="MIT",
        is_commercial_ok=True,
        supported_languages={
            "af", "ca", "cs", "cy", "da", "de", "el", "en", "es", "fa",
            "fi", "fr", "hu", "it", "ja", "ka", "kk", "ko", "nb", "nl",
            "pl", "pt", "ro", "ru", "sk", "sv", "tr", "uk", "vi", "zh",
        },
        notes="30+ free voices, variable quality; MIT-licensed; some languages only on GitHub",
    ),
}


def shippable_candidates() -> Mapping[str, TTSModel]:
    """Return only models with commercial-friendly licenses."""
    return {k: v for k, v in CANDIDATES.items() if v.is_commercial_ok}


def apple_baseline() -> TTSModel:
    """Return the Apple baseline for comparison."""
    return CANDIDATES["apple"]
