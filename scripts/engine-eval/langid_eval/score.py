"""Language identification accuracy scoring: hits, misses, and bootstrap confidence intervals.

Reuses the bootstrap_ci shape from wer.py, generalized from error/word counts to hit/miss counts.
A "miss" is a clip whose predicted language doesn't match the reference language.
"""
from __future__ import annotations

import math
import random
from dataclasses import dataclass
from typing import Iterable, Mapping


@dataclass(frozen=True)
class Accuracy:
    """Hit/miss counts for a language ID evaluation."""
    hits: int
    misses: int

    @property
    def total(self) -> int:
        return self.hits + self.misses

    @property
    def rate(self) -> float:
        """Accuracy as a fraction [0, 1]; NaN if no data."""
        return self.hits / self.total if self.total else math.nan


def pool_accuracy(groups: Iterable[Accuracy]) -> float:
    """Pooled accuracy over all groups: sum of hits / sum of total."""
    total_hits = total_count = 0
    for acc in groups:
        total_hits += acc.hits
        total_count += acc.total
    return total_hits / total_count if total_count else math.nan


def bootstrap_ci(groups: Mapping[str, Accuracy], n_boot: int = 1000, seed: int = 145,
                 alpha: float = 0.05) -> tuple[float, float]:
    """95% percentile CI of pooled accuracy, resampling groups (languages) with replacement.

    groups: language -> Accuracy counts. O(n_boot * languages).
    Returns: (lower_bound, upper_bound), both in [0, 1]; (NaN, NaN) if no data.
    """
    items = list(groups.values())
    if not items:
        return math.nan, math.nan
    rng = random.Random(seed)
    k = len(items)
    stats = []
    for _ in range(n_boot):
        total_hits = total_count = 0
        for _ in range(k):
            acc = items[rng.randrange(k)]
            total_hits += acc.hits
            total_count += acc.total
        if total_count:
            stats.append(total_hits / total_count)
    if not stats:
        return math.nan, math.nan
    stats.sort()
    lo = stats[int(math.floor((alpha / 2) * (len(stats) - 1)))]
    hi = stats[int(math.ceil((1 - alpha / 2) * (len(stats) - 1)))]
    return lo, hi
