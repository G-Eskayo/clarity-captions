package com.gileskayo.eval.onnx;

import android.util.Log;

import ai.onnxruntime.OrtEnvironment;
import ai.onnxruntime.OrtSession;

public class SessionConfig {
    private static final String TAG = "SessionConfig";
    public final String executionProvider;
    public final String pack;
    public final String build;

    public SessionConfig(String pack, String build, String executionProvider) {
        this.pack = pack;
        this.build = build;
        this.executionProvider = executionProvider;
    }

    public OrtSession.SessionOptions toOrtSessionOptions() {
        OrtSession.SessionOptions opts = new OrtSession.SessionOptions();
        opts.setIntraOpNumThreads(4);

        switch(executionProvider) {
            case "nnapi":
                try {
                    opts.addNnapi();
                    Log.i(TAG, "NNAPI execution provider added");
                } catch (Exception e) {
                    Log.w(TAG, "NNAPI not available, falling back to CPU: " + e.getMessage());
                }
                break;
            case "xnnpack":
                try {
                    opts.addXnnpack();
                    Log.i(TAG, "XNNPACK execution provider added");
                } catch (Exception e) {
                    Log.w(TAG, "XNNPACK not available, falling back to CPU: " + e.getMessage());
                }
                break;
            case "cpu":
            default:
                Log.i(TAG, "Using CPU execution provider");
                break;
        }

        return opts;
    }

    public String reportRequestedEP() {
        return executionProvider;
    }
}
