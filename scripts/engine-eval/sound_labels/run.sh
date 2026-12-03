#!/bin/bash
# Sound-labels evaluation: build clip set, run engines, score results.
# Orchestrates the full pipeline per #259 / ADR 0026.
set -e -o pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
SCRIPT_DIR="$REPO_ROOT/scripts/engine-eval/sound_labels"
CACHE_DIR="$HOME/Library/Caches/seal-sound-labels/set"
RESULTS_DIR="$REPO_ROOT/docs/perf"
LAUGH_TAGS_FILE="$CACHE_DIR/laugh_tags.json"

# Cleanup function to remove cached audio on exit (whether success or failure).
# Also clean up temporary test log.
SWIFT_TEST_LOG=$(mktemp)
cleanup_cache() {
    echo ""
    echo "Cleaning up cached audio and temp files..."
    rm -rf "$CACHE_DIR/freesound" "$CACHE_DIR/edacc" "$CACHE_DIR/manifest.jsonl" "$CACHE_DIR/yamnet_1_weights.tflite" "$LAUGH_TAGS_FILE" 2>/dev/null || true
    rm -f "$SWIFT_TEST_LOG" 2>/dev/null || true
}

trap cleanup_cache EXIT

echo "=== Sound Labels Evaluation ==="
echo "Repo:     $REPO_ROOT"
echo "Cache:    $CACHE_DIR"
echo "Results:  $RESULTS_DIR"

# Step 1: Build clip set (Freesound + EdAcc manifest).
echo ""
echo "Step 1: Building clip set..."
python3 "$SCRIPT_DIR/build.py" || exit 1
MANIFEST_FILE="$CACHE_DIR/manifest.jsonl"

if [ ! -f "$MANIFEST_FILE" ]; then
    echo "ERROR: Manifest not created at $MANIFEST_FILE"
    exit 1
fi

echo "Manifest ready: $MANIFEST_FILE"

# Step 2: Run tests (before any real run).
echo ""
echo "Step 2: Running tests..."
cd "$REPO_ROOT"
swift test --package-path Packages/EngineEval 2>&1 | tee "$SWIFT_TEST_LOG"
if [ "${PIPESTATUS[0]}" -ne 0 ]; then
    echo "ERROR: Swift tests failed"
    exit 1
fi

python3 -m pytest "$SCRIPT_DIR/../tests/test_sound_labels.py" -v || exit 1

# Step 3: Build engine-eval binary.
echo ""
echo "Step 3: Building engine-eval binary..."
swift build --package-path Packages/EngineEval -c release 2>&1 | tail -20
BIN_PATH=$(swift build --package-path Packages/EngineEval -c release --show-bin-path 2>/dev/null)
ENGINE_EVAL_BIN="$BIN_PATH/engine-eval"
if [ ! -x "$ENGINE_EVAL_BIN" ]; then
    echo "ERROR: engine-eval binary not found or not executable at $ENGINE_EVAL_BIN"
    exit 1
fi

# Step 4: Run Apple classifier.
echo ""
echo "Step 4: Running Apple SoundAnalysis classifier..."
mkdir -p "$RESULTS_DIR"
APPLE_RESULTS="$RESULTS_DIR/sound-labels-apple.jsonl"
"$ENGINE_EVAL_BIN" sounds \
    --manifest "$MANIFEST_FILE" \
    --out "$APPLE_RESULTS" || exit 1

# Step 5: Run YAMNet classifier.
echo ""
echo "Step 5: Running YAMNet classifier..."
YAMNET_RESULTS="$RESULTS_DIR/sound-labels-yamnet.jsonl"
python3 "$SCRIPT_DIR/yamnet.py" \
    --manifest "$MANIFEST_FILE" \
    --out "$YAMNET_RESULTS" || exit 1

# Step 6: Score results and generate report.
echo ""
echo "Step 6: Scoring results..."
REPORT_FILE="$RESULTS_DIR/sound-labels-yamnet-vs-apple.md"
JSON_OUT="$RESULTS_DIR/sound-labels-results.json"
python3 "$SCRIPT_DIR/score.py" \
    --apple-results "$APPLE_RESULTS" \
    --yamnet-results "$YAMNET_RESULTS" \
    --manifest "$MANIFEST_FILE" \
    --laugh-tags "$LAUGH_TAGS_FILE" \
    --out "$REPORT_FILE" \
    --json-out "$JSON_OUT" || exit 1

# Step 7: Display results.
echo ""
echo "=== Results ==="
echo ""
cat "$REPORT_FILE"

echo ""
echo "=== Evaluation Complete ==="
echo "Report:   $REPORT_FILE"
echo "JSON:     $JSON_OUT"
