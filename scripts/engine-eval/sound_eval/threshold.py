#!/usr/bin/env python3
"""Shared confidence threshold logic for sound classification.

Both Apple and YAMNet use the same threshold (0.65) to decide whether to emit a sound label.
This module makes the decision deterministic and testable.
"""

# Confidence threshold: sounds below this are suppressed (from ADR 0016).
CONFIDENCE_THRESHOLD = 0.65


def passes_threshold(confidence: float) -> bool:
    """True if the confidence meets or exceeds the threshold."""
    return confidence >= CONFIDENCE_THRESHOLD
