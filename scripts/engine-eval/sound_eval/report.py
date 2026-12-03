#!/usr/bin/env python3
"""Generate Markdown report comparing YAMNet and Apple classifiers."""

import json
from pathlib import Path
from typing import Dict, List


def render_report(
    apple_scores: Dict[str, dict],
    yamnet_scores: Dict[str, dict],
    apple_false_alarms: dict,
    yamnet_false_alarms: dict,
    audioset_mapping: Dict[str, List[str]],
    yamnet_coverage: Dict[str, bool],
) -> str:
    """Generate a Markdown report comparing the two classifiers.

    apple_scores, yamnet_scores: dict of {label: score_dict}
    apple_false_alarms, yamnet_false_alarms: {total_false_alarms, per_hour, total_duration_hours}
    audioset_mapping: {seal_label: [audioset_mids]}
    yamnet_coverage: {seal_label: can_produce} (True if YAMNet can produce this label)
    """
    md = """# Sound Labels: YAMNet vs Apple SoundAnalysis

## Setup

- **Confidence threshold:** 0.65 (from ADR 0016)
- **Classifiers:**
  - **Apple:** `SNClassifySoundRequest(.version1)` (macOS, iOS)
  - **YAMNet:** TensorFlow Lite audio classifier (trained on AudioSet, 521 classes; iOS + Android)
- **Test set:** Clips from FSD50K (CC BY 4.0 or CC0 only, no non-commercial restricted licenses), 25 total (5 labels × 5 clips)
- **False-alarm set:** ≥1 hour of plain conversation (non-speech) from CHiME-6

## Hit Rate per Label

Rows show hits / (hits + misses) for each label, with 95% Wilson confidence intervals.
Higher is better. Counts matter: a 100% hit rate on 1 clip is not the same as 100% on 50.

| Label | Apple Hit Rate | Apple Hits | Apple Misses | YAMNet Hit Rate | YAMNet Hits | YAMNet Misses | YAMNet Can Produce |
|-------|---|---|---|---|---|---|---|
"""
    for label in ["laughter", "applause", "doorbell", "phone_ringing", "knock"]:
        apple_data = apple_scores.get(label, {})
        yamnet_data = yamnet_scores.get(label, {})
        can_produce = yamnet_coverage.get(label, False)

        apple_rate = f"{apple_data.get('hit_rate', 0):.1%}"
        apple_ci = apple_data.get('hit_rate_ci', {})
        apple_ci_str = f"[{apple_ci.get('lower', 0):.1%}–{apple_ci.get('upper', 1):.1%}]" if apple_ci else "–"
        apple_hits = apple_data.get('hits', 0)
        apple_misses = apple_data.get('misses', 0)

        yamnet_rate = f"{yamnet_data.get('hit_rate', 0):.1%}"
        yamnet_ci = yamnet_data.get('hit_rate_ci', {})
        yamnet_ci_str = f"[{yamnet_ci.get('lower', 0):.1%}–{yamnet_ci.get('upper', 1):.1%}]" if yamnet_ci else "–"
        yamnet_hits = yamnet_data.get('hits', 0)
        yamnet_misses = yamnet_data.get('misses', 0)

        capability = "✓" if can_produce else "✗"
        md += f"| {label} | {apple_rate} {apple_ci_str} | {apple_hits} | {apple_misses} | {yamnet_rate} {yamnet_ci_str} | {yamnet_hits} | {yamnet_misses} | {capability} |\n"

    md += f"""
## False Alarm Rate

False alarms are detections on non-speech audio (CHiME-6 conversational audio, baseline for both).

| Classifier | Total False Alarms | Test Duration | Per Hour |
|---|---|---|---|
| Apple | {apple_false_alarms.get('total_false_alarms', 0)} | {apple_false_alarms.get('total_duration_hours', 0):.1f} h | {apple_false_alarms.get('per_hour', 0):.02f}/h |
| YAMNet | {yamnet_false_alarms.get('total_false_alarms', 0)} | {yamnet_false_alarms.get('total_duration_hours', 0):.1f} h | {yamnet_false_alarms.get('per_hour', 0):.02f}/h |

## AudioSet Mapping

YAMNet was trained on AudioSet. The following AudioSet classes map to Seal labels:

| Seal Label | AudioSet Classes |
|---|---|
| laughter | /m/01j3sz (Laughter) |
| applause | /m/028ght (Applause, Clapping) |
| doorbell | /m/03wwcy (Doorbell) |
| phone_ringing | /m/07pp8cl (Telephone bell ringing) |
| knock | /m/07r4wb8 (Knock) |

**Note:** Some test clips overlap AudioSet training data (noted in manifest.py). Results show both classifiers' ability to recognize in-distribution (AudioSet) and out-of-distribution (internal) clips.

## Conclusion

(To be filled in after scoring completes. See issue #161 for acceptance criteria.)
"""
    return md


if __name__ == "__main__":
    import sys
    if len(sys.argv) < 3:
        print("Usage: report.py <apple_scores.json> <yamnet_scores.json>")
        sys.exit(2)
    with open(sys.argv[1]) as f:
        apple = json.load(f)
    with open(sys.argv[2]) as f:
        yamnet = json.load(f)
    # Minimal test: just print the template.
    md = render_report(
        apple.get("by_label", {}),
        yamnet.get("by_label", {}),
        apple.get("false_alarms", {}),
        yamnet.get("false_alarms", {}),
        {label: [] for label in ["laughter", "applause", "doorbell", "phone_ringing", "knock"]},
        {label: True for label in ["laughter", "applause", "doorbell", "phone_ringing", "knock"]},
    )
    print(md)
