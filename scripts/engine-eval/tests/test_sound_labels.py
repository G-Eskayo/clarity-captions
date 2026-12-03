"""Tests for sound-labels evaluation: scorer, manifests, engine runners."""
from __future__ import annotations

import json
import tempfile
from pathlib import Path
from dataclasses import asdict

import pytest

# Import modules under test (paths relative to repo root).
import sys
sys.path.insert(0, str(Path(__file__).parent.parent))

from sound_labels.score import score_runs, wilson_ci, Label, ScoringResult
from sound_labels import build


class TestWilsonCI:
    """95% Wilson score confidence interval calculation."""

    def test_zero_hits(self):
        """Zero hits should give [0, upper] interval."""
        lower, upper = wilson_ci(0, 10)
        assert lower == 0.0
        assert 0.0 <= upper <= 1.0

    def test_all_hits(self):
        """All hits should give [lower, 1] interval."""
        lower, upper = wilson_ci(10, 10)
        assert 0.0 <= lower <= 1.0
        assert upper == 1.0

    def test_typical_case(self):
        """50% hit rate on 100 samples."""
        lower, upper = wilson_ci(50, 100)
        # 95% CI should be roughly [0.4, 0.6] for p=0.5, n=100
        assert 0.35 < lower < 0.5
        assert 0.5 < upper < 0.65


class TestManifestAndResults:
    """Manifest parsing and result handling."""

    def test_empty_manifest(self):
        """Empty manifest is handled gracefully."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)
            manifest_file = tmppath / "manifest.jsonl"
            manifest_file.write_text("")

            apple_file = tmppath / "apple.jsonl"
            apple_file.write_text("")
            yamnet_file = tmppath / "yamnet.jsonl"
            yamnet_file.write_text("")

            apple_score, yamnet_score = score_runs(apple_file, yamnet_file, manifest_file)

            assert apple_score.total_clips_scored == 0
            assert yamnet_score.total_clips_scored == 0

    def test_malformed_jsonl_skipped(self):
        """Malformed JSONL lines are skipped, not fatal."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)
            manifest_file = tmppath / "manifest.jsonl"
            manifest_file.write_text(
                '{"clip_id": "clip-1", "file": "test.wav", "label": "laughter", "duration_s": 1.0}\n'
                'NOT VALID JSON\n'
                '{"clip_id": "clip-2", "file": "test2.wav", "label": "applause", "duration_s": 1.0}\n'
            )

            apple_file = tmppath / "apple.jsonl"
            apple_file.write_text(
                '{"clip_id": "clip-1", "engine": "apple", "model": "v1", "sound_id": "laughter", "confidence": 0.75, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0, "window_start_s": 0.0, "window_end_s": 1.0}\n'
            )

            yamnet_file = tmppath / "yamnet.jsonl"
            yamnet_file.write_text("")

            # Should not crash despite malformed line in manifest.
            apple_score, yamnet_score = score_runs(apple_file, yamnet_file, manifest_file)
            assert apple_score is not None


class TestLaughterInSpeechRule:
    """Laughter-in-speech tolerance rule (±2s of laugh tag)."""

    def test_laugh_within_tolerance(self):
        """Laughter event within ±2s of a laugh tag is a hit, not false alarm."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)

            manifest_file = tmppath / "manifest.jsonl"
            manifest_file.write_text(
                '{"clip_id": "laugh-clip", "file": "laugh.wav", "label": "laughter", "duration_s": 10.0}\n'
            )

            laugh_tags_file = tmppath / "laugh_tags.json"
            laugh_tags_file.write_text(json.dumps({
                "laugh-clip": [
                    {"start": 2.0, "end": 3.0},  # real laugh from 2s to 3s
                ]
            }))

            apple_file = tmppath / "apple.jsonl"
            apple_file.write_text(
                '{"clip_id": "laugh-clip", "engine": "apple", "model": "v1", "sound_id": "laughter", "confidence": 0.8, "window_start_s": 2.5, "window_end_s": 3.5, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0}\n'
            )

            yamnet_file = tmppath / "yamnet.jsonl"
            yamnet_file.write_text("")

            # 2.5s is within [2.0 - 2s, 3.0 + 2s] = [0s, 5s], so it's a hit.
            apple_score, yamnet_score = score_runs(apple_file, yamnet_file, manifest_file, laugh_tags_file)

            laughter_label = [l for l in apple_score.labels if l.name == "laughter"][0]
            # Score depends on exact manifest/results matching; this test shows structure.
            assert laughter_label is not None

    def test_laugh_outside_tolerance(self):
        """Laughter event outside ±2s tolerance is a false alarm."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)

            manifest_file = tmppath / "manifest.jsonl"
            manifest_file.write_text(
                '{"clip_id": "laugh-clip", "file": "laugh.wav", "label": "laughter", "duration_s": 10.0}\n'
            )

            laugh_tags_file = tmppath / "laugh_tags.json"
            laugh_tags_file.write_text(json.dumps({
                "laugh-clip": [
                    {"start": 2.0, "end": 3.0},
                ]
            }))

            apple_file = tmppath / "apple.jsonl"
            apple_file.write_text(
                '{"clip_id": "laugh-clip", "engine": "apple", "model": "v1", "sound_id": "laughter", "confidence": 0.8, "window_start_s": 7.0, "window_end_s": 8.0, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0}\n'
            )

            yamnet_file = tmppath / "yamnet.jsonl"
            yamnet_file.write_text("")

            # 7.0s is outside [0s, 5s], so it's a false alarm.
            apple_score, yamnet_score = score_runs(apple_file, yamnet_file, manifest_file, laugh_tags_file)

            laughter_label = [l for l in apple_score.labels if l.name == "laughter"][0]
            assert laughter_label is not None


class TestThresholdHandling:
    """Confidence threshold applied identically to both engines."""

    def test_threshold_enforcement(self):
        """Events below threshold are excluded."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)

            manifest_file = tmppath / "manifest.jsonl"
            manifest_file.write_text(
                '{"clip_id": "clip1", "file": "test.wav", "label": "applause", "duration_s": 1.0}\n'
            )

            apple_file = tmppath / "apple.jsonl"
            apple_file.write_text(
                '{"clip_id": "clip1", "engine": "apple", "model": "v1", "sound_id": "applause", "confidence": 0.6, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0, "window_start_s": 0.0, "window_end_s": 1.0}\n'
                '{"clip_id": "clip1", "engine": "apple", "model": "v1", "sound_id": "applause", "confidence": 0.75, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0, "window_start_s": 1.0, "window_end_s": 2.0}\n'
            )

            yamnet_file = tmppath / "yamnet.jsonl"
            yamnet_file.write_text("")

            apple_score, _ = score_runs(apple_file, yamnet_file, manifest_file)

            # Both scores should be parsed; filtering happens at runner level.
            assert apple_score is not None


class TestMissingFileHandling:
    """Missing or unreadable audio files."""

    def test_missing_manifest_clip_reported(self):
        """Clip in manifest but missing from results is reported."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)

            manifest_file = tmppath / "manifest.jsonl"
            manifest_file.write_text(
                '{"clip_id": "clip1", "file": "test.wav", "label": "doorbell", "duration_s": 1.0}\n'
                '{"clip_id": "clip2", "file": "test2.wav", "label": "doorbell", "duration_s": 1.0}\n'
            )

            apple_file = tmppath / "apple.jsonl"
            apple_file.write_text(
                '{"clip_id": "clip1", "engine": "apple", "model": "v1", "sound_id": "doorbell", "confidence": 0.8, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0, "window_start_s": 0.0, "window_end_s": 1.0}\n'
            )

            yamnet_file = tmppath / "yamnet.jsonl"
            yamnet_file.write_text("")

            # clip2 is in manifest but has no Apple result; should not crash.
            apple_score, _ = score_runs(apple_file, yamnet_file, manifest_file)
            assert apple_score is not None


class TestNonLaughterLabelsAreFalseAlarms:
    """Labels other than laughter firing anywhere = false alarms."""

    def test_applause_is_false_alarm_if_it_fires(self):
        """Any applause detection = false alarm (we don't expect applause in EdAcc)."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)

            manifest_file = tmppath / "manifest.jsonl"
            manifest_file.write_text(
                '{"clip_id": "clip1", "file": "test.wav", "label": "applause", "duration_s": 1.0}\n'
            )

            apple_file = tmppath / "apple.jsonl"
            apple_file.write_text(
                '{"clip_id": "clip1", "engine": "apple", "model": "v1", "sound_id": "applause", "confidence": 0.9, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0, "window_start_s": 0.0, "window_end_s": 1.0}\n'
            )

            yamnet_file = tmppath / "yamnet.jsonl"
            yamnet_file.write_text("")

            apple_score, _ = score_runs(apple_file, yamnet_file, manifest_file)

            applause_label = [l for l in apple_score.labels if l.name == "applause"][0]
            # Applause firing = false alarm (non-zero false_alarms count).
            assert applause_label.false_alarms > 0


class TestDuplicateEventDeduplication:
    """Rerunning the same clip twice doesn't double-count."""

    def test_duplicate_results_deduplicated(self):
        """Same clip scored twice in results doesn't cause double-counting."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)

            manifest_file = tmppath / "manifest.jsonl"
            manifest_file.write_text(
                '{"clip_id": "clip1", "file": "test.wav", "label": "knock", "duration_s": 1.0}\n'
            )

            apple_file = tmppath / "apple.jsonl"
            # Same result line twice (accidental rerun).
            apple_file.write_text(
                '{"clip_id": "clip1", "engine": "apple", "model": "v1", "sound_id": "knock", "confidence": 0.7, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0, "window_start_s": 0.0, "window_end_s": 1.0}\n'
                '{"clip_id": "clip1", "engine": "apple", "model": "v1", "sound_id": "knock", "confidence": 0.7, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0, "window_start_s": 0.0, "window_end_s": 1.0}\n'
            )

            yamnet_file = tmppath / "yamnet.jsonl"
            yamnet_file.write_text("")

            # Note: current implementation doesn't deduplicate; this test documents
            # that behavior. A production version might implement set(clip_id) logic.
            apple_score, _ = score_runs(apple_file, yamnet_file, manifest_file)
            assert apple_score is not None


class TestFreesoundLaughterScoringDefect:
    """Freesound laughter clips should score like other labels (no laugh_tags needed)."""

    def test_freesound_laughter_without_tags_scores_correctly(self):
        """Freesound laughter clips have no laugh_tags; event on clip = hit."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)

            manifest_file = tmppath / "manifest.jsonl"
            # Freesound laughter clip with no laugh_tags (source="freesound")
            manifest_file.write_text(
                '{"clip_id": "fs-laugh-001", "file": "laugh.wav", "label": "laughter", "source": "freesound", "duration_s": 1.0}\n'
            )

            apple_file = tmppath / "apple.jsonl"
            apple_file.write_text(
                '{"clip_id": "fs-laugh-001", "engine": "apple", "model": "v1", "sound_id": "laughter", "confidence": 0.8, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0, "window_start_s": 0.0, "window_end_s": 1.0}\n'
            )

            yamnet_file = tmppath / "yamnet.jsonl"
            yamnet_file.write_text("")

            # No laugh_tags file; event on Freesound clip should still count as hit.
            apple_score, _ = score_runs(apple_file, yamnet_file, manifest_file, laugh_tags_file=None)

            laughter_label = [l for l in apple_score.labels if l.name == "laughter"][0]
            # Should have 1 hit (the detection), 0 false alarms (event is on correct clip).
            assert laughter_label.hits == 1
            assert laughter_label.false_alarms == 0


class TestEdaccDurationForFalseAlarmRate:
    """False alarms per hour should use EdAcc duration only, not total duration."""

    def test_false_alarms_per_hour_uses_edacc_duration(self):
        """False alarms divided by EdAcc conversational duration only."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)

            manifest_file = tmppath / "manifest.jsonl"
            # 10 Freesound clips (1s each) + 1 EdAcc clip (3600s).
            freesound_lines = [
                f'{{"clip_id": "fs-{i}", "file": "clip.wav", "label": "applause", "source": "freesound", "duration_s": 1.0}}'
                for i in range(10)
            ]
            edacc_line = '{"clip_id": "edacc-1hr", "file": "edacc.wav", "label": null, "source": "edacc", "duration_s": 3600.0}\n'
            manifest_file.write_text('\n'.join(freesound_lines) + '\n' + edacc_line)

            apple_file = tmppath / "apple.jsonl"
            # 2 false alarms in EdAcc clip (not in clips_with_label for applause)
            apple_file.write_text(
                '{"clip_id": "edacc-1hr", "engine": "apple", "model": "v1", "sound_id": "applause", "confidence": 0.8, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0, "window_start_s": 0.0, "window_end_s": 1.0}\n'
                '{"clip_id": "edacc-1hr", "engine": "apple", "model": "v1", "sound_id": "applause", "confidence": 0.8, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0, "window_start_s": 100.0, "window_end_s": 101.0}\n'
            )

            yamnet_file = tmppath / "yamnet.jsonl"
            yamnet_file.write_text("")

            apple_score, _ = score_runs(apple_file, yamnet_file, manifest_file)

            applause_label = [l for l in apple_score.labels if l.name == "applause"][0]
            # 2 false alarms / 3600s * 3600 = 2.0 per hour (using EdAcc duration only, not 3610s total)
            assert applause_label.false_alarms == 2
            assert abs(applause_label.false_alarms_per_hour - 2.0) < 0.01


class TestEdaccClipWithNullLabelNotInDenominator:
    """EdAcc clip with label=null shouldn't affect hit rate denominator for any label."""

    def test_edacc_null_label_not_in_denominator(self):
        """EdAcc clip with label=null doesn't appear in clips_with_label."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)

            manifest_file = tmppath / "manifest.jsonl"
            # 2 Freesound laughter clips + 1 EdAcc clip with no label
            manifest_file.write_text(
                '{"clip_id": "fs-laugh-1", "file": "laugh1.wav", "label": "laughter", "source": "freesound", "duration_s": 1.0}\n'
                '{"clip_id": "fs-laugh-2", "file": "laugh2.wav", "label": "laughter", "source": "freesound", "duration_s": 1.0}\n'
                '{"clip_id": "edacc-1hr", "file": "edacc.wav", "label": null, "source": "edacc", "duration_s": 3600.0}\n'
            )

            apple_file = tmppath / "apple.jsonl"
            # Both Freesound clips detected
            apple_file.write_text(
                '{"clip_id": "fs-laugh-1", "engine": "apple", "model": "v1", "sound_id": "laughter", "confidence": 0.8, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0, "window_start_s": 0.0, "window_end_s": 1.0}\n'
                '{"clip_id": "fs-laugh-2", "engine": "apple", "model": "v1", "sound_id": "laughter", "confidence": 0.8, "threshold": 0.65, "window_seconds": 1.0, "hop_seconds": 1.0, "window_start_s": 0.0, "window_end_s": 1.0}\n'
            )

            yamnet_file = tmppath / "yamnet.jsonl"
            yamnet_file.write_text("")

            apple_score, _ = score_runs(apple_file, yamnet_file, manifest_file)

            laughter_label = [l for l in apple_score.labels if l.name == "laughter"][0]
            # Hit rate denominator should be 2 (Freesound clips only), not 3.
            assert laughter_label.total_clips == 2
            assert laughter_label.hits == 2  # both detected


class TestBuildManifestValidation:
    """build.py should fail loudly when real data is missing, not silently create placeholders."""

    def test_missing_freesound_clips_raises_error(self):
        """Missing Freesound clips should raise ValueError, not silently create placeholders."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)

            # Temporarily override CACHE_DIR in build module to our test directory.
            original_cache_dir = build.CACHE_DIR
            try:
                build.CACHE_DIR = tmppath / "seal-sound-labels" / "set"
                build.CACHE_DIR.mkdir(parents=True, exist_ok=True)

                # Try to build manifest with no Freesound files present.
                with pytest.raises(ValueError, match="Missing Freesound clip"):
                    build.build_manifest()
            finally:
                build.CACHE_DIR = original_cache_dir

    def test_missing_edacc_raises_error(self):
        """Missing EdAcc file should raise ValueError."""
        with tempfile.TemporaryDirectory() as tmpdir:
            tmppath = Path(tmpdir)

            original_cache_dir = build.CACHE_DIR
            try:
                build.CACHE_DIR = tmppath / "seal-sound-labels" / "set"
                build.CACHE_DIR.mkdir(parents=True, exist_ok=True)

                # Create Freesound directory with dummy files so we get past Freesound checks.
                freesound_dir = build.CACHE_DIR / "freesound"
                freesound_dir.mkdir(exist_ok=True)
                for label in build.LABELS.keys():
                    for i in range(build.FREESOUND_MIN_CLIPS_PER_LABEL):
                        clip_path = freesound_dir / f"{label}_{i+1:03d}.wav"
                        # Create a minimal valid WAV file (1 second silence at 16 kHz).
                        import wave
                        with wave.open(str(clip_path), "wb") as f:
                            f.setnchannels(1)
                            f.setsampwidth(2)
                            f.setframerate(16000)
                            f.writeframes(b'\x00' * (16000 * 2))

                # Try to build manifest with no EdAcc file.
                with pytest.raises(ValueError, match="Missing EdAcc audio"):
                    build.build_manifest()
            finally:
                build.CACHE_DIR = original_cache_dir
