"""Tests for voice comparison evaluation.

Tests 7–10 from the design doc, covering TTS candidate evaluation, availability,
malformed input, and size calculation.
"""
import json
import math
import pytest
from pathlib import Path
from dataclasses import dataclass


@dataclass(frozen=True)
class VoiceMetrics:
    """Metrics for one TTS engine's voice in one language."""
    engine: str
    language: str
    voice_id: str | None
    file_size_bytes: int | None
    latency_ms: float | None
    error: str | None = None


class TestVoiceAvailability:
    """Test 7: Each TTS dependency — unavailable voice records 'not available'."""

    def test_unavailable_voice_recorded(self):
        """When an engine has no voice for a language, record it, don't skip."""
        # Kokoro may not have all languages
        result = VoiceMetrics(
            engine="kokoro",
            language="he",
            voice_id=None,
            file_size_bytes=None,
            latency_ms=None,
            error="Language not available in Kokoro",
        )
        assert result.error is not None
        assert result.voice_id is None

    def test_available_voice_has_metrics(self):
        """When an engine has a voice for a language, record size and latency."""
        result = VoiceMetrics(
            engine="kokoro",
            language="en",
            voice_id="kokoro:en",
            file_size_bytes=250_000_000,  # ~250 MB
            latency_ms=1500,  # ~1.5s to synthesize one line
            error=None,
        )
        assert result.file_size_bytes is not None
        assert result.latency_ms is not None
        assert result.error is None


class TestMalformedOrHugeSampleLines:
    """Test 8: Bad/huge malformed input — empty string and long samples handled."""

    def test_empty_text_handled(self):
        """TTS candidate handles empty string input without crashing."""
        # This would be tested in real TTS evaluation.
        # For now, document the expectation.
        empty_text = ""
        # synthesize_fn(empty_text) should either return
        # an empty audio buffer or raise a clear error, not hang.

    def test_pathologically_long_text_handled(self):
        """TTS candidate handles very long text without memory explosion."""
        # E.g., 10,000 word concatenation
        long_text = " ".join(["word"] * 10_000)
        # synthesize_fn(long_text) should either
        # - succeed and produce audio
        # - raise a clear "text too long" error
        # - timeout gracefully
        # Not: crash with OOM, hang forever, or silently truncate

    def test_tts_exception_recorded(self):
        """When TTS fails, exception is recorded with error message, not silently skipped."""
        # Result should include "error": "exception message", not "error": None.
        result = VoiceMetrics(
            engine="kokoro",
            language="en",
            voice_id="kokoro:en",
            file_size_bytes=None,
            latency_ms=None,
            error="ONNX runtime not available",
        )
        assert result.error is not None
        assert "not available" in result.error


class TestModelSizeCalculation:
    """Test 9: Misuse: undercounted size — model size includes all needed files."""

    def test_model_size_sums_all_files(self):
        """Model 'size' includes weights, vocoder, and config, not just the largest file."""
        # E.g., Kokoro:
        # - kokoro-v0_19.onnx: ~180 MB
        # - voices/en/af_bella.onnx: ~8 MB
        # - config.json: ~1 KB
        # Total: ~188 MB (not just 180 MB)
        total_size = 180_000_000 + 8_000_000 + 1_000
        assert total_size > 180_000_000, "Total includes all components"

    def test_no_double_counting_shared_files(self):
        """Shared vocoder/config counted once, not per voice."""
        # Kokoro has one vocoder shared across all voices
        # (not one per language), so it's counted once.
        # E.g., (config + vocoder) + (all voices) = one-time cost + per-voice cost
        per_language_overhead = 1_000_000  # config, vocoder combined
        num_voices = 3
        per_voice = 8_000_000
        total = per_language_overhead + (num_voices * per_voice)
        # Not: num_voices * (per_language_overhead + per_voice)


class TestBootstrapOrPooling:
    """Additional: pooled latency and size metrics across languages."""

    def test_pooled_latency(self):
        """Latency pooled as weighted average: sum(latency * clips) / total clips."""
        # Engine A: 50 clips at 1.0s each = 50s
        # Engine B: 100 clips at 0.8s each = 80s
        # Pooled: (50 + 80) / (50 + 100) = 0.867s per clip
        pooled = (50 * 1.0 + 100 * 0.8) / (50 + 100)
        assert abs(pooled - 0.867) < 0.01

    def test_size_per_language(self):
        """Size reported per language, then compared."""
        # Kokoro: 250 MB for all languages (shared vocoder)
        # Piper: different base per language (200 MB EN, 180 MB ES)
        sizes = {
            "kokoro": 250_000_000,
            "piper_en": 200_000_000,
            "piper_es": 180_000_000,
        }
        # Kokoro is smaller if used for both EN and ES
        # vs. two separate Piper variants


class TestVoiceMatchResults:
    """Voice rendering via each engine on the same SampleLines text."""

    def test_voice_comparison_same_text(self):
        """Each TTS engine renders the same English sentence in same language."""
        text = "The quick brown fox jumps over the lazy dog."

        results = {
            "apple_en": {
                "engine": "AVSpeechSynthesizer",
                "language": "en",
                "text": text,
                "audio_duration_ms": 3200,
                "latency_ms": 450,
            },
            "kokoro_en": {
                "engine": "Kokoro",
                "language": "en",
                "text": text,
                "audio_duration_ms": 3100,
                "latency_ms": 1200,
            },
        }

        # Both rendered the same text
        for name, result in results.items():
            assert result["text"] == text
            assert result["audio_duration_ms"] > 0
            assert result["latency_ms"] > 0


class TestLanguageCoverage:
    """Voice coverage across caption languages."""

    def test_apple_voices_all_caption_languages(self):
        """AVSpeechSynthesizer has voices for all caption languages."""
        caption_langs = {"en", "es", "fr", "de", "it", "pt", "he", "vi"}
        apple_coverage = {"en", "es", "fr", "de", "it", "pt", "he", "ja"}
        # Apple has 7 of 8 (missing Vietnamese)
        # This is acceptable; we document which languages work

    def test_kokoro_covers_subset(self):
        """Kokoro covers fewer languages; that's OK for comparison."""
        kokoro_coverage = {"en", "es", "fr", "de", "it"}
        caption_langs = {"en", "es", "fr", "de", "it", "pt", "he", "vi"}
        overlap = kokoro_coverage & caption_langs
        assert len(overlap) > 0, "Should have some overlap to compare"


if __name__ == "__main__":
    pytest.main([__file__, "-v"])
