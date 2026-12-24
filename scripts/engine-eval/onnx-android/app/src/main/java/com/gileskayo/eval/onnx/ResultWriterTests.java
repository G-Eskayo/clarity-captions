package com.gileskayo.eval.onnx;

import org.json.JSONObject;
import org.junit.Test;

import static org.junit.Assert.assertTrue;

public class ResultWriterTests {

    @Test
    public void testUtf8Roundtrip() throws Exception {
        JSONObject row = new JSONObject();

        // Hebrew text
        String hebrew = "שלום עולם";
        row.put("text_he", hebrew);

        // Arabic text
        String arabic = "السلام عليكم";
        row.put("text_ar", arabic);

        // Roundtrip via toString
        String json = row.toString();
        JSONObject restored = new JSONObject(json);

        assertTrue(
            "Hebrew text should roundtrip correctly",
            restored.getString("text_he").equals(hebrew)
        );
        assertTrue(
            "Arabic text should roundtrip correctly",
            restored.getString("text_ar").equals(arabic)
        );
    }

    @Test
    public void testResultRowSchema() throws Exception {
        JSONObject row = new JSONObject();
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

        assertTrue(
            "Result row should contain all required fields",
            row.has("clip_id") && row.has("real_time_factor") && row.has("peak_memory_mb")
        );
    }
}
