#!/usr/bin/env python3
"""Tests for sound_eval: pure-logic cases (#1–4, 10, 13) and integration stubs."""

import unittest
import sys
from pathlib import Path

# Add the engine-eval directory to the path so imports work.
sys.path.insert(0, str(Path(__file__).parent.parent))

from sound_eval import labels, threshold, score, manifest


class TestLabels(unittest.TestCase):
    """Test case 1: Apple→Seal label mapping."""

    def test_apple_to_seal_laughter(self):
        self.assertEqual(labels.apple_to_seal("laughter"), "laughter")

    def test_apple_to_seal_applause(self):
        self.assertEqual(labels.apple_to_seal("applause"), "applause")

    def test_apple_to_seal_doorbell(self):
        self.assertEqual(labels.apple_to_seal("doorbell"), "doorbell")

    def test_apple_to_seal_phone(self):
        self.assertEqual(labels.apple_to_seal("telephone_bell_ringing"), "phone_ringing")

    def test_apple_to_seal_knock(self):
        self.assertEqual(labels.apple_to_seal("knock"), "knock")

    def test_apple_to_seal_unknown(self):
        self.assertIsNone(labels.apple_to_seal("unknown"))

    def test_audioset_to_seal_laughter(self):
        self.assertEqual(labels.audioset_mid_to_seal("/m/01j3sz"), "laughter")

    def test_audioset_to_seal_applause(self):
        self.assertEqual(labels.audioset_mid_to_seal("/m/028ght"), "applause")

    def test_audioset_to_seal_doorbell(self):
        self.assertEqual(labels.audioset_mid_to_seal("/m/03wwcy"), "doorbell")

    def test_audioset_to_seal_phone(self):
        self.assertEqual(labels.audioset_mid_to_seal("/m/07pp8cl"), "phone_ringing")

    def test_audioset_to_seal_knock(self):
        self.assertEqual(labels.audioset_mid_to_seal("/m/07r4wb8"), "knock")

    def test_audioset_to_seal_unknown(self):
        self.assertIsNone(labels.audioset_mid_to_seal("/m/unknown"))

    def test_yamnet_class_to_seal_laughter(self):
        self.assertEqual(labels.yamnet_class_to_seal("Laughter"), "laughter")

    def test_yamnet_class_to_seal_applause(self):
        self.assertEqual(labels.yamnet_class_to_seal("Applause"), "applause")

    def test_yamnet_class_to_seal_clapping(self):
        self.assertEqual(labels.yamnet_class_to_seal("Clapping"), "applause")

    def test_yamnet_class_to_seal_doorbell(self):
        self.assertEqual(labels.yamnet_class_to_seal("Doorbell"), "doorbell")

    def test_yamnet_class_to_seal_phone(self):
        self.assertEqual(labels.yamnet_class_to_seal("Telephone"), "phone_ringing")

    def test_yamnet_class_to_seal_knock(self):
        self.assertEqual(labels.yamnet_class_to_seal("Knock"), "knock")


class TestThreshold(unittest.TestCase):
    """Test case 2: Confidence threshold."""

    def test_passes_threshold_above(self):
        self.assertTrue(threshold.passes_threshold(0.70))

    def test_passes_threshold_equal(self):
        self.assertTrue(threshold.passes_threshold(0.65))

    def test_passes_threshold_below(self):
        self.assertFalse(threshold.passes_threshold(0.60))

    def test_passes_threshold_zero(self):
        self.assertFalse(threshold.passes_threshold(0.0))

    def test_passes_threshold_one(self):
        self.assertTrue(threshold.passes_threshold(1.0))


class TestWilsonCI(unittest.TestCase):
    """Test case 3: Wilson confidence intervals."""

    def test_wilson_ci_zero_hits(self):
        lower, upper = score.wilson_ci(0, 10)
        self.assertAlmostEqual(lower, 0.0, places=2)
        self.assertLess(upper, 0.5)  # Conservative upper bound for 0 successes in 10 trials.

    def test_wilson_ci_all_hits(self):
        lower, upper = score.wilson_ci(10, 10)
        self.assertGreater(lower, 0.5)  # Conservative lower bound for 10 successes in 10 trials.
        self.assertAlmostEqual(upper, 1.0, places=2)

    def test_wilson_ci_half(self):
        lower, upper = score.wilson_ci(5, 10)
        self.assertLess(lower, 0.5)
        self.assertGreater(upper, 0.5)
        self.assertAlmostEqual((lower + upper) / 2, 0.5, places=1)

    def test_wilson_ci_empty(self):
        lower, upper = score.wilson_ci(0, 0)
        self.assertEqual(lower, 0.0)
        self.assertEqual(upper, 0.0)


class TestScoring(unittest.TestCase):
    """Test case 4: Scoring logic."""

    def test_score_label_perfect(self):
        s = score.score_label("laughter", 5, 0, 0)
        self.assertEqual(s.label, "laughter")
        self.assertEqual(s.hits, 5)
        self.assertEqual(s.misses, 0)
        self.assertEqual(s.hit_rate, 1.0)

    def test_score_label_half(self):
        s = score.score_label("applause", 5, 5, 0)
        self.assertEqual(s.label, "applause")
        self.assertEqual(s.hit_rate, 0.5)
        self.assertLess(s.hit_rate_ci_lower, 0.5)
        self.assertGreater(s.hit_rate_ci_upper, 0.5)

    def test_score_label_zero(self):
        s = score.score_label("doorbell", 0, 5, 0)
        self.assertEqual(s.label, "doorbell")
        self.assertEqual(s.hit_rate, 0.0)

    def test_false_alarm_rate(self):
        far = score.score_false_alarms([0.5, 1.0, 2.5], 0.1)  # 3 alarms in 0.1 hours = 30/hour
        self.assertEqual(far.total_false_alarms, 3)
        self.assertEqual(far.total_duration_hours, 0.1)
        self.assertAlmostEqual(far.per_hour, 30.0, places=1)


class TestManifest(unittest.TestCase):
    """Test case 10: Manifest structure."""

    def test_manifest_has_five_labels(self):
        labels_in_manifest = set(c.label for c in manifest.MANIFEST)
        expected = {"laughter", "applause", "doorbell", "phone_ringing", "knock"}
        self.assertEqual(labels_in_manifest, expected)

    def test_manifest_clips_per_label(self):
        counts = {}
        for c in manifest.MANIFEST:
            counts[c.label] = counts.get(c.label, 0) + 1
        for label, count in counts.items():
            self.assertEqual(count, 5, f"Expected 5 {label} clips, got {count}")

    def test_manifest_to_json(self):
        import json
        j = manifest.to_json()
        data = json.loads(j)
        self.assertEqual(len(data), 25)  # 5 labels × 5 clips


class TestManifestCoverage(unittest.TestCase):
    """Test case 13: Manifest covers diverse sources and licenses."""

    def test_manifest_has_sources(self):
        sources = set(c.source for c in manifest.MANIFEST)
        # After correction: only FSD50K is used (no ESC-50 due to CC BY-NC license restriction)
        self.assertIn("fsd50k", sources)
        self.assertEqual(sources, {"fsd50k"})  # All clips should be from FSD50K

    def test_manifest_audioset_overlap_marked(self):
        # At least some clips should be marked as AudioSet overlap.
        overlap_clips = [c for c in manifest.MANIFEST if c.audioset_overlap]
        self.assertGreater(len(overlap_clips), 0)
        # At least some should not overlap (internal recordings).
        non_overlap = [c for c in manifest.MANIFEST if not c.audioset_overlap]
        self.assertGreater(len(non_overlap), 0)

    def test_manifest_licence_consistency(self):
        # All licenses must be either CC BY 4.0 or CC0, not NC-restricted
        allowed_licenses = {"cc-by-4.0", "cc0-1.0"}
        for c in manifest.MANIFEST:
            self.assertIn(c.licence, allowed_licenses, f"{c.name} has invalid license {c.licence}")


if __name__ == "__main__":
    unittest.main()
