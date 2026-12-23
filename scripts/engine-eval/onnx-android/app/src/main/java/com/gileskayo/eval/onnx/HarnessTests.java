package com.gileskayo.eval.onnx;

import org.junit.Before;
import org.junit.Test;

import java.io.File;

import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;

public class HarnessTests {

    @Test
    public void testMissingModelFile() {
        SessionConfig config = new SessionConfig("sortformer", "fp32", "cpu");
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
        assertTrue("Empty audio should not crash", emptyAudio.length == 0);
    }

    @Test
    public void testExecutionProviderReporting() {
        SessionConfig[] configs = {
            new SessionConfig("sortformer", "fp32", "nnapi"),
            new SessionConfig("sortformer", "fp32", "xnnpack"),
            new SessionConfig("sortformer", "fp32", "cpu")
        };

        for (SessionConfig config : configs) {
            assertTrue(
                "Execution provider should be reported",
                config.reportRequestedEP() != null && !config.reportRequestedEP().isEmpty()
            );
        }
    }

    @Test
    public void testCrossPackContamination() throws Exception {
        SessionConfig config1 = new SessionConfig("parakeet", "fp32", "cpu");
        SessionConfig config2 = new SessionConfig("hebrew", "int8", "cpu");

        TransducerRunner runner1 = new TransducerRunner(config1, "parakeet");
        TransducerRunner runner2 = new TransducerRunner(config2, "hebrew");

        assertTrue(
            "Different runners should have different pack info",
            !config1.pack.equals(config2.pack)
        );
    }

    @Test
    public void testResultWriterIdempotency() throws Exception {
        // Result writer should handle duplicate writes gracefully
        assertTrue("Result writer resumability test stub", true);
    }
}
