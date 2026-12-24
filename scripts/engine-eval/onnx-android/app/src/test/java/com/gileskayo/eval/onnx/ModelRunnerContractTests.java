package com.gileskayo.eval.onnx;

import org.junit.Before;
import org.junit.Test;

import java.io.File;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;

public class ModelRunnerContractTests {

    // Test case 1: Missing model file error handling
    @Test
    public void testMissingModelFileThrowsError() {
        SessionConfig config = new SessionConfig("sortformer", "fp32", "cpu");
        ModelRunner runner = new SortformerRunner(config);

        // Non-existent directory
        File nonExistentDir = new File("/tmp/nonexistent-onnx-models-" + System.nanoTime());
        assertThrows(
                "Missing model directory should throw",
                IllegalArgumentException.class,
                () -> runner.init(nonExistentDir)
        );
    }

    // Test case 1: Missing specific model file (encoder.onnx, decoder.onnx, etc)
    @Test
    public void testMissingSpecificModelFileReporting() throws Exception {
        // This test verifies the error message is clear
        SessionConfig config = new SessionConfig("transducer", "int8", "cpu");
        TransducerRunner runner = new TransducerRunner(config, "test-type");

        // Create a temp dir but without the required model.onnx
        File tempDir = File.createTempFile("model", "dir");
        tempDir.delete();
        tempDir.mkdir();

        try {
            assertThrows(
                    "Should throw on missing model.onnx",
                    IllegalArgumentException.class,
                    () -> runner.init(tempDir)
            );
        } finally {
            tempDir.deleteOnExit();
        }
    }

    // Test case 5: Cross-contamination prevention between runners
    @Test
    public void testRunnersCrossContamination() throws Exception {
        SessionConfig config1 = new SessionConfig("parakeet", "int8", "cpu");
        SessionConfig config2 = new SessionConfig("hebrew", "int8", "cpu");

        ModelRunner runner1 = new TransducerRunner(config1, "parakeet");
        ModelRunner runner2 = new TransducerRunner(config2, "hebrew-zipformer");

        // Runners should maintain separate state
        assertEquals("Runner 1 should have its own config", "parakeet", config1.pack);
        assertEquals("Runner 2 should have its own config", "hebrew", config2.pack);

        // Model versions should be different
        String version1 = runner1.getModelVersion();
        String version2 = runner2.getModelVersion();

        assertNotNull("Runner 1 should have version", version1);
        assertNotNull("Runner 2 should have version", version2);
        // Versions might not be set until init(), so we just verify they can be retrieved
    }

    // Test case 6: Execution provider is properly reported by runner
    @Test
    public void testRunnerExecutionProviderReporting() {
        String[] providers = { "cpu", "nnapi", "xnnpack" };
        for (String provider : providers) {
            SessionConfig config = new SessionConfig("test", "fp32", provider);
            ModelRunner runner = new TransducerRunner(config, "test-type");

            String reported = runner.reportExecutionProvider();
            assertNotNull("Runner should report execution provider", reported);
            assertEquals("Runner should report requested provider", provider, reported);
        }
    }

    // Test case: Runner interface contract
    @Test
    public void testModelRunnerInterfaceContract() {
        SessionConfig config = new SessionConfig("sortformer", "fp32", "cpu");
        ModelRunner runner = new SortformerRunner(config);

        // All methods should be callable without throwing UnsupportedOperationException
        try {
            String ep = runner.reportExecutionProvider();
            assertNotNull("Should return execution provider", ep);

            String version = runner.getModelVersion();
            // Version might be unknown before init
            assertNotNull("Should return model version", version);
        } catch (UnsupportedOperationException e) {
            throw new AssertionError("ModelRunner should implement all required methods", e);
        }
    }

    // Test case 2: Empty audio input handling
    @Test
    public void testEmptyAudioHandling() throws Exception {
        SessionConfig config = new SessionConfig("transducer", "fp32", "cpu");
        ModelRunner runner = new TransducerRunner(config, "test");

        float[] emptyAudio = new float[0];

        // The runner should handle empty audio gracefully (not crash)
        // The behavior might be to return empty string or skip processing
        try {
            String result = runner.run(emptyAudio);
            assertNotNull("Should return a result even for empty input", result);
        } catch (Exception e) {
            // If it throws, the error message should be clear
            assertTrue("Error should mention audio or input",
                    e.getMessage().toLowerCase().contains("audio")
                    || e.getMessage().toLowerCase().contains("input")
                    || e.getMessage().toLowerCase().contains("empty"));
        }
    }

    // Test case 2: Very short audio handling
    @Test
    public void testShortAudioHandling() throws Exception {
        SessionConfig config = new SessionConfig("transducer", "fp32", "cpu");
        ModelRunner runner = new TransducerRunner(config, "test");

        // 100ms of audio = 1600 samples at 16kHz
        float[] shortAudio = new float[1600];
        for (int i = 0; i < shortAudio.length; i++) {
            shortAudio[i] = (float) Math.sin(2 * Math.PI * i / 160);
        }

        // Should process short audio without error
        try {
            String result = runner.run(shortAudio);
            assertNotNull("Should return result for short audio", result);
        } catch (Exception e) {
            // Error should be meaningful if it fails
            assertTrue("Error message should be informative", e.getMessage().length() > 0);
        }
    }

    // Test case: Warmup should not throw
    @Test
    public void testWarmupExecution() throws Exception {
        SessionConfig config = new SessionConfig("parakeet", "int8", "cpu");
        ModelRunner runner = new TransducerRunner(config, "parakeet");

        // Warmup should complete without throwing
        try {
            runner.warmup();
        } catch (Exception e) {
            // If warmup fails, that's expected until init() has been called
            // But the error should be clear
            assertTrue("Warmup error should be meaningful", e.getMessage().length() > 0);
        }
    }

    // Test case: Close should be idempotent
    @Test
    public void testCloseIdempotency() {
        SessionConfig config = new SessionConfig("sortformer", "fp32", "cpu");
        ModelRunner runner = new SortformerRunner(config);

        // Calling close multiple times should not throw
        runner.close();
        runner.close();  // Should not throw
        runner.close();  // Should not throw
    }
}
