"""Language identification model candidates: HuggingFace repo, license, language coverage.

Models are excluded if their license is non-commercial (CC-BY-NC, Share-Alike variants)
per ADR 0007's $4.99 paid-app constraint — a shipped app cannot depend on "free for research
only" models.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Mapping, Set


@dataclass(frozen=True)
class LanguageIDModel:
    """A language identification model candidate for evaluation."""
    name: str
    hf_repo: str
    license: str                          # e.g. "Apache-2.0", "CC-BY-NC-4.0"
    supported_languages: Set[str]         # ISO 639-1 codes
    is_commercial_ok: bool                # True if license allows shipping in a paid app
    model_size_mb: float | None = None    # Approximate size, None if not yet measured
    notes: str = ""


# Language ID models. Sorted by commercial viability (shippable first) for readability.
# EXCLUDED: GlotLID (cis-lmu/glotlid) and Panlingua are text-based models (XLM-R).
# They require transcribed text input, not audio. This evaluation tests audio-based language ID.
CANDIDATES: Mapping[str, LanguageIDModel] = {
    "lid_fbk": LanguageIDModel(
        name="LID-FBK",
        hf_repo="facebook/xlm-roberta-base-finetuned-lid",
        license="CC-BY-NC-4.0",
        is_commercial_ok=False,
        supported_languages={"en", "fr", "de", "es", "it"},  # Minimal set for exclusion check
        notes="CC-BY-NC license; excluded from shippable comparison (non-commercial only); also text-based, not audio",
    ),
}


def shippable_candidates() -> Mapping[str, LanguageIDModel]:
    """Return only models with commercial-friendly licenses for the shipped app comparison."""
    return {k: v for k, v in CANDIDATES.items() if v.is_commercial_ok}
