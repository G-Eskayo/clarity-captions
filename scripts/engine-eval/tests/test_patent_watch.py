"""Guard against low-rank binary factorization method markers in model code.

ADR 0032: No low-rank binary quantization without freedom-to-operate review.
Samsung patent filings (WO2026230914A1, KR20260160163A) claim low-rank binary
factorization for model compression. This test scans for markers of the method
in scripts/engine-eval/ to prevent accidental shipping in Seal Speak.
"""

import os
import re
from pathlib import Path


def scan_for_littlebit_markers(root_dir, exclude_dirs=None):
    """
    Scan files in root_dir for low-rank binary factorization markers.

    Returns a list of (filepath, line_number, marker) tuples for matches found.

    Markers:
    - Method name: LittleBit, DBF, binarized low-rank, low_rank_binary, binary_svid (case-insensitive)
    - Binarization + scales pattern: sign_binar* + row_scale + column_scale (all three required, anywhere in file)

    Skips unreadable/binary files and directories silently.

    Args:
        root_dir: Directory root to scan
        exclude_dirs: Set of directory names to skip (e.g. {'tests', '__pycache__'})
    """
    if exclude_dirs is None:
        exclude_dirs = set()

    matches = []
    # Word boundary: ^ \b $ or non-word-char. Excludes _ and CamelCase continuations.
    # Use negative lookahead to allow _ and alphanumeric after the name.
    method_names = re.compile(
        r'\b(littlebit|dbf|low_rank_binary|binary_svid|dual_svid)(?![a-zA-Z0-9_])',
        re.IGNORECASE
    )
    # For binarized low-rank variants: space-separated, hyphen-separated, or underscore-separated
    binarized_low_rank = re.compile(
        r'binarized[\s_-]+low[\s_-]rank',
        re.IGNORECASE
    )
    binarization_token = re.compile(r'sign_binar', re.IGNORECASE)
    row_scale_token = re.compile(r'row_scale', re.IGNORECASE)
    column_scale_token = re.compile(r'column_scale', re.IGNORECASE)

    root = Path(root_dir)

    for filepath in root.rglob('*'):
        if filepath.is_dir():
            continue

        # Skip excluded directories: check relative path, not absolute
        try:
            rel_path = filepath.relative_to(root)
            if any(exc_dir in rel_path.parts for exc_dir in exclude_dirs):
                continue
        except ValueError:
            # filepath is not relative to root (shouldn't happen with rglob, but be safe)
            continue

        # Skip common binary/non-text extensions
        if filepath.suffix in {'.so', '.pyc', '.bin', '.pkl', '.pt', '.onnx', '.pth', '.pb', '.tflite'}:
            continue

        try:
            with open(filepath, 'r', encoding='utf-8') as f:
                file_content = f.read()

            for line_num, line in enumerate(file_content.split('\n'), start=1):
                # Check for method name alone (highest priority flag)
                if method_names.search(line) or binarized_low_rank.search(line):
                    matches.append((str(rel_path), line_num, 'method_name'))

            # Check for binarization + both scale tokens anywhere in the file (all three required)
            if (binarization_token.search(file_content) and
                row_scale_token.search(file_content) and
                column_scale_token.search(file_content)):
                # Find first occurrence of each token for reporting
                for line_num, line in enumerate(file_content.split('\n'), start=1):
                    if (binarization_token.search(line) or
                        row_scale_token.search(line) or
                        column_scale_token.search(line)):
                        matches.append((str(rel_path), line_num, 'binarization_with_scales'))
                        break  # Report only first line where any token appears

        except (UnicodeDecodeError, PermissionError, IsADirectoryError):
            # Skip unreadable files silently
            pass

    return matches


def test_detector_flags_sign_binarization_with_row_and_column_scale(tmp_path):
    """Detector must flag a file with binarization + row_scale + column_scale."""
    test_file = tmp_path / "test_model.py"
    test_file.write_text(
        "# Model compression\n"
        "weights = apply_sign_binarization(weights)\n"
        "weights = apply_row_scale(weights)\n"
        "weights = apply_column_scale(weights)\n"
    )
    matches = scan_for_littlebit_markers(tmp_path)
    assert len(matches) > 0, "Detector should flag sign_binarization + row_scale + column_scale"
    assert any(m[2] == 'binarization_with_scales' for m in matches)


def test_detector_flags_the_method_name_alone(tmp_path):
    """Detector must flag 'LittleBit' even without scale/binarization markers."""
    test_file = tmp_path / "test_model.py"
    test_file.write_text(
        "# This model uses LittleBit compression\n"
        "# See Samsung patent WO2026230914A1\n"
    )
    matches = scan_for_littlebit_markers(tmp_path)
    assert len(matches) > 0, "Detector should flag 'LittleBit' by name alone"
    assert any(m[2] == 'method_name' for m in matches)


def test_detector_ignores_unrelated_scale_usage(tmp_path):
    """Detector must not flag a file with only one scale token or binarization alone."""
    test_file = tmp_path / "test_model.py"
    test_file.write_text(
        "# Plain quantization with palettization\n"
        "weights = apply_row_scale(weights)\n"
        "# Not low-rank binary factorization\n"
    )
    matches = scan_for_littlebit_markers(tmp_path)
    assert len(matches) == 0, "Should not flag partial patterns (single scale token without binarization+others)"


def test_detector_is_case_insensitive(tmp_path):
    """Detector must catch case variants of method names and tokens."""
    test_file = tmp_path / "test_model.py"
    test_file.write_text(
        "# This uses LITTLEBIT\n"
        "# Or maybe DBF\n"
        "# Or BINARIZED LOW-RANK compression\n"
    )
    matches = scan_for_littlebit_markers(tmp_path)
    assert len(matches) > 0, "Detector should be case-insensitive"


def test_detector_catches_method_names_with_underscore_continuation(tmp_path):
    """Detector must flag method names followed by _ (littlebit_quant, dbf_factorize, etc.)."""
    test_file = tmp_path / "test_quant.py"
    test_file.write_text(
        "def littlebit_quant(weights):\n"
        "    return compress(weights)\n"
        "def dbf_factorize(w):\n"
        "    return decompose(w)\n"
        "def binary_svid_init(shape):\n"
        "    return zeros(shape)\n"
    )
    matches = scan_for_littlebit_markers(tmp_path)
    assert len(matches) > 0, "Detector must flag littlebit_quant, dbf_factorize, binary_svid_init"
    # Should find at least the method definitions
    assert any(m[2] == 'method_name' for m in matches), "Should flag underscore continuations as method_name"


def test_detector_catches_method_names_with_camelcase_continuation(tmp_path):
    """Detector must flag method names followed by CamelCase (LittleBitLinear, DBFLayer, etc.)."""
    test_file = tmp_path / "test_layer.py"
    test_file.write_text(
        "class LittleBitLinear(Layer):\n"
        "    pass\n"
        "class DBFLayer(Module):\n"
        "    pass\n"
        "class BinarizedLowRankFactorization:\n"
        "    pass\n"
    )
    matches = scan_for_littlebit_markers(tmp_path)
    assert len(matches) > 0, "Detector must flag LittleBitLinear, DBFLayer, BinarizedLowRankFactorization"
    assert any(m[2] == 'method_name' for m in matches), "Should flag CamelCase continuations as method_name"


def test_detector_catches_binarized_low_rank_with_underscores(tmp_path):
    """Detector must flag 'binarized_low_rank' variants with underscores."""
    test_file = tmp_path / "test_quant.py"
    test_file.write_text(
        "# Using binarized_low_rank compression\n"
        "weights = apply_binarized_low_rank(w)\n"
    )
    matches = scan_for_littlebit_markers(tmp_path)
    assert len(matches) > 0, "Detector must flag binarized_low_rank with underscores"
    assert any(m[2] == 'method_name' for m in matches)


def test_detector_skips_unreadable_or_binary_files_without_crashing(tmp_path):
    """Detector must handle binary/unreadable files gracefully."""
    # Write a file with invalid UTF-8 (not a skipped extension, so it will attempt to read)
    # This tests the UnicodeDecodeError path in the scanner
    invalid_utf8_file = tmp_path / "corrupted.txt"
    invalid_utf8_file.write_bytes(b'\xff\xfe\x80')  # Invalid UTF-8 sequence

    # Write a readable file without markers
    text_file = tmp_path / "config.py"
    text_file.write_text("# Just config, no method here\n")

    # Should not crash and should skip the unreadable file
    matches = scan_for_littlebit_markers(tmp_path)
    assert len(matches) == 0, "Should skip unreadable files and find no markers in valid text"


def test_detector_handles_an_empty_directory(tmp_path):
    """Detector must handle an empty directory without error."""
    empty_dir = tmp_path / "empty"
    empty_dir.mkdir()

    matches = scan_for_littlebit_markers(empty_dir)
    assert matches == [], "Empty directory should return no matches"


def test_detector_respects_exclude_dirs_in_subdirectories(tmp_path):
    """Detector must exclude directories by relative path, not absolute path."""
    # Create a file with a marker in the main directory (should be found)
    main_file = tmp_path / "main_code.py"
    main_file.write_text("# Using LittleBit compression\n")

    # Create a 'tests' subdirectory with a file containing a marker (should be excluded)
    tests_dir = tmp_path / "tests"
    tests_dir.mkdir()
    test_file = tests_dir / "test_littlebit.py"
    test_file.write_text("# LittleBit test\n")

    # Scan without exclusion: should find both
    matches_no_exclude = scan_for_littlebit_markers(tmp_path, exclude_dirs=set())
    assert len(matches_no_exclude) == 2, "Without exclusion, should find markers in both main and tests/"

    # Scan with exclusion: should find only main_code.py
    matches_with_exclude = scan_for_littlebit_markers(tmp_path, exclude_dirs={'tests'})
    assert len(matches_with_exclude) == 1, "With exclude_dirs={'tests'}, should skip tests/ subdirectory"
    assert all('tests' not in m[0] for m in matches_with_exclude), "No matches should be in tests/ directory"


def test_scripts_engine_eval_has_no_littlebit_markers():
    """Guard test: scripts/engine-eval/ must have no LittleBit markers today."""
    engine_eval_root = Path(__file__).parent.parent
    # Exclude tests directory to avoid scanning the test file itself
    matches = scan_for_littlebit_markers(engine_eval_root, exclude_dirs={'tests'})

    # Report any matches for visibility
    if matches:
        message = "Found LittleBit/DBF markers in scripts/engine-eval/ (excluding tests/):\n"
        for filepath, line_num, marker_type in matches:
            message += f"  {filepath}:{line_num} ({marker_type})\n"
        message += "\nADR 0032: No low-rank binary factorization without freedom-to-operate review."
        assert False, message

    # Passes if no matches found
    assert len(matches) == 0
