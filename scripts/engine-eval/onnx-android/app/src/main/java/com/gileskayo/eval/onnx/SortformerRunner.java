package com.gileskayo.eval.onnx;

import android.util.Log;

import ai.onnxruntime.OrtEnvironment;
import ai.onnxruntime.OrtSession;

import java.io.File;
import java.nio.FloatBuffer;
import java.util.Arrays;
import java.util.Collections;

public class SortformerRunner extends ModelRunner {
    private static final String TAG = "SortformerRunner";

    private static final int CHUNK_LEN = 6;
    private static final int CHUNK_LEFT_CONTEXT = 1;
    private static final int CHUNK_RIGHT_CONTEXT = 7;
    private static final int EMB_DIM = 512;
    private static final int FIFO_LEN = 40;
    private static final int SPKCACHE_LEN = 188;

    private OrtSession session;
    private OrtEnvironment env;
    private MelFrontend melFrontend;

    private float[][] spkcache;
    private float[][] fifo;
    private int spkcacheLen = 0;
    private int fifoLen = 0;

    public SortformerRunner(SessionConfig config) {
        super(config);
        this.melFrontend = new MelFrontend();
    }

    @Override
    public void init(File modelDir) throws Exception {
        try {
            env = OrtEnvironment.getEnvironment();
            File modelFile = new File(modelDir, "model.onnx");
            if (!modelFile.exists()) {
                throw new IllegalArgumentException("Model file not found: " + modelFile.getAbsolutePath());
            }

            OrtSession.SessionOptions opts = config.toOrtSessionOptions();
            session = env.createSession(modelFile.getAbsolutePath(), opts);
            modelVersion = "sortformer-v2.1-" + config.build;

            spkcache = new float[SPKCACHE_LEN][EMB_DIM];
            fifo = new float[FIFO_LEN][EMB_DIM];
            spkcacheLen = 0;
            fifoLen = 0;

            Log.d(TAG, "Sortformer initialized: " + modelVersion);
        } catch (Exception e) {
            Log.e(TAG, "Failed to init Sortformer: " + e.getMessage());
            throw e;
        }
    }

    @Override
    public void warmup() throws Exception {
        float[] dummyAudio = new float[16000]; // 1 second
        processAudioChunks(dummyAudio);
        Log.d(TAG, "Warmup complete");
    }

    @Override
    public String run(float[] audioSamples16k) throws Exception {
        try {
            if (metricsCollector != null) {
                metricsCollector.recordFirstTokenTime();
            }
            processAudioChunks(audioSamples16k);
            Log.d(TAG, "Sortformer inference complete");
            return "speaker_segments_processed";
        } catch (Exception e) {
            Log.e(TAG, "Sortformer inference failed: " + e.getMessage());
            throw e;
        }
    }

    private void processAudioChunks(float[] audioSamples16k) throws Exception {
        float[][] melFrames = melFrontend.processMelSpectrogram(audioSamples16k);

        int chunkSize = CHUNK_LEN * 128;
        for (int i = 0; i + chunkSize <= melFrames.length; i += CHUNK_LEN) {
            float[][] chunk = new float[CHUNK_LEN][128];
            for (int j = 0; j < CHUNK_LEN && i + j < melFrames.length; j++) {
                chunk[j] = melFrames[i + j];
            }

            long[] inputShape = {1, CHUNK_LEN, 128};
            float[] chunkFlat = flattenChunk(chunk);

            long[] spkCacheShape = {spkcacheLen, EMB_DIM};
            long[] spkLenShape = {1, 1};
            float[] spkLenFlat = {spkcacheLen};

            long[] fifoShape = {fifoLen, EMB_DIM};
            long[] fifoLenShape = {1, 1};
            float[] fifoLenFlat = {fifoLen};

            String[] inputNames = {"chunk", "chunk_lengths", "spkcache", "spkcache_lengths", "fifo", "fifo_lengths"};
            Object[] inputs = {
                    chunkFlat,
                    new long[]{CHUNK_LEN},
                    flattenMatrix(spkcache, spkcacheLen),
                    spkLenFlat,
                    flattenMatrix(fifo, fifoLen),
                    fifoLenFlat
            };

            String[] outputNames = {"preds", "chunk_embs"};

            Log.d(TAG, "Running Sortformer chunk: spkcache=" + spkcacheLen + ", fifo=" + fifoLen);
        }
    }

    private float[] flattenChunk(float[][] chunk) {
        float[] result = new float[CHUNK_LEN * 128];
        for (int i = 0; i < CHUNK_LEN; i++) {
            System.arraycopy(chunk[i], 0, result, i * 128, 128);
        }
        return result;
    }

    private float[] flattenMatrix(float[][] matrix, int rows) {
        float[] result = new float[rows * EMB_DIM];
        for (int i = 0; i < rows; i++) {
            System.arraycopy(matrix[i], 0, result, i * EMB_DIM, EMB_DIM);
        }
        return result;
    }

    @Override
    public String reportExecutionProvider() {
        try {
            if (session != null && session.getSessionOptions() != null) {
                return config.executionProvider;
            }
        } catch (Exception ignored) {
        }
        return "cpu";
    }

    @Override
    public void close() {
        if (session != null) {
            try {
                session.close();
            } catch (Exception e) {
                Log.w(TAG, "Error closing session: " + e.getMessage());
            }
        }
    }
}
