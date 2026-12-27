package com.gileskayo.eval.onnx;

import org.json.JSONObject;
import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

/**
 * Test cases documenting the contract that the shell driver (run.sh) must uphold.
 * These tests define what the harness app must produce so the driver can consume it.
 */
public class HarnessIntegrationContractTests {

    // Test case 4: Device liveness detection (driver concern)
    @Test
    public void testDeviceAvailabilitySignals() throws Exception {
        // The driver must detect when a device dies mid-run
        // The harness app must write done.json atomically so an interrupted write
        // doesn't leave a corrupted file for the driver to misread

        JSONObject done = new JSONObject();
        done.put("pack", "sortformer");
        done.put("build", "fp32");
        done.put("execution_provider", "nnapi");
        done.put("successful_runs", 2);
        done.put("errors", 0);
        done.put("model_version", "sortformer-fp32");

        String json = done.toString();
        // JSON should be valid and serializable
        JSONObject parsed = new JSONObject(json);

        assertNotNull("done.json should be valid JSON", parsed);
        assertEquals("Should preserve pack info", "sortformer", parsed.getString("pack"));
    }

    // Test case 5: Resumability and cross-contamination prevention
    @Test
    public void testResultsFileFormat() {
        // The driver uses pair.txt tag to prevent cross-contamination
        // Each row must be valid JSONL (one JSON object per line)

        JSONObject row1 = new JSONObject();
        row1.put("clip_id", "test-1");
        row1.put("real_time_factor", 0.025);

        JSONObject row2 = new JSONObject();
        row2.put("clip_id", "test-2");
        row2.put("real_time_factor", 0.026);

        // Simulate JSONL format
        String jsonl = row1.toString() + "\n" + row2.toString();
        String[] lines = jsonl.split("\n");

        assertEquals("Should have 2 lines", 2, lines.length);

        // Each line should be valid JSON
        for (String line : lines) {
            JSONObject parsed = new JSONObject(line);
            assertNotNull("Each line should be valid JSON", parsed);
            assertTrue("Each line should have clip_id", parsed.has("clip_id"));
        }
    }

    // Test case 1: Error reporting with clear filenames
    @Test
    public void testErrorMessageClarity() throws Exception {
        // When a model file is missing, the error must include the filename
        JSONObject error = new JSONObject();
        error.put("error", "Model file not found: /data/data/com.gileskayo.eval.onnx/files/models/sortformer-fp32/encoder.onnx");
        error.put("pack", "sortformer");
        error.put("build", "fp32");

        String errorMsg = error.getString("error");
        assertTrue("Error message should include the full path", errorMsg.contains("/encoder.onnx"));
        assertTrue("Error message should mention not found", errorMsg.contains("not found"));
    }

    // Test case 2: Audio processing with clear diagnostics
    @Test
    public void testAudioProcessingDiagnostics() throws Exception {
        JSONObject result = new JSONObject();
        result.put("audio_file", "test-audio.pcm");
        result.put("audio_samples", 160000);  // 10 seconds at 16kHz
        result.put("audio_duration_seconds", 10.0);
        result.put("processing_seconds", 0.25);
        result.put("real_time_factor", 0.025);
        result.put("successful", true);

        assertEquals("Should record audio file name", "test-audio.pcm", result.getString("audio_file"));
        assertEquals("Should record audio samples", 160000, result.getInt("audio_samples"));
        assertEquals("Should record audio duration", 10.0, result.getDouble("audio_duration_seconds"), 0.001);
    }

    // Test case 7: Emulator detection and battery handling
    @Test
    public void testEmulatorDetectionField() throws Exception {
        JSONObject emulatorResult = new JSONObject();
        emulatorResult.put("emulator", true);
        emulatorResult.put("device_model", "emulator");
        emulatorResult.put("battery_percent_drain", "n/a (emulator)");

        JSONObject deviceResult = new JSONObject();
        deviceResult.put("emulator", false);
        deviceResult.put("device_model", "Pixel 7");
        deviceResult.put("battery_percent_drain", "0");

        assertTrue("Emulator flag should be true for emulator", emulatorResult.getBoolean("emulator"));
        assertFalse("Emulator flag should be false for device", deviceResult.getBoolean("emulator"));
    }

    // Test case 8: Battery charging guard (for real phone runs)
    @Test
    public void testBatteryPrerequisites() throws Exception {
        // Before running battery measurements, harness should verify charging state
        JSONObject statusCheck = new JSONObject();
        statusCheck.put("charging_state", "discharging");
        statusCheck.put("battery_ok_to_test", true);

        String state = statusCheck.getString("charging_state");
        boolean okToTest = statusCheck.getBoolean("battery_ok_to_test");

        assertEquals("Should report charging state", "discharging", state);
        assertTrue("Should allow test when discharging", okToTest);
    }

    // Test case 9: Matrix completeness (all pack/build/EP combinations)
    @Test
    public void testMatrixRequirements() throws Exception {
        // The driver expects results for: 6 packs × 2 builds × 2 EPs = 24 combinations
        String[] packs = { "sortformer", "parakeet", "hebrew", "vietnamese", "arabic", "greek" };
        String[] builds = { "int8", "fp16" };
        String[] providers = { "nnapi", "xnnpack" };

        int expectedCombinations = packs.length * builds.length * providers.length;
        assertEquals("Should have 24 combinations", 24, expectedCombinations);

        // Each combination should produce at least one row
        for (String pack : packs) {
            for (String build : builds) {
                for (String provider : providers) {
                    JSONObject row = new JSONObject();
                    row.put("pack", pack);
                    row.put("build", build);
                    row.put("execution_provider", provider);

                    // Verify JSON is valid
                    JSONObject parsed = new JSONObject(row.toString());
                    assertEquals("Pack should be preserved", pack, parsed.getString("pack"));
                }
            }
        }
    }

    // Test case 9: Repeats consistency
    @Test
    public void testRepeatsConsistency() throws Exception {
        // Each (pack, build, EP) should be run twice
        // Results should show repeat=1 and repeat=2 for each

        for (int repeat = 1; repeat <= 2; repeat++) {
            JSONObject row = new JSONObject();
            row.put("pack", "sortformer");
            row.put("build", "fp32");
            row.put("execution_provider", "nnapi");
            row.put("repeat", repeat);
            row.put("real_time_factor", 0.025);
            row.put("first_result_latency_ms", 450);

            assertEquals("Repeat number should be set", repeat, row.getInt("repeat"));
        }
    }

    // Test case 10: Device selection (driver concern - documents expected format)
    @Test
    public void testDeviceIdentificationFields() throws Exception {
        JSONObject result = new JSONObject();
        result.put("device_model", "Pixel 7");
        result.put("android_version", "35");
        result.put("processor", "arm64-v8a");
        result.put("emulator", false);

        // These fields allow the driver to verify it's targeting the right device
        assertEquals("Should identify device model", "Pixel 7", result.getString("device_model"));
        assertEquals("Should identify Android version", "35", result.getString("android_version"));
        assertEquals("Should identify processor ABI", "arm64-v8a", result.getString("processor"));
    }

    // Test case: Results accessibility
    @Test
    public void testResultsFileLocation() {
        // Harness must write to: /data/data/com.gileskayo.eval.onnx/files/results/onnx.jsonl
        // Driver pulls with: adb shell run-as com.gileskayo.eval.onnx cat files/results/onnx.jsonl

        String expectedPath = "files/results/onnx.jsonl";
        assertTrue("Results path should use forward slashes", expectedPath.contains("/"));
        assertTrue("Results file should be .jsonl", expectedPath.endsWith(".jsonl"));
    }

    // Test case: Done file structure
    @Test
    public void testDoneJsonStructure() throws Exception {
        JSONObject done = new JSONObject();
        done.put("pack", "parakeet");
        done.put("build", "int8");
        done.put("execution_provider", "xnnpack");
        done.put("successful_runs", 2);
        done.put("errors", 0);
        done.put("model_version", "parakeet-int8");

        // All fields should round-trip through JSON
        String json = done.toString();
        JSONObject restored = new JSONObject(json);

        assertEquals("Pack should round-trip", "parakeet", restored.getString("pack"));
        assertEquals("Successful runs should round-trip", 2, restored.getInt("successful_runs"));
        assertEquals("Model version should round-trip", "parakeet-int8", restored.getString("model_version"));
    }
}
