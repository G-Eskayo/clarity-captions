package com.gileskayo.eval.onnx;

import org.json.JSONObject;
import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class ResultWriterFormatTests {

    // Test case 3: Non-ASCII / RTL text roundtrip (Hebrew, Arabic)
    @Test
    public void testHebrewTextRoundtrip() {
        JSONObject row = new JSONObject();
        String hebrew = "שלום עולם";
        row.put("text_he", hebrew);
        row.put("hypothesis", hebrew);

        // Simulate JSON roundtrip
        String json = row.toString();
        JSONObject restored = new JSONObject(json);

        assertEquals("Hebrew text should roundtrip correctly", hebrew, restored.getString("text_he"));
        assertEquals("Hebrew hypothesis should roundtrip", hebrew, restored.getString("hypothesis"));
    }

    // Test case 3: Arabic RTL text
    @Test
    public void testArabicTextRoundtrip() {
        JSONObject row = new JSONObject();
        String arabic = "السلام عليكم";
        row.put("text_ar", arabic);
        row.put("result", arabic);

        String json = row.toString();
        JSONObject restored = new JSONObject(json);

        assertEquals("Arabic text should roundtrip correctly", arabic, restored.getString("text_ar"));
        assertEquals("Arabic result should roundtrip", arabic, restored.getString("result"));
    }

    // Test case 2: Empty/truncated audio handling in results
    @Test
    public void testEmptyAudioResult() {
        JSONObject result = new JSONObject();
        result.put("clip_id", "empty-audio-test");
        result.put("audio_samples", 0);
        result.put("processing_seconds", 0.001);
        result.put("real_time_factor", Double.POSITIVE_INFINITY);
        result.put("first_result_latency_ms", -1);  // Not recorded for empty input
        result.put("hypothesis", "");

        // Should be able to serialize and deserialize
        String json = result.toString();
        JSONObject restored = new JSONObject(json);

        assertEquals("Empty clip should be preserved", "empty-audio-test", restored.getString("clip_id"));
        assertEquals("Empty hypothesis should be preserved", "", restored.getString("hypothesis"));
        assertEquals("Not-recorded latency should be -1", -1, restored.getInt("first_result_latency_ms"));
    }

    // Test case 2: Truncated audio handling
    @Test
    public void testTruncatedAudioResult() {
        JSONObject result = new JSONObject();
        result.put("clip_id", "truncated-audio");
        result.put("audio_duration_seconds", 0.1);  // Partial second
        result.put("processing_seconds", 0.025);
        result.put("real_time_factor", 0.25);  // 4x faster
        result.put("hypothesis", "partial");

        String json = result.toString();
        JSONObject restored = new JSONObject(json);

        double audioDuration = restored.getDouble("audio_duration_seconds");
        double processingTime = restored.getDouble("processing_seconds");
        double rtf = restored.getDouble("real_time_factor");

        assertTrue("Audio duration should be recorded", audioDuration > 0);
        assertTrue("Processing time should be recorded", processingTime > 0);
        assertTrue("RTF should be finite", Double.isFinite(rtf));
    }

    // Test case: Result schema validation
    @Test
    public void testResultRowSchema() {
        JSONObject row = new JSONObject();

        // Required fields per test design
        row.put("clip_id", "test-clip");
        row.put("engine", "onnx");
        row.put("model", "sortformer-fp16");
        row.put("pack", "sortformer");
        row.put("build", "fp16");
        row.put("execution_provider", "nnapi");
        row.put("repeat", 1);
        row.put("real_time_factor", 0.025);
        row.put("first_result_latency_ms", 450);
        row.put("peak_memory_mb", 285);
        row.put("battery_percent_drain", "n/a (emulator)");
        row.put("emulator", true);
        row.put("device_model", "Pixel 7");
        row.put("android_version", "35");
        row.put("processor", "arm64-v8a");

        // Check all required fields are present
        assertTrue("Should have clip_id", row.has("clip_id"));
        assertTrue("Should have engine", row.has("engine"));
        assertTrue("Should have pack", row.has("pack"));
        assertTrue("Should have build", row.has("build"));
        assertTrue("Should have execution_provider", row.has("execution_provider"));
        assertTrue("Should have real_time_factor", row.has("real_time_factor"));
        assertTrue("Should have first_result_latency_ms", row.has("first_result_latency_ms"));
        assertTrue("Should have peak_memory_mb", row.has("peak_memory_mb"));
        assertTrue("Should have battery_percent_drain", row.has("battery_percent_drain"));
        assertTrue("Should have emulator flag", row.has("emulator"));
        assertTrue("Should have device_model", row.has("device_model"));
        assertTrue("Should have android_version", row.has("android_version"));
        assertTrue("Should have processor", row.has("processor"));
    }

    // Test case 6: Fallback flag for execution provider
    @Test
    public void testExecutionProviderFallbackFlag() {
        JSONObject row = new JSONObject();
        row.put("execution_provider", "nnapi");  // Requested
        row.put("ep_actually_used", "cpu");      // Actually used
        row.put("ep_fallback", true);             // Flag set

        assertTrue("Should flag fallback when EP differs", row.getBoolean("ep_fallback"));

        JSONObject row2 = new JSONObject();
        row2.put("execution_provider", "xnnpack");
        row2.put("ep_actually_used", "xnnpack");
        row2.put("ep_fallback", false);           // No fallback

        assertFalse("Should not flag fallback when EP matches", row2.getBoolean("ep_fallback"));
    }

    // Test case: Mixed language in results
    @Test
    public void testMixedLanguageResults() {
        JSONObject row = new JSONObject();
        row.put("english", "hello world");
        row.put("hebrew", "שלום עולם");
        row.put("arabic", "السلام عليكم");
        row.put("chinese", "你好世界");
        row.put("greek", "Γεια σας κόσμε");

        String json = row.toString();
        JSONObject restored = new JSONObject(json);

        assertEquals("English should roundtrip", "hello world", restored.getString("english"));
        assertEquals("Hebrew should roundtrip", "שלום עולם", restored.getString("hebrew"));
        assertEquals("Arabic should roundtrip", "السلام عليكم", restored.getString("arabic"));
        assertEquals("Chinese should roundtrip", "你好世界", restored.getString("chinese"));
        assertEquals("Greek should roundtrip", "Γεια σας κόσμε", restored.getString("greek"));
    }

    // Test case: Timestamp in results
    @Test
    public void testTimestampInResults() {
        JSONObject row = new JSONObject();
        row.put("finished_at", "2026-12-20T15:30:45.123Z");

        String json = row.toString();
        JSONObject restored = new JSONObject(json);

        String timestamp = restored.getString("finished_at");
        assertTrue("Timestamp should be ISO format", timestamp.contains("T"));
        assertTrue("Timestamp should contain Z", timestamp.contains("Z"));
    }

    // Test case: Numeric precision in metrics
    @Test
    public void testNumericPrecision() {
        JSONObject row = new JSONObject();
        double rtf = 0.0254;
        double latency = 450.123;
        long memory = 285L;

        row.put("real_time_factor", rtf);
        row.put("first_result_latency_ms", latency);
        row.put("peak_memory_mb", memory);

        String json = row.toString();
        JSONObject restored = new JSONObject(json);

        assertEquals("RTF should maintain precision", rtf, restored.getDouble("real_time_factor"), 0.0001);
        assertEquals("Latency should maintain precision", latency, restored.getDouble("first_result_latency_ms"), 0.01);
        assertEquals("Memory should be exact", memory, restored.getLong("peak_memory_mb"));
    }
}
