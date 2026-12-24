"""The numpy 1-D k-means #428 palettizes with when scikit-learn is missing: it must find the optimum on easy data,
never do worse than evenly spaced quantiles, and survive the awkward inputs real weights have."""
import numpy as np
import pytest

from fastconformer_coreml.kmeans import cluster, lookup_table_and_weight

rng = np.random.default_rng(428)


def _sse(x, lut, labels):
    return float(((np.asarray(x, np.float64).ravel() - lut[labels]) ** 2).sum())


def test_separated_clusters_are_found_exactly():
    centres = np.array([-3.0, -1.0, 0.5, 2.0])
    x = np.concatenate([c + 0.01 * rng.standard_normal(500) for c in centres])
    lut, labels = cluster(x, 4)
    np.testing.assert_allclose(np.sort(lut), centres, atol=0.005)
    assert len(set(labels.tolist())) == 4


def test_labels_point_at_the_nearest_centre():
    x = rng.standard_normal(5000)
    lut, labels = cluster(x, 16)
    nearest = np.abs(x[:, None] - lut[None, :]).argmin(axis=1)
    np.testing.assert_array_equal(lut[labels], lut[nearest])


def test_beats_its_own_quantile_start_and_uniform_bins_on_gaussian_weights():
    x = rng.standard_normal(20000) * 0.05
    lut, labels = cluster(x, 16)
    q = np.quantile(x, (np.arange(16) + 0.5) / 16)
    qlabels = np.abs(x[:, None] - q[None, :]).argmin(axis=1)
    u = np.linspace(x.min(), x.max(), 16)
    ulabels = np.abs(x[:, None] - u[None, :]).argmin(axis=1)
    assert _sse(x, lut, labels) <= _sse(x, q, qlabels) + 1e-12
    assert _sse(x, lut, labels) < _sse(x, u, ulabels)


def test_fewer_distinct_values_than_centres():
    x = np.array([1.0, 1.0, 2.0, 2.0, 2.0])
    lut, labels = cluster(x, 16)
    assert len(lut) == 16
    np.testing.assert_array_equal(lut[labels], x)


def test_one_heavy_value_and_outliers():
    x = np.concatenate([np.zeros(10000), [100.0, -100.0], rng.standard_normal(50)])
    lut, labels = cluster(x, 16)
    assert len(lut) == 16 and np.all(np.isfinite(lut))
    np.testing.assert_allclose(lut[labels][-52:-50], [100.0, -100.0])   # outliers keep their own centres
    assert np.abs(lut[labels][:10000]).max() < 0.01   # Lloyd: a local optimum, as scikit-learn's is


def test_constant_and_empty():
    lut, labels = cluster(np.full(64, 0.25), 4)
    np.testing.assert_array_equal(lut[labels], np.full(64, 0.25))
    with pytest.raises(ValueError):
        cluster(np.array([]), 4)


def test_drop_in_shape_matches_coremltools():
    w = rng.standard_normal((32, 8)).astype(np.float16)
    lut, labels = lookup_table_and_weight(4, w)
    assert lut.shape == (16, 1)
    assert labels.shape == (256,)
    assert labels.max() < 16
    with pytest.raises(NotImplementedError):
        lookup_table_and_weight(4, w, cluster_dim=2)
