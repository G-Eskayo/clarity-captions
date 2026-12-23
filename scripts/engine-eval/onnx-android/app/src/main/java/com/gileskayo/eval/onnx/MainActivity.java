package com.gileskayo.eval.onnx;

import android.app.Activity;
import android.os.Build;
import android.os.Bundle;
import android.util.Log;
import android.widget.TextView;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicBoolean;

public class MainActivity extends Activity {
    private static final String TAG = "OnnxEval";
    private static final AtomicBoolean STARTED = new AtomicBoolean(false);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        TextView view = new TextView(this);
        view.setText("ONNX engine evaluation running...");
        setContentView(view);

        if (!STARTED.compareAndSet(false, true)) {
            Log.w(TAG, "Already started, ignoring duplicate launch");
            return;
        }

        String pack = getIntent().getStringExtra("pack");
        String build = getIntent().getStringExtra("build");
        String executionProvider = getIntent().getStringExtra("execution_provider");
        int repeats = getIntent().getIntExtra("repeats", 2);

        new Thread(() -> {
            try {
                run(pack, build, executionProvider, repeats);
            } catch (Exception e) {
                Log.e(TAG, "Evaluation failed", e);
                writeDoneJson(new JSONObject(), "error", e.toString());
            } finally {
                STARTED.set(false);
                finishAndRemoveTask();
            }
        }).start();
    }

    private void run(String pack, String build, String executionProvider, int repeats) {
        Log.i(TAG, "Starting evaluation: pack=" + pack + ", build=" + build +
                  ", ep=" + executionProvider + ", repeats=" + repeats);

        File filesDir = getFilesDir();
        JSONObject summary = new JSONObject();

        try {
            // Delete stale results to prevent cross-contamination
            File doneFile = new File(filesDir, "done.json");
            if (doneFile.exists()) {
                doneFile.delete();
                Log.d(TAG, "Deleted stale done.json");
            }

            File resultsFile = new File(filesDir, "results/onnx.jsonl");
            if (resultsFile.exists()) {
                resultsFile.delete();
                Log.d(TAG, "Deleted stale results file");
            }

            SessionConfig config = new SessionConfig(pack, build, executionProvider);
            ModelRunner runner = createRunner(pack, config);

            if (runner == null) {
                throw new IllegalArgumentException("Unknown pack: " + pack);
            }

            File modelDir = new File(filesDir, "models/" + pack + "-" + build);
            if (!modelDir.exists()) {
                throw new IllegalArgumentException("Model directory not found: " + modelDir.getAbsolutePath());
            }

            runner.init(modelDir);
            runner.warmup();

            File audioFile = new File(filesDir, "test-audio.pcm");
            if (!audioFile.exists()) {
                throw new IllegalArgumentException("Test audio not found: " + audioFile.getAbsolutePath());
            }

            float[] audioSamples = loadAudioSamples(audioFile);
            double audioDurationSeconds = audioSamples.length / 16000.0;

            if (audioDurationSeconds <= 0) {
                throw new IllegalArgumentException("Audio duration is zero or invalid: " + audioDurationSeconds + " seconds");
            }

            ResultWriter resultWriter = new ResultWriter(resultsFile);
            MetricsCollector metrics = new MetricsCollector();
            runner.setMetricsCollector(metrics);

            int successfulRuns = 0;
            int errors = 0;

            for (int rep = 1; rep <= repeats; rep++) {
                try {
                    Log.d(TAG, "Run " + rep + "/" + repeats);

                    metrics.startTiming();
                    String hypothesis = runner.run(audioSamples);
                    metrics.updatePeakMemory();

                    JSONObject result = metrics.buildMetrics(
                            "test-clip",
                            rep,
                            audioDurationSeconds,
                            pack,
                            build,
                            executionProvider,
                            hypothesis,
                            isEmulator(),
                            getDeviceModel(),
                            Build.VERSION.RELEASE,
                            Build.SUPPORTED_ABIS[0],
                            runner.reportExecutionProvider()
                    );

                    resultWriter.write(result);
                    successfulRuns++;
                } catch (Exception e) {
                    Log.e(TAG, "Run " + rep + " failed: " + e.getMessage());
                    errors++;
                }
            }

            runner.close();

            summary.put("pack", pack);
            summary.put("build", build);
            summary.put("execution_provider", executionProvider);
            summary.put("successful_runs", successfulRuns);
            summary.put("errors", errors);
            summary.put("model_version", runner.getModelVersion());

            Log.i(TAG, "Evaluation complete: " + successfulRuns + " successful, " + errors + " errors");

        } catch (Exception e) {
            Log.e(TAG, "Fatal error during evaluation: " + e.getMessage(), e);
            try {
                summary.put("error", e.toString());
            } catch (Exception ignored) {}
        }

        writeDoneJson(summary, null, null);
    }

    private ModelRunner createRunner(String pack, SessionConfig config) {
        switch (pack) {
            case "sortformer":
                return new SortformerRunner(config);
            case "parakeet":
            case "parakeet-v3":
                return new TransducerRunner(config, "parakeet");
            case "hebrew":
                return new TransducerRunner(config, "hebrew-zipformer");
            case "greek":
                return new TransducerRunner(config, "greek-parakeet");
            case "vietnamese":
                return new VietAsrRunner(config);
            case "arabic":
                return new CtcRunner(config);
            default:
                return null;
        }
    }

    private float[] loadAudioSamples(File audioFile) throws Exception {
        long fileSize = audioFile.length();
        if (fileSize % 2 != 0) {
            throw new IllegalArgumentException("Invalid audio file size: " + fileSize);
        }

        int sampleCount = (int) (fileSize / 2);
        float[] samples = new float[sampleCount];

        try (FileInputStream fis = new FileInputStream(audioFile)) {
            byte[] buffer = new byte[8192];
            int bytesRead;
            int sampleIdx = 0;

            while ((bytesRead = fis.read(buffer)) > 0) {
                for (int i = 0; i < bytesRead; i += 2) {
                    if (sampleIdx < sampleCount) {
                        int sample = ((buffer[i + 1] & 0xFF) << 8) | (buffer[i] & 0xFF);
                        if (sample > 32767) {
                            sample -= 65536;
                        }
                        samples[sampleIdx++] = sample / 32768.0f;
                    }
                }
            }
        }

        Log.d(TAG, "Loaded " + sampleCount + " audio samples (" +
              (sampleCount / 16000.0) + " seconds)");
        return samples;
    }

    private boolean isEmulator() {
        return Build.FINGERPRINT.contains("generic") ||
               Build.DEVICE.contains("generic") ||
               Build.PRODUCT.contains("sdk") ||
               Build.MODEL.contains("Android SDK");
    }

    private String getDeviceModel() {
        return Build.MODEL != null ? Build.MODEL : "unknown";
    }

    private void writeDoneJson(JSONObject data, String errorKey, String errorValue) {
        try {
            if (errorKey != null && errorValue != null) {
                data.put(errorKey, errorValue);
            }

            File doneFile = new File(getFilesDir(), "done.json");
            try (OutputStreamWriter writer = new OutputStreamWriter(
                    new FileOutputStream(doneFile), StandardCharsets.UTF_8)) {
                writer.write(data.toString(2));
            }

            Log.d(TAG, "Wrote done.json");
        } catch (Exception e) {
            Log.e(TAG, "Failed to write done.json: " + e.getMessage());
        }
    }
}
