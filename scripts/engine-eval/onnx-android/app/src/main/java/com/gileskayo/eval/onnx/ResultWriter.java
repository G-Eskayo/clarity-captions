package com.gileskayo.eval.onnx;

import android.util.Log;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.io.Writer;
import java.nio.charset.StandardCharsets;
import java.util.HashSet;
import java.util.Set;

public class ResultWriter {
    private static final String TAG = "ResultWriter";
    private final File resultsFile;
    private final Set<String> alreadyWritten = new HashSet<>();

    public ResultWriter(File resultsFile) throws Exception {
        this.resultsFile = resultsFile;
        resultsFile.getParentFile().mkdirs();

        if (resultsFile.exists()) {
            try (BufferedReader r = new BufferedReader(
                    new InputStreamReader(new FileInputStream(resultsFile), StandardCharsets.UTF_8))) {
                String line;
                while ((line = r.readLine()) != null) {
                    if (line.trim().isEmpty()) continue;
                    try {
                        JSONObject row = new JSONObject(line);
                        String id = row.getString("clip_id") + "#" + row.getInt("repeat");
                        alreadyWritten.add(id);
                    } catch (Exception ignored) {
                    }
                }
            }
        }
    }

    public synchronized void write(JSONObject row) throws Exception {
        String id = row.getString("clip_id") + "#" + row.getInt("repeat");
        if (alreadyWritten.contains(id)) {
            Log.d(TAG, "Skipping already-written row: " + id);
            return;
        }

        try (Writer out = new OutputStreamWriter(
                new FileOutputStream(resultsFile, true), StandardCharsets.UTF_8)) {
            if (resultsFile.length() > 0) {
                out.write("\n");
            }
            out.write(row.toString());
            out.flush();
        }

        alreadyWritten.add(id);
        Log.d(TAG, "Wrote result: " + id);
    }

    public void writeAll(JSONObject... rows) throws Exception {
        for (JSONObject row : rows) {
            write(row);
        }
    }
}
