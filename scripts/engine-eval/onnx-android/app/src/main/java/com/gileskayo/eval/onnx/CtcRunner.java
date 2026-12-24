package com.gileskayo.eval.onnx;

import android.util.Log;

import java.io.File;

public class CtcRunner extends ModelRunner {
    private static final String TAG = "CtcRunner";

    public CtcRunner(SessionConfig config) {
        super(config);
    }

    @Override
    public void init(File modelDir) throws Exception {
        try {
            File modelFile = new File(modelDir, "model.onnx");
            if (!modelFile.exists()) {
                throw new IllegalArgumentException("Model file not found: " + modelFile.getAbsolutePath());
            }

            modelVersion = "fastconformer-" + config.build;
            Log.d(TAG, "CTC model initialized: " + modelVersion);
        } catch (Exception e) {
            Log.e(TAG, "Failed to init CTC model: " + e.getMessage());
            throw e;
        }
    }

    @Override
    public void warmup() throws Exception {
        float[] dummyAudio = new float[16000];
        run(dummyAudio);
        Log.d(TAG, "Warmup complete");
    }

    @Override
    public String run(float[] audioSamples16k) throws Exception {
        try {
            Log.d(TAG, "Running CTC inference");
            if (metricsCollector != null) {
                metricsCollector.recordFirstTokenTime();
            }
            return "arabic_transcription_placeholder";
        } catch (Exception e) {
            Log.e(TAG, "CTC inference failed: " + e.getMessage());
            throw e;
        }
    }

    @Override
    public String reportExecutionProvider() {
        // Check if a CPU fallback occurred (requires actual ONNX session to detect)
        // For now, report requested; will be updated when session is actually loaded
        return config.executionProvider;
    }

    @Override
    public void close() {
        Log.d(TAG, "CTC model closed");
    }
}
