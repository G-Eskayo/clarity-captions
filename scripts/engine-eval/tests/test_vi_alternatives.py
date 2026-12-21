"""The #319 alternatives table's paired difference against Apple: it must be the difference's interval, not a gap
between two intervals, and it must refuse engines scored on different sentences."""
import pytest

from zipformer_coreml.vi_alternatives import MODELS, paired_diff_ci


def test_identical_engines_differ_by_exactly_zero():
    a = {f"g{i}": (i % 5, 50) for i in range(40)}
    assert paired_diff_ci(a, dict(a)) == (0.0, 0.0, 0.0)


def test_a_consistent_gain_is_negative_and_its_interval_excludes_zero():
    apple = {f"g{i}": (10 + i % 7, 100) for i in range(60)}
    ours = {g: (e - 3, n) for g, (e, n) in apple.items()}  # 3 fewer errors in every group
    d, lo, hi = paired_diff_ci(ours, apple)
    assert d == pytest.approx(-0.03) and lo == pytest.approx(-0.03) and hi == pytest.approx(-0.03)


def test_pairing_narrows_the_interval_against_independent_noise():
    # Hard and easy sentences shift both engines together; the paired difference ignores that spread.
    apple = {f"g{i}": (i * 2, 100) for i in range(50)}
    ours = {g: (max(e - 1 + (i % 3) - 1, 0), n) for i, (g, (e, n)) in enumerate(apple.items())}
    d, lo, hi = paired_diff_ci(ours, apple)
    assert lo <= d <= hi and hi - lo < 0.01


def test_no_shared_groups_is_refused():
    with pytest.raises(ValueError):
        paired_diff_ci({"a": (1, 2)}, {"b": (1, 2)})


def test_every_model_states_its_licence_and_the_nd_one_is_marked_unshippable():
    assert all(m.licence for m in MODELS)
    assert "not shippable" in next(m for m in MODELS if m.key == "hynt").licence
