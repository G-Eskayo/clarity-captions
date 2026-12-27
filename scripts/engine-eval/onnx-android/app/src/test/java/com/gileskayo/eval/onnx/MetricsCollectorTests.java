package com.gileskayo.eval.onnx;

import org.json.JSONObject;
import org.junit.Before;
import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class MetricsCollectorTests {
    private MetricsCollector collector;

    @Before
    public void setUp() {
        collector = new MetricsCollector();
    }

    // Test case 9: Repeats and consistency measurement
    @Test
    public void testRealTimeFactorCalculation() throws Exception {
        // Setup: 1 second of audio at 16kHz = 16000 samples
        // If processing takes 0.025 seconds (25ms), RTF = 0.025 / 1.0 = 0.025 (40x faster)
        double audioDurationSeconds = 1.0;

        collector.startTiming();
        // Simulate 25ms of processing
        sleepMillis(25);
        collector.recordFirstTokenTime();

        JSONObject metrics = collector.buildMetrics(
                "test-clip", 1, audioDurationSeconds,
                "parakeet", "int8", "nnapi",
                "test hypothesis", false, "Pixel 7",
                "35", "arm64-v8a", "nnapi"
        );

        double rtf = metrics.getDouble("real_time_factor");
        // RTF should be approximately 0.025 (allow some tolerance)
        assertTrue("RTF should be positive", rtf > 0);
        assertTrue("RTF should be less than 1.0 (faster than realtime)", rtf < 1.0);
    }

    // Test case 9: First-result latency measurement
    @Test
    public void testFirstResultLatencyMeasurement() throws Exception {
        double audioDurationSeconds = 1.0;

        collector.startTiming();
        sleepMillis(10);  // Wait 10ms
        collector.recordFirstTokenTime();
        sleepMillis(15);  // Additional processing

        JSONObject metrics = collector.buildMetrics(
                "test-clip", 1, audioDurationSeconds,
                "hebrew", "int8", "nnapi",
                "result", false, "Pixel 7",
                "35", "arm64-v8a", "nnapi"
        );

        double firstLatency = metrics.getDouble("first_result_latency_ms");
        // Should be approximately 10ms ± some tolerance
        assertTrue("First latency should be positive", firstLatency >= 0);
        assertTrue("First latency should be reasonable", firstLatency < 100);
    }

    // Test case 7: Battery marking on emulator
    @Test
    public void testBatteryMarkedNaOnEmulator() throws Exception {
        collector.startTiming();
        sleepMillis(5);
        collector.recordFirstTokenTime();

        JSONObject metrics = collector.buildMetrics(
                "test-clip", 1, 1.0,
                "sortformer", "fp32", "cpu",
                "result", true, "emulator",
                "35", "arm64-v8a", "cpu"
        );

        String battery = metrics.getString("battery_percent_drain");
        assertEquals("Emulator should mark battery as n/a", "n/a (emulator)", battery);
    }

    // Test case 7: Battery field on real device (simulation)
    @Test
    public void testBatteryFieldForRealDevice() throws Exception {
        collector.startTiming();
        sleepMillis(5);
        collector.recordFirstTokenTime();

        JSONObject metrics = collector.buildMetrics(
                "test-clip", 1, 1.0,
                "parakeet", "int8", "nnapi",
                "result", false, "Pixel 7",
                "35", "arm64-v8a", "nnapi"
        );

        String battery = metrics.getString("battery_percent_drain");
        // Real device shouldn't mark it as n/a
        assertFalse("Real device should not mark battery as n/a", battery.contains("n/a"));
    }

    // Test case 3: UTF-8 roundtrip in results
    @Test
    public void testUtf8InMetrics() throws Exception {
        collector.startTiming();
        sleepMillis(5);
        collector.recordFirstTokenTime();

        // Hebrew hypothesis
        String hebrewHypothesis = "שלום עולם";

        JSONObject metrics = collector.buildMetrics(
                "test-clip", 1, 1.0,
                "hebrew", "int8", "nnapi",
                hebrewHypothesis, false, "Pixel 7",
                "35", "arm64-v8a", "nnapi"
        );

        String retrieved = metrics.getString("hypothesis");
        assertEquals("Hebrew text should roundtrip", hebrewHypothesis, retrieved);
    }

    // Test case 6: Execution provider actually used reporting
    @Test
    public void testExecutionProviderReporting() throws Exception {
        collector.startTiming();
        sleepMillis(5);
        collector.recordFirstTokenTime();

        JSONObject metrics = collector.buildMetrics(
                "test-clip", 1, 1.0,
                "parakeet", "int8", "nnapi",
                "result", false, "Pixel 7",
                "35", "arm64-v8a", "cpu"  // Requested NNAPI but actually used CPU
        );

        String requested = metrics.getString("execution_provider");
        String actual = metrics.getString("ep_actually_used");
        boolean fallback = metrics.getBoolean("ep_fallback");

        assertEquals("Should record requested EP", "nnapi", requested);
        assertEquals("Should record actual EP used", "cpu", actual);
        assertTrue("Should flag fallback when different", fallback);
    }

    // Test case: Repeats counter in metrics
    @Test
    public void testRepeatCountInMetrics() throws Exception {
        collector.startTiming();
        sleepMillis(5);
        collector.recordFirstTokenTime();

        for (int rep = 1; rep <= 3; rep++) {
            JSONObject metrics = collector.buildMetrics(
                    "test-clip", rep, 1.0,
                    "test", "fp32", "cpu",
                    "result", true, "emulator",
                    "35", "arm64-v8a", "cpu"
            );

            assertEquals("Repeat counter should be set", rep, metrics.getInt("repeat"));
        }
    }

    private void sleepMillis(long millis) {
        try {
            Thread.sleep(millis);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
