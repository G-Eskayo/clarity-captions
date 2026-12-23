package com.gileskayo.eval.onnx;

import org.json.JSONObject;

import java.io.File;

public abstract class ModelRunner {
    protected SessionConfig config;
    protected String modelVersion;
    protected MetricsCollector metricsCollector;

    public ModelRunner(SessionConfig config) {
        this.config = config;
    }

    public void setMetricsCollector(MetricsCollector metricsCollector) {
        this.metricsCollector = metricsCollector;
    }

    public abstract void init(File modelDir) throws Exception;

    public abstract void warmup() throws Exception;

    public abstract String run(float[] audioSamples16k) throws Exception;

    public abstract String reportExecutionProvider();

    public String getModelVersion() {
        return modelVersion != null ? modelVersion : "unknown";
    }

    public abstract void close();
}
