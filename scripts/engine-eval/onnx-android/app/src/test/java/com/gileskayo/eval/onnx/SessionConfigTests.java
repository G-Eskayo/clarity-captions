package com.gileskayo.eval.onnx;

import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

public class SessionConfigTests {
    // Test case 1: Execution provider selection
    @Test
    public void testExecutionProviderSelection() {
        SessionConfig nnapi = new SessionConfig("sortformer", "fp32", "nnapi");
        assertEquals("nnapi", nnapi.reportRequestedEP());

        SessionConfig xnnpack = new SessionConfig("parakeet", "int8", "xnnpack");
        assertEquals("xnnpack", xnnpack.reportRequestedEP());

        SessionConfig cpu = new SessionConfig("hebrew", "fp32", "cpu");
        assertEquals("cpu", cpu.reportRequestedEP());
    }

    // Test case 2: Pack and build configuration
    @Test
    public void testPackAndBuildConfiguration() {
        SessionConfig config = new SessionConfig("sortformer", "fp16", "nnapi");
        assertEquals("sortformer", config.pack);
        assertEquals("fp16", config.build);
        assertEquals("nnapi", config.executionProvider);
    }

    // Test case 5: Cross-contamination prevention
    @Test
    public void testCrossPacketContamination() {
        SessionConfig config1 = new SessionConfig("parakeet", "int8", "cpu");
        SessionConfig config2 = new SessionConfig("hebrew", "int8", "cpu");

        assertTrue("Different packs should have different configs", !config1.pack.equals(config2.pack));
        assertEquals("Both can share same build", config1.build, config2.build);
    }

    // Test case 6: Execution provider is properly reported
    @Test
    public void testExecutionProviderReporting() {
        String[] providers = { "nnapi", "xnnpack", "cpu" };
        for (String provider : providers) {
            SessionConfig config = new SessionConfig("test", "fp32", provider);
            String reported = config.reportRequestedEP();
            assertNotNull("Provider should be reported", reported);
            assertEquals("Reported provider should match requested", provider, reported);
        }
    }

    // Test case: Invalid execution provider defaults gracefully
    @Test
    public void testInvalidExecutionProviderFallback() {
        SessionConfig config = new SessionConfig("test", "fp32", "invalid");
        assertEquals("Invalid provider should still be configurable", "invalid", config.reportRequestedEP());
    }
}
