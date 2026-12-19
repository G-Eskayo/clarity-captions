#!/usr/bin/env python3
"""Scoring: hit rate per label (with counts and Wilson confidence intervals) and false alarms per hour."""

import json
import math
from pathlib import Path
from typing import Dict, List, Tuple
from dataclasses import dataclass

from . import labels
from . import threshold


@dataclass
class LabelScore:
    """Score for one Seal label."""
    label: str
    hits: int  # Correct detections (emitted when present)
    misses: int  # Missed detections (not emitted when present)
    false_alarms: int  # Incorrect detections (emitted when not present)
    hit_rate: float  # hits / (hits + misses)
    hit_rate_ci_lower: float  # Wilson CI lower bound (95%)
    hit_rate_ci_upper: float  # Wilson CI upper bound (95%)


@dataclass
class FalseAlarmRate:
    """False alarm rate computed from non-speech audio."""
    total_duration_hours: float
    total_false_alarms: int
    per_hour: float


def wilson_ci(hits: int, total: int, confidence: float = 0.95) -> Tuple[float, float]:
    """Wilson score interval for a binomial proportion.

    Returns (lower, upper) bounds at the given confidence level (default 95%).
    Handles edge cases: 0 hits, all hits, etc.
    """
    if total == 0:
        return (0.0, 0.0)
    p = hits / total
    z = 1.96 if confidence == 0.95 else 2.576  # 95% or 99%
    denom = 1 + z * z / total
    center = (p + z * z / (2 * total)) / denom
    margin = z * math.sqrt(p * (1 - p) / total + z * z / (4 * total * total)) / denom
    return (max(0, center - margin), min(1, center + margin))


def score_label(label: str, hits: int, misses: int, false_alarms: int) -> LabelScore:
    """Compute score for one label: hit rate with CI, counts."""
    total = hits + misses
    if total == 0:
        hit_rate = 0.0
        ci_lower, ci_upper = 0.0, 0.0
    else:
        hit_rate = hits / total
        ci_lower, ci_upper = wilson_ci(hits, total)
    return LabelScore(
        label=label,
        hits=hits,
        misses=misses,
        false_alarms=false_alarms,
        hit_rate=hit_rate,
        hit_rate_ci_lower=ci_lower,
        hit_rate_ci_upper=ci_upper,
    )


def score_false_alarms(detections: List[float], false_alarm_duration_hours: float) -> FalseAlarmRate:
    """Score false alarms from non-speech audio.

    detections: list of detection timestamps (not used for rate; just count them).
    false_alarm_duration_hours: total duration of the false-alarm test set in hours.
    """
    total = len(detections)
    per_hour = total / false_alarm_duration_hours if false_alarm_duration_hours > 0 else 0.0
    return FalseAlarmRate(
        total_duration_hours=false_alarm_duration_hours,
        total_false_alarms=total,
        per_hour=per_hour,
    )


def load_detections(json_path: str) -> List[Tuple[float, str, float]]:
    """Load classifier output: list of (timestamp, class_id_or_name, confidence)."""
    with open(json_path) as f:
        data = json.load(f)
    result = []
    for d in data.get("detections", []):
        ts = d.get("timestamp_s", 0.0)
        cls = d.get("class_id") or d.get("class_name", "unknown")
        conf = d.get("confidence", 0.0)
        result.append((ts, cls, conf))
    return result


def to_dict(score: LabelScore) -> dict:
    """Convert score to dict for JSON serialization."""
    return {
        "label": score.label,
        "hits": score.hits,
        "misses": score.misses,
        "false_alarms": score.false_alarms,
        "hit_rate": round(score.hit_rate, 3),
        "hit_rate_ci": {
            "lower": round(score.hit_rate_ci_lower, 3),
            "upper": round(score.hit_rate_ci_upper, 3),
        },
    }
