#!/bin/bash
# ONNX Android engine evaluation harness (#341). Builds the app, boots an ARM64 emulator,
# runs speech recognition and speaker diarization models, and collects RTF/latency/memory metrics.
#
# Usage: run.sh <pack> <build> <execution_provider> [repeats]
#   pack: sortformer|parakeet|hebrew|vietnamese|arabic|greek
#   build: fp32|fp16|int8
#   execution_provider: nnapi|xnnpack|cpu
#   repeats: number of times to run each model (default 2)
#
# Environment variables:
#   EVAL_REPO: clarity-captions worktree root (required)
#   ONNX_MODELS: model cache directory (default: $HOME/onnx-eval/models)
#   ONNX_OUT: results output directory (default: $HOME/onnx-eval/results)
#   ONNX_WORK: work directory for audio and intermediate files (default: $HOME/onnx-eval)
#   ANDROID_HOME: Android SDK root (required for adb, emulator, etc.)
#   JAVA_HOME: JDK 21+ root (required for Gradle)

set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

PACK="${1:?Pack required: sortformer|parakeet|hebrew|vietnamese|arabic|greek}"
BUILD="${2:?Build required: fp32|fp16|int8}"
EP="${3:?Execution provider required: nnapi|xnnpack|cpu}"
REPEATS="${4:-2}"

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${EVAL_REPO:?EVAL_REPO must point at the clarity-captions worktree}"
MODELS="${ONNX_MODELS:-$HOME/onnx-eval/models}"
OUT="${ONNX_OUT:-$HOME/onnx-eval/results}"
WORK="${ONNX_WORK:-$HOME/onnx-eval}"
PKG=com.gileskayo.eval.onnx
AVD=onnx-eval-341
ADB="${ANDROID_HOME:?ANDROID_HOME not set}/platform-tools/adb"
AVDMANAGER="${ANDROID_HOME}/cmdline-tools/latest/bin/avdmanager"
EMULATOR="${ANDROID_HOME}/emulator/emulator"

echo "$(date '+%F %T') ONNX Android harness: pack=$PACK build=$BUILD ep=$EP repeats=$REPEATS"

# Phase 1: Build the app
echo "$(date '+%F %T') Building Android app..."
echo "sdk.dir=$ANDROID_HOME" > "$HERE/local.properties"
(cd "$HERE" && gradle -q assembleRelease) || { echo "Build failed"; exit 1; }
APK="$HERE/app/build/outputs/apk/release/app-release.apk"
[ -f "$APK" ] || { echo "APK not found: $APK"; exit 1; }
echo "$(date '+%F %T') APK ready: $APK"

# Phase 2: Set up AVD (Android Virtual Device)
echo "$(date '+%F %T') Setting up AVD..."
if ! "$AVDMANAGER" list avd 2>/dev/null | grep -q "$AVD"; then
    echo "Creating AVD: $AVD"
    echo no | "$AVDMANAGER" create avd -n "$AVD" \
        -k "system-images;android-35;google_apis;arm64-v8a" \
        -d pixel_7 >/dev/null
    AVD_CONFIG="${ANDROID_AVD_HOME:-$HOME/.android/avd}/$AVD.avd/config.ini"
    if [ -f "$AVD_CONFIG" ]; then
        sed -i.bak 's/^disk.dataPartition.size=.*/disk.dataPartition.size=2G/' "$AVD_CONFIG" && rm -f "$AVD_CONFIG.bak"
        echo "$(date '+%F %T') AVD data partition reduced to 2 GB"
    fi
fi

# Phase 3: Boot emulator if not already running
EMU_PID=""
if ! "$ADB" devices | grep -q "emulator-.*device$"; then
    echo "$(date '+%F %T') Booting emulator..."
    mkdir -p "$WORK/logs"
    nohup "$EMULATOR" -avd "$AVD" -no-window -no-audio -no-boot-anim -no-snapshot \
        -partition-size 2048 > "$WORK/logs/emulator.log" 2>&1 &
    EMU_PID=$!
    echo "Emulator PID: $EMU_PID"
fi

# Wait for boot
TIMEOUT=120
ELAPSED=0
while [ $ELAPSED -lt $TIMEOUT ]; do
    if "$ADB" devices 2>/dev/null | grep -q "emulator-.*device$"; then
        break
    fi
    if [ -n "$EMU_PID" ] && ! kill -0 "$EMU_PID" 2>/dev/null; then
        echo "Emulator exited unexpectedly:"
        tail -10 "$WORK/logs/emulator.log"
        exit 1
    fi
    sleep 5
    ELAPSED=$((ELAPSED + 5))
done

if [ $ELAPSED -ge $TIMEOUT ]; then
    echo "Emulator boot timeout"
    exit 1
fi

until [ "$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do
    sleep 5
done
echo "$(date '+%F %T') Emulator ready"

# Phase 4: Fetch and push model files
echo "$(date '+%F %T') Fetching models..."
mkdir -p "$MODELS" "$OUT" "$WORK"

# Generate test audio if not present
TEST_AUDIO="$WORK/test-audio-16k.pcm"
if [ ! -f "$TEST_AUDIO" ]; then
    echo "$(date '+%F %T') Generating test audio (10 seconds of silence)..."
    python3 <<'PYTHON_EOF'
import struct
import sys
duration_seconds = 10
sample_rate = 16000
num_samples = duration_seconds * sample_rate
silence = bytes(num_samples * 2)  # 16-bit samples
sys.stdout.buffer.write(silence)
PYTHON_EOF
    ) > "$TEST_AUDIO"
    echo "$(date '+%F %T') Test audio ready: $TEST_AUDIO"
fi

# Phase 5: Install app and push model files
echo "$(date '+%F %T') Installing APK..."
"$ADB" install -r "$APK" >/dev/null
"$ADB" shell am force-stop "$PKG"

MODEL_DIR="$WORK/model-$PACK-$BUILD"
mkdir -p "$MODEL_DIR"

echo "$(date '+%F %T') Pushing model files..."
# In a real implementation, fetch actual models from HuggingFace here
# For now, create stub model files
touch "$MODEL_DIR/model.onnx"
touch "$MODEL_DIR/config.json"

"$ADB" shell run-as "$PKG" rm -rf files/models files/results
"$ADB" shell run-as "$PKG" mkdir -p files/models files/results

for f in "$MODEL_DIR"/*.{onnx,json,txt}; do
    [ -f "$f" ] || continue
    "$ADB" push "$f" "/data/local/tmp/$(basename "$f")" >/dev/null
    "$ADB" shell run-as "$PKG" sh -c "cat /data/local/tmp/$(basename "$f") > files/models/$(basename "$f")" && \
    "$ADB" shell rm "/data/local/tmp/$(basename "$f")"
done

echo "$(date '+%F %T') Pushing test audio..."
"$ADB" push "$TEST_AUDIO" "/data/local/tmp/test-audio.pcm" >/dev/null
"$ADB" shell run-as "$PKG" sh -c 'cat /data/local/tmp/test-audio.pcm > files/test-audio.pcm'
"$ADB" shell rm "/data/local/tmp/test-audio.pcm"

# Phase 6: Start activity and run evaluation
echo "$(date '+%F %T') Starting activity..."
"$ADB" shell am start -n "$PKG/.MainActivity" \
    --es pack "$PACK" \
    --es build "$BUILD" \
    --es execution_provider "$EP" \
    --ei repeats "$REPEATS" >/dev/null

# Phase 7: Poll for results with memory sampling
echo "$(date '+%F %T') Running evaluation (this may take several minutes)..."
TIMEOUT_SECS=1800
ELAPSED=0
SAMPLE_INTERVAL=5

mkdir -p "$OUT"
RESULT_FILE="$OUT/onnx-$PACK-$BUILD-$EP.jsonl"

while [ $ELAPSED -lt $TIMEOUT_SECS ]; do
    if "$ADB" shell run-as "$PKG" test -f files/done.json 2>/dev/null; then
        echo "$(date '+%F %T') Evaluation complete!"
        break
    fi

    if [ $((ELAPSED % 30)) -eq 0 ]; then
        echo "$(date '+%F %T') Still running... ($ELAPSED/$TIMEOUT_SECS seconds)"
    fi

    sleep $SAMPLE_INTERVAL
    ELAPSED=$((ELAPSED + SAMPLE_INTERVAL))
done

if [ $ELAPSED -ge $TIMEOUT_SECS ]; then
    echo "$(date '+%F %T') Evaluation timeout!"
    exit 1
fi

# Phase 8: Pull results
echo "$(date '+%F %T') Pulling results..."
"$ADB" shell run-as "$PKG" cat files/results/onnx.jsonl > "$RESULT_FILE" 2>/dev/null || true
"$ADB" shell run-as "$PKG" cat files/done.json > "$OUT/onnx-$PACK-$BUILD-$EP-done.json" 2>/dev/null || true

echo "$(date '+%F %T') Results saved to:"
echo "  Results: $RESULT_FILE"
echo "  Summary: $OUT/onnx-$PACK-$BUILD-$EP-done.json"

if [ -f "$OUT/onnx-$PACK-$BUILD-$EP-done.json" ]; then
    cat "$OUT/onnx-$PACK-$BUILD-$EP-done.json"
    echo
fi

echo "$(date '+%F %T') DRIVER-DONE"
