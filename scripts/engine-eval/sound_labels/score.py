#!/usr/bin/env python3
"""Score sound-label classification results: hits, false alarms, 95% CIs, recommendation rule.

Reads classification JSONL from both engines, scores per-label performance,
generates markdown report + JSON output.
"""
from __future__ import annotations

import json
import math
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path
from typing import Optional
from datetime import datetime
import statistics


LAUGH_TOLERANCE_S = 2.0  # ±2s window for laughter-in-speech hits


@dataclass(frozen=True)
class Label:
    """Per-label performance metrics."""
    name: str
    source: str  # "apple" or "yamnet"
    model: str
    total_clips: int
    hits: int  # correct detections
    false_alarms: int
    false_alarms_per_hour: float
    confidence_min: float
    confidence_mean: float
    confidence_max: float
    ci_lower: float  # 95% CI for hit rate
    ci_upper: float  # 95% CI for hit rate


@dataclass(frozen=True)
class ScoringResult:
    """Complete scoring result for one engine."""
    engine: str
    model: str
    labels: list[Label]
    total_clips_scored: int
    errors: int


def wilson_ci(hits: int, trials: int, confidence: float = 0.95) -> tuple[float, float]:
    """95% Wilson score confidence interval for hit rate."""
    if trials == 0:
        return (0.0, 0.0)

    z = {0.95: 1.96, 0.90: 1.645}.get(confidence, 1.96)
    p = hits / trials

    denom = 1 + z*z / trials
    center = (p + z*z / (2*trials)) / denom
    margin = z * math.sqrt(p * (1-p) / trials + z*z / (4*trials*trials)) / denom

    lower = max(0.0, center - margin)
    upper = min(1.0, center + margin)
    return (lower, upper)


def score_runs(apple_results: Path, yamnet_results: Path, manifest: Path,
               laugh_tags_file: Optional[Path] = None) -> tuple[ScoringResult, ScoringResult]:
    """Score both engines' results and return performance metrics."""

    # Load manifest to know what we expect.
    manifest_clips: dict[str, dict] = {}
    laugh_tags_from_manifest: dict[str, list[dict]] = defaultdict(list)
    total_duration_s = 0.0
    edacc_duration_s = 0.0  # Only EdAcc conversational duration for false-alarm rate

    if manifest.exists():
        try:
            with open(manifest) as f:
                for line in f:
                    if line.strip():
                        clip_data = json.loads(line)
                        clip_id = clip_data.get("clip_id")
                        if clip_id:
                            manifest_clips[clip_id] = clip_data
                            total_duration_s += clip_data.get("duration_s", 0)
                            # Only count EdAcc clips for false-alarm rate denominator
                            if clip_data.get("source") == "edacc":
                                edacc_duration_s += clip_data.get("duration_s", 0)
                            # Extract laugh tags from manifest if present.
                            if "laugh_tags" in clip_data and clip_data["laugh_tags"]:
                                laugh_tags_from_manifest[clip_id] = clip_data["laugh_tags"]
        except json.JSONDecodeError as e:
            print(f"WARNING: manifest JSON error: {e}")

    # Load laugh tags from external file if provided (overrides manifest).
    laugh_tags: dict[str, list[dict]] = dict(laugh_tags_from_manifest)
    if laugh_tags_file and laugh_tags_file.exists():
        try:
            with open(laugh_tags_file) as f:
                laugh_tags = json.load(f)
        except (json.JSONDecodeError, IOError) as e:
            print(f"WARNING: laugh tags file error: {e}")

    # Parse and organize results by engine.
    apple_events: list[dict] = []
    yamnet_events: list[dict] = []

    if apple_results.exists():
        try:
            with open(apple_results) as f:
                for line in f:
                    if line.strip():
                        try:
                            apple_events.append(json.loads(line))
                        except json.JSONDecodeError as e:
                            print(f"WARNING: malformed Apple result line: {e}")
        except IOError as e:
            print(f"WARNING: failed to read Apple results: {e}")

    if yamnet_results.exists():
        try:
            with open(yamnet_results) as f:
                for line in f:
                    if line.strip():
                        try:
                            yamnet_events.append(json.loads(line))
                        except json.JSONDecodeError as e:
                            print(f"WARNING: malformed YAMNet result line: {e}")
        except IOError as e:
            print(f"WARNING: failed to read YAMNet results: {e}")

    # Group by label and engine.
    # For each label, check if we got any hits, and count false alarms.
    def score_engine(events: list[dict], engine_name: str) -> ScoringResult:
        """Score one engine's results."""
        by_label: dict[str, list[dict]] = defaultdict(list)

        for event in events:
            label = event.get("sound_id", "unknown")
            by_label[label].append(event)

        labels: list[Label] = []
        errors = 0

        for label_name in ["laughter", "applause", "doorbell", "phone_ringing", "knock"]:
            events_for_label = by_label.get(label_name, [])

            # Count clips labeled with this label in the manifest (per-label denominator).
            clips_with_label = {cid for cid, c in manifest_clips.items() if c.get("label") == label_name}
            total_clips_for_label = len(clips_with_label)

            # Count correct detections (true positives): events on clips with this label.
            correct_detections_per_clip: dict[str, bool] = {}
            for clip_id in clips_with_label:
                correct_detections_per_clip[clip_id] = False

            # For laughter, use the ±2s tolerance rule ONLY for EdAcc clips with laugh tags.
            # For other labels, or Freesound laughter clips, any event on a clip with that label is correct.
            false_alarms = 0
            if label_name == "laughter":
                # Check each event against laugh tags and source.
                for event in events_for_label:
                    clip_id = event["clip_id"]
                    clip_data = manifest_clips.get(clip_id, {})
                    tags = laugh_tags.get(clip_id, [])
                    is_correct = False

                    if clip_id in clips_with_label:
                        # EdAcc clips with laugh tags: use ±2s tolerance rule.
                        if clip_data.get("source") == "edacc" and tags:
                            # This clip should have laughter; check the event timing.
                            event_start = event.get("window_start_s", 0)
                            for tag in tags:
                                tag_start = tag.get("start", 0)
                                tag_end = tag.get("end", 0)
                                # Hit if event falls within [tag_start - 2s, tag_end + 2s]
                                if tag_start - LAUGH_TOLERANCE_S <= event_start <= tag_end + LAUGH_TOLERANCE_S:
                                    is_correct = True
                                    correct_detections_per_clip[clip_id] = True
                                    break
                        else:
                            # Freesound laughter clips: any event on the clip is a hit.
                            is_correct = True
                            correct_detections_per_clip[clip_id] = True

                    if not is_correct:
                        false_alarms += 1
            else:
                # Non-laughter labels: event on correct clip = true positive.
                for event in events_for_label:
                    clip_id = event["clip_id"]
                    if clip_id in clips_with_label:
                        correct_detections_per_clip[clip_id] = True
                    else:
                        # Event on wrong clip = false alarm.
                        false_alarms += 1

            # Count true positives (at least one correct event per clip).
            hits = sum(1 for detected in correct_detections_per_clip.values() if detected)

            # False alarms per hour of EdAcc conversational audio only.
            edacc_denom = edacc_duration_s if edacc_duration_s > 0 else 3600.0  # default to 1 hour
            false_alarms_per_hour = (false_alarms / edacc_denom) * 3600 if edacc_denom > 0 else 0.0

            # Confidence stats.
            confidences = [e.get("confidence", 0) for e in events_for_label]
            conf_min = min(confidences) if confidences else 0.0
            conf_mean = statistics.mean(confidences) if confidences else 0.0
            conf_max = max(confidences) if confidences else 0.0

            # 95% CI for hit rate (using per-label denominator).
            ci_lower, ci_upper = wilson_ci(hits, total_clips_for_label) if total_clips_for_label > 0 else (0.0, 0.0)

            labels.append(Label(
                name=label_name,
                source=engine_name,
                model=events_for_label[0].get("model", "unknown") if events_for_label else "unknown",
                total_clips=total_clips_for_label,
                hits=hits,
                false_alarms=false_alarms,
                false_alarms_per_hour=false_alarms_per_hour,
                confidence_min=conf_min,
                confidence_mean=conf_mean,
                confidence_max=conf_max,
                ci_lower=ci_lower,
                ci_upper=ci_upper,
            ))

        # Get model from first label's events, or use unknown.
        model_name = "unknown"
        for event_list in by_label.values():
            if event_list:
                model_name = event_list[0].get("model", "unknown")
                break

        return ScoringResult(
            engine=engine_name,
            model=model_name,
            labels=labels,
            total_clips_scored=len(manifest_clips),
            errors=errors,
        )

    apple_score = score_engine(apple_events, "apple")
    yamnet_score = score_engine(yamnet_events, "yamnet")

    return (apple_score, yamnet_score)


def generate_report(apple_score: ScoringResult, yamnet_score: ScoringResult) -> str:
    """Generate markdown report comparing engines."""
    lines = [
        "# Sound labels: Apple vs YAMNet",
        f"\n**Date:** {datetime.now().isoformat()}",
        "\n## Results\n",
        "| Label | Apple hits | Apple false alarms/h | YAMNet hits | YAMNet false alarms/h | Winner |",
        "|---|---|---|---|---|---|",
    ]

    # Compare each label.
    for apple_label, yamnet_label in zip(apple_score.labels, yamnet_score.labels):
        apple_rate = apple_label.hits / max(1, apple_label.total_clips)
        yamnet_rate = yamnet_label.hits / max(1, yamnet_label.total_clips)

        winner = "—"
        if apple_rate > yamnet_rate + 0.05:  # Apple wins if >5 points ahead
            winner = "Apple"
        elif yamnet_rate > apple_rate + 0.05:
            winner = "YAMNet"

        lines.append(
            f"| {apple_label.name} | {apple_label.hits}/{apple_label.total_clips} ({apple_rate:.1%}) | "
            f"{apple_label.false_alarms_per_hour:.2f} | {yamnet_label.hits}/{yamnet_label.total_clips} ({yamnet_rate:.1%}) | "
            f"{yamnet_label.false_alarms_per_hour:.2f} | {winner} |"
        )

    lines.extend([
        "\n## Recommendation\n",
        "**[To be determined once evaluation completes with real clip sets and EdAcc audio.]**",
    ])

    return "\n".join(lines)


def main() -> int:
    import argparse
    p = argparse.ArgumentParser(prog="score", description="Score sound-label results")
    p.add_argument("--apple-results", type=Path, help="Apple runner JSONL output")
    p.add_argument("--yamnet-results", type=Path, help="YAMNet runner JSONL output")
    p.add_argument("--manifest", type=Path, required=True, help="manifest.jsonl")
    p.add_argument("--laugh-tags", type=Path, help="JSON file with laugh tag timings")
    p.add_argument("--out", type=Path, required=True, help="output markdown report")
    p.add_argument("--json-out", type=Path, help="output JSON metrics")

    args = p.parse_args()

    try:
        apple_score, yamnet_score = score_runs(
            args.apple_results or Path("/dev/null"),
            args.yamnet_results or Path("/dev/null"),
            args.manifest,
            args.laugh_tags,
        )

        # Write markdown report.
        report = generate_report(apple_score, yamnet_score)
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(report)
        print(f"Report: {args.out}")

        # Write JSON output if requested.
        if args.json_out:
            json_data = {
                "apple": {
                    "engine": apple_score.engine,
                    "model": apple_score.model,
                    "labels": [{"name": l.name, "hits": l.hits, "false_alarms_per_hour": l.false_alarms_per_hour}
                              for l in apple_score.labels],
                },
                "yamnet": {
                    "engine": yamnet_score.engine,
                    "model": yamnet_score.model,
                    "labels": [{"name": l.name, "hits": l.hits, "false_alarms_per_hour": l.false_alarms_per_hour}
                              for l in yamnet_score.labels],
                }
            }
            args.json_out.parent.mkdir(parents=True, exist_ok=True)
            args.json_out.write_text(json.dumps(json_data, indent=2))
            print(f"JSON output: {args.json_out}")

        return 0
    except Exception as e:
        print(f"ERROR: {e}")
        import traceback
        traceback.print_exc()
        return 1


if __name__ == "__main__":
    import sys
    sys.exit(main())
