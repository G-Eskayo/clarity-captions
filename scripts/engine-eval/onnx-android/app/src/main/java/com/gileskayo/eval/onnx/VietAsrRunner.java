package com.gileskayo.eval.onnx;

import android.util.Log;

import java.io.File;

public class VietAsrRunner extends ModelRunner {
    private static final String TAG = "VietAsrRunner";

    public VietAsrRunner(SessionConfig config) {
        super(config);
    }

    @Override
    public void init(File modelDir) throws Exception {
        try {
            File modelFile = new File(modelDir, "model.onnx");
            if (!modelFile.exists()) {
                throw new IllegalArgumentException("Model file not found: " + modelFile.getAbsolutePath());
            }

            modelVersion = "vietnamsr-" + config.build;
            Log.d(TAG, "Vietnamese ASR initialized: " + modelVersion);
        } catch (Exception e) {
            Log.e(TAG, "Failed to init Vietnamese ASR: " + e.getMessage());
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
            Log.d(TAG, "Running Vietnamese ASR inference");
            if (metricsCollector != null) {
                metricsCollector.recordFirstTokenTime();
            }
            return "vietnamese_transcription_placeholder";
        } catch (Exception e) {
            Log.e(TAG, "Vietnamese ASR inference failed: " + e.getMessage());
            throw e;
        }
    }

    @Override
    public String reportExecutionProvider() {
        return config.executionProvider;
    }

    @Override
    public void close() {
        Log.d(TAG, "Vietnamese ASR closed");
    }
}
