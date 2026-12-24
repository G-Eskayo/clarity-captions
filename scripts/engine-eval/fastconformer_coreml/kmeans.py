"""1-D k-means for Core ML palettization without scikit-learn (#428).

coremltools' `palettize_weights(mode="kmeans")` clusters each group of weights with scikit-learn's KMeans (k-means++,
one init, tol 1e-2). The Mac mini's conversion venv has no scikit-learn, and #428 downloads nothing but the model and
FLEURS, so `install()` swaps in this numpy k-means for scalar (cluster_dim 1) palettization when scikit-learn is
missing: the same objective (squared error), weighted by how often each distinct value occurs, initialised at evenly
spaced quantiles, Lloyd steps to convergence. In one dimension the clusters are intervals, so each step is a sort and
a search. O(n log n + k·iterations) per group.
"""
from __future__ import annotations

import numpy as np


def cluster(values: np.ndarray, k: int, iterations: int = 100) -> tuple[np.ndarray, np.ndarray]:
    """(centroids (k,), label per value) minimising squared error. Fewer distinct values than k: each is its own centre
    and the unused centres repeat the last one (the table has to be k long)."""
    x = np.asarray(values, np.float64).ravel()
    if x.size == 0:
        raise ValueError("no values to cluster")
    uniq, inverse, counts = np.unique(x, return_inverse=True, return_counts=True)
    if len(uniq) <= k:
        lut = np.concatenate([uniq, np.full(k - len(uniq), uniq[-1])])
        return lut, inverse.ravel()
    cum = np.cumsum(counts)
    total = cum[-1]
    # Evenly spaced weighted quantiles: one centre per 1/k of the weights.
    targets = (np.arange(k) + 0.5) * total / k
    centres = uniq[np.searchsorted(cum, targets)].astype(np.float64)
    centres = np.unique(centres)
    while len(centres) < k:   # duplicates from heavy values: split the widest gap
        gaps = np.diff(np.concatenate([[uniq[0]], centres, [uniq[-1]]]))
        i = int(np.argmax(gaps))
        lo = uniq[0] if i == 0 else centres[i - 1]
        hi = uniq[-1] if i == len(centres) else centres[i]
        centres = np.unique(np.append(centres, (lo + hi) / 2))
    for _ in range(iterations):
        edges = (centres[1:] + centres[:-1]) / 2
        labels = np.searchsorted(edges, uniq)
        w = np.bincount(labels, weights=counts, minlength=k)
        s = np.bincount(labels, weights=counts * uniq, minlength=k)
        new = np.where(w > 0, s / np.maximum(w, 1e-300), centres)
        if np.allclose(new, centres, rtol=0, atol=1e-12 * max(1.0, float(np.abs(uniq).max()))):
            centres = new
            break
        centres = np.sort(new)
    edges = (centres[1:] + centres[:-1]) / 2
    return centres, np.searchsorted(edges, uniq)[inverse.ravel()]


def lookup_table_and_weight(nbits, weight, force_kmeans1d=False, cluster_dim: int = 1, vector_axis=None):
    """Drop-in for coremltools' `_get_kmeans_lookup_table_and_weight`, scalar palettization only."""
    if cluster_dim != 1:
        raise NotImplementedError("vector palettization needs scikit-learn")
    lut_len = 1 << nbits
    flat = np.asarray(weight).reshape(-1)
    lut, labels = cluster(flat, lut_len)
    return lut.reshape(lut_len, 1), labels


def install() -> bool:
    """Use this k-means in coremltools' palettization pass if scikit-learn isn't importable. True if it swapped."""
    try:
        import sklearn  # noqa: F401
        return False
    except ImportError:
        from coremltools.optimize.coreml import _quantization_passes as qp
        qp._get_kmeans_lookup_table_and_weight = lookup_table_and_weight
        return True
