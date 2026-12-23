package com.gileskayo.eval.onnx;

import android.app.ActivityManager;
import android.content.Context;
import android.os.Debug;
import android.util.Log;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.FileReader;
import java.io.IOException;

public class MetricsCollector {
    private static final String TAG = "MetricsCollector";

    private long wallClockStart;
    private long nanoStart;
    private long peakRssBytes = 0;
    private long firstTokenNano = -1;

    public void startTiming() {
        wallClockStart = System.currentTimeMillis();
        nanoStart = System.nanoTime();
        peakRssBytes = getRssBytes();
    }

    private long getRssBytes() {
        try {
            BufferedReader reader = new BufferedReader(new FileReader("/proc/self/status"));
            String line;
            while ((line = reader.readLine()) != null) {
                if (line.startsWith("VmRSS:")) {
                    reader.close();
                    long kbytes = Long.parseLong(line.split("\\s+")[1]);
                    return kbytes * 1024;
                }
            }
            reader.close();
        } catch (IOException e) {
            Log.w(TAG, "Failed to read RSS from /proc/self/status: " + e.getMessage());
        }
        return 0;
    }

    public void recordFirstTokenTime() {
        if (firstTokenNano < 0) {
            firstTokenNano = System.nanoTime();
        }
    }

    public void updatePeakMemory() {
        long current = getRssBytes();
        if (current > peakRssBytes) {
            peakRssBytes = current;
        }
    }

    public JSONObject buildMetrics(String clipId, int repeat, double audioDurationSeconds,
                                    String pack, String build, String executionProvider,
                                    String hypothesis, boolean emulator, String deviceModel,
                                    String androidVersion, String processor, String actualEP) throws Exception {
        long nanoEnd = System.nanoTime();
        double processingSeconds = (nanoEnd - nanoStart) / 1_000_000_000.0;
        double rtf = processingSeconds / audioDurationSeconds;

        double firstLatencyMs = -1;
        if (firstTokenNano > 0) {
            firstLatencyMs = (firstTokenNano - nanoStart) / 1_000_000.0;
        }

        long peakMemoryMB = peakRssBytes / (1024 * 1024);
        String batteryStatus = emulator ? "n/a (emulator)" : "pending";

        JSONObject result = new JSONObject();
        result.put("clip_id", clipId);
        result.put("engine", "onnx");
        result.put("model", pack + "-" + build);
        result.put("pack", pack);
        result.put("build", build);
        result.put("execution_provider", executionProvider);
        result.put("repeat", repeat);
        result.put("real_time_factor", rtf);
        result.put("first_result_latency_ms", firstLatencyMs);
        result.put("peak_memory_mb", peakMemoryMB);
        result.put("battery_percent_drain", batteryStatus);
        result.put("emulator", emulator);
        result.put("device_model", deviceModel);
        result.put("android_version", androidVersion);
        result.put("processor", processor);
        result.put("ep_actually_used", actualEP);
        result.put("ep_fallback", !actualEP.equals(executionProvider));
        result.put("processing_seconds", processingSeconds);
        result.put("hypothesis", hypothesis);
        result.put("finished_at", java.time.Instant.now().toString());

        return result;
    }
}
