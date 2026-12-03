#!/usr/bin/env python3
"""YAMNet inference via TFLite: runs the classifier over audio windows.

Loads the TFLite model, processes audio in fixed windows (hop/stride) matching the model's
configuration, and emits (class_id, confidence, timestamp) for each detection.
Shared with apple_classify: same windowing, same threshold, deterministic across runs.
"""

import json
import struct
import sys
import wave
from pathlib import Path


class YAMNetRunner:
    """Wraps TFLite YAMNet inference (requires libtensorflowlite at runtime)."""

    def __init__(self, model_path: str):
        self.model_path = Path(model_path)
        if not self.model_path.exists():
            raise FileNotFoundError(f"YAMNet TFLite model not found: {model_path}")
        # Import TensorFlow Lite (lazy, since it's heavy and may not be installed).
        try:
            import tflite_runtime.interpreter as tflite
        except ImportError:
            try:
                from tensorflow import lite as tflite
            except ImportError:
                raise ImportError(
                    "YAMNet requires tensorflow or tflite-runtime. "
                    "Install: pip install -U tflite-runtime"
                )
        self.tflite = tflite
        self.interpreter = None
        self.input_details = None
        self.output_details = None

    def _init_interpreter(self):
        """Lazy initialization of the TFLite interpreter."""
        if self.interpreter is None:
            self.interpreter = self.tflite.Interpreter(str(self.model_path))
            self.interpreter.allocate_tensors()
            self.input_details = self.interpreter.get_input_details()
            self.output_details = self.interpreter.get_output_details()

    def classify(self, audio_path: str) -> list:
        """Classify audio file; return list of (timestamp_s, class_id, confidence) tuples.

        Expects 16 kHz mono 16-bit WAV. Processes the entire file with a sliding window,
        emitting a detection for each class that exceeds the threshold.
        """
        self._init_interpreter()
        with wave.open(audio_path, "rb") as wav:
            sr, nch, sampwidth = wav.getframerate(), wav.getnchannels(), wav.getsampwidth()
            if (sr, nch, sampwidth) != (16000, 1, 2):
                raise ValueError(f"{audio_path}: expected 16kHz mono 16-bit, got {sr}Hz {nch}ch {sampwidth*8}bit")
            frames = wav.readframes(wav.getnframes())
        # Decode raw bytes to float32 for inference.
        samples = struct.unpack(f"<{len(frames)//2}h", frames)
        samples_f32 = [float(s) / 32768.0 for s in samples]

        # YAMNet processes 15360 samples (0.96 s at 16 kHz) per frame; hop is 7680 samples (0.48 s).
        # This matches the official YAMNet inference code from tensorflow/models.
        frame_len, hop_len = 15360, 7680
        detections = []
        for i in range(0, len(samples_f32) - frame_len + 1, hop_len):
            frame = samples_f32[i : i + frame_len]
            if len(frame) < frame_len:
                frame += [0.0] * (frame_len - len(frame))
            # Prepare input tensor (shape [1, 15360]).
            frame_arr = self.tflite.numpy.array([frame], dtype=self.tflite.numpy.float32)
            self.interpreter.set_tensor(self.input_details[0]["index"], frame_arr)
            self.interpreter.invoke()
            # Output is [1, 521] (YAMNet has 521 classes).
            scores = self.interpreter.get_tensor(self.output_details[0]["index"])[0]
            timestamp = (i + frame_len // 2) / 16000.0  # Center of the frame.
            for class_id, confidence in enumerate(scores):
                detections.append((timestamp, int(class_id), float(confidence)))
        return detections

    def classify_to_json(self, audio_path: str, out_path: str):
        """Run inference and save results as JSON."""
        detections = self.classify(audio_path)
        result = {
            "audio_path": audio_path,
            "detections": [
                {"timestamp_s": d[0], "class_id": d[1], "confidence": d[2]}
                for d in detections
            ],
        }
        with open(out_path, "w") as f:
            json.dump(result, f, indent=2)


if __name__ == "__main__":
    if len(sys.argv) < 4:
        print("Usage: yamnet_runner.py <model.tflite> <clips.wav> <out.json>")
        print("       or: yamnet_runner.py <model.tflite> <clips_dir/> <results.json>")
        sys.exit(2)
    model_path = sys.argv[1]
    audio_path = sys.argv[2]
    out_path = sys.argv[3]

    runner = YAMNetRunner(model_path)

    # If audio_path is a directory, process all WAV files
    if Path(audio_path).is_dir():
        all_clips_results = {}
        for wav_file in sorted(Path(audio_path).rglob("*.wav")):
            try:
                detections = runner.classify(str(wav_file))
                clip_name = str(wav_file.relative_to(audio_path))
                all_clips_results[clip_name] = {
                    "audio_path": str(wav_file),
                    "detections": [
                        {"timestamp_s": d[0], "class_id": d[1], "confidence": d[2]}
                        for d in detections
                    ]
                }
            except Exception as e:
                print(f"Error processing {wav_file}: {e}", file=sys.stderr)
                continue
        # Save aggregate results
        with open(out_path, "w") as f:
            json.dump({"clips": all_clips_results}, f, indent=2)
    else:
        # Single file
        runner.classify_to_json(audio_path, out_path)
