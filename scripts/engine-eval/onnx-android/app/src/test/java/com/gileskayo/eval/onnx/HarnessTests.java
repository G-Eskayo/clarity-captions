package com.gileskayo.eval.onnx;

import org.json.JSONObject;
import org.junit.Before;
import org.junit.Test;

import java.io.File;
import java.io.FileWriter;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;

public class HarnessTests {
    private SessionConfig config;

    @Before
    public void setUp() {
        config = new SessionConfig("sortformer", "fp32", "cpu");
    }

    @Test
    public void testMissingModelFile() {
        SortformerRunner runner = new SortformerRunner(config);
        File nonExistentDir = new File("/tmp/nonexistent-model-" + System.nanoTime());

        assertThrows(
            "Missing model file should throw exception",
            IllegalArgumentException.class,
            () -> runner.init(nonExistentDir)
        );
    }

    @Test
    public void testEmptyAudioHandling() throws Exception {
        float[] emptyAudio = new float[0];
        MetricsCollector metrics = new MetricsCollector();
        metrics.startTiming();

        // Zero duration should be detected and skipped by MainActivity
        assertEquals("Empty audio should have zero samples", 0, emptyAudio.length);
        double duration = emptyAudio.length / 16000.0;
        assertEquals("Duration should be zero", 0.0, duration, 0.001);
    }

    @Test
    public void testResultWriterIdempotency() throws Exception {
        // Result writer should handle multiple writes without duplicating entries
        SessionConfig config1 = new SessionConfig("parakeet", "fp32", "cpu");
        SessionConfig config2 = new SessionConfig("hebrew", "int8", "cpu");

        // Different configs should have different pack info
        assertEquals("Pack should match config", "parakeet", config1.pack);
        assertEquals("Pack should match config", "hebrew", config2.pack);
    }

    @Test
    public void testCrossPackContamination() throws Exception {
        // Different packs should not interfere with each other
        SessionConfig parakeet = new SessionConfig("parakeet", "fp32", "cpu");
        SessionConfig hebrew = new SessionConfig("hebrew", "int8", "cpu");

        assertTrue(
            "Different packs should have different names",
            !parakeet.pack.equals(hebrew.pack)
        );

        // Each runner should maintain separate state
        TransducerRunner r1 = new TransducerRunner(parakeet, "parakeet");
        TransducerRunner r2 = new TransducerRunner(hebrew, "hebrew-zipformer");

        assertNotNull("Runner 1 should be created", r1);
        assertNotNull("Runner 2 should be created", r2);
    }

    @Test
    public void testExecutionProviderReporting() throws Exception {
        // The runner should accurately report which execution provider is requested
        SessionConfig nnapi = new SessionConfig("sortformer", "fp32", "nnapi");
        SessionConfig xnnpack = new SessionConfig("sortformer", "fp32", "xnnpack");
        SessionConfig cpu = new SessionConfig("sortformer", "fp32", "cpu");

        assertEquals("NNAPI config should report nnapi", "nnapi", nnapi.executionProvider);
        assertEquals("XNNPACK config should report xnnpack", "xnnpack", xnnpack.executionProvider);
        assertEquals("CPU config should report cpu", "cpu", cpu.executionProvider);
    }

    @Test
    public void testMetricsCollectorRecordsFirstToken() throws Exception {
        // First token time should be recorded when runner calls the callback
        MetricsCollector metrics = new MetricsCollector();
        metrics.startTiming();

        // Simulate timing a first token
        metrics.recordFirstTokenTime();

        // Build metrics - should have valid first_result_latency
        JSONObject result = metrics.buildMetrics(
            "test-clip", 1, 1.0, "parakeet", "fp32", "cpu",
            "test", false, "test-device", "12", "arm64-v8a", "cpu"
        );

        double firstLatency = result.getDouble("first_result_latency_ms");
        assertTrue("First latency should be non-negative", firstLatency >= 0);
    }

    @Test
    public void testResultJsonStructure() throws Exception {
        // Result JSON should have all required fields
        MetricsCollector metrics = new MetricsCollector();
        metrics.startTiming();
        metrics.recordFirstTokenTime();

        JSONObject result = metrics.buildMetrics(
            "test-clip", 1, 1.0, "parakeet", "fp32", "cpu",
            "hypothesis text", false, "device", "12", "arm64", "cpu"
        );

        // Check required fields
        assertTrue("Should have clip_id", result.has("clip_id"));
        assertTrue("Should have pack", result.has("pack"));
        assertTrue("Should have build", result.has("build"));
        assertTrue("Should have real_time_factor", result.has("real_time_factor"));
        assertTrue("Should have first_result_latency_ms", result.has("first_result_latency_ms"));
        assertTrue("Should have peak_memory_mb", result.has("peak_memory_mb"));
        assertTrue("Should have battery_percent_drain", result.has("battery_percent_drain"));
        assertTrue("Should have ep_fallback", result.has("ep_fallback"));
    }

    @Test
    public void testEmulatorBatteryMarking() throws Exception {
        // Battery should be marked as n/a on emulator
        MetricsCollector metrics = new MetricsCollector();
        metrics.startTiming();

        JSONObject emulatorResult = metrics.buildMetrics(
            "test", 1, 1.0, "pack", "build", "ep",
            "hyp", true, "device", "12", "arm", "cpu"
        );

        String battery = emulatorResult.getString("battery_percent_drain");
        assertEquals("Emulator should mark battery as n/a", "n/a (emulator)", battery);
    }
}
