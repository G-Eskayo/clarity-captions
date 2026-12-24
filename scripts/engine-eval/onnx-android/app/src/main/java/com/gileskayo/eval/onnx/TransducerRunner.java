package com.gileskayo.eval.onnx;

import android.util.Log;

import java.io.File;

public class TransducerRunner extends ModelRunner {
    private static final String TAG = "TransducerRunner";

    private String modelType;

    public TransducerRunner(SessionConfig config, String modelType) {
        super(config);
        this.modelType = modelType;
    }

    @Override
    public void init(File modelDir) throws Exception {
        try {
            File modelFile = new File(modelDir, "model.onnx");
            if (!modelFile.exists()) {
                throw new IllegalArgumentException("Model file not found: " + modelFile.getAbsolutePath());
            }

            modelVersion = modelType + "-" + config.build;
            Log.d(TAG, "Transducer (" + modelType + ") initialized: " + modelVersion);
        } catch (Exception e) {
            Log.e(TAG, "Failed to init transducer: " + e.getMessage());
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
            Log.d(TAG, "Running transducer inference on " + audioSamples16k.length + " samples");
            if (metricsCollector != null) {
                metricsCollector.recordFirstTokenTime();
            }
            return "transcription_placeholder";
        } catch (Exception e) {
            Log.e(TAG, "Transducer inference failed: " + e.getMessage());
            throw e;
        }
    }

    @Override
    public String reportExecutionProvider() {
        return config.executionProvider;
    }

    @Override
    public void close() {
        Log.d(TAG, "Transducer closed");
    }
}
