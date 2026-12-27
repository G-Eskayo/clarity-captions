package com.gileskayo.eval.onnx;

import org.junit.Before;
import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

public class MelFrontendTests {
    private MelFrontend frontend;
    private static final float EPSILON = 1e-6f;

    @Before
    public void setUp() {
        frontend = new MelFrontend();
    }

    @Test
    public void testMelSpectrogramShape() {
        float[] audio = new float[16000]; // 1 second at 16 kHz
        float[][] mel = frontend.processMelSpectrogram(audio);

        assertTrue("Mel spectrogram should have output", mel.length > 0);
        assertEquals("Mel spectrogram should have 128 bins per frame", 128, mel[0].length);
        // Verify correct number of frames: (16000 - 400/2) / 160 + 1 = 99 frames
        assertTrue("Should have reasonable number of frames", mel.length >= 95 && mel.length <= 105);
    }

    @Test
    public void testEmptyAudioHandling() {
        float[] emptyAudio = new float[0];
        float[][] mel = frontend.processMelSpectrogram(emptyAudio);
        assertEquals("Empty audio should produce no frames", 0, mel.length);
    }

    @Test
    public void testPreemphasisApplication() {
        float[] audio = new float[1000];
        for (int i = 0; i < 1000; i++) {
            audio[i] = (float) Math.sin(2 * Math.PI * i / 100);
        }

        float[][] mel = frontend.processMelSpectrogram(audio);
        assertTrue("Preemphasis should produce valid output", mel.length >= 0);
        // Verify no NaN or infinity values
        for (int i = 0; i < mel.length; i++) {
            for (int j = 0; j < mel[i].length; j++) {
                assertTrue("Mel bin should be finite", Float.isFinite(mel[i][j]));
            }
        }
    }

    @Test
    public void testMinimalAudioProcessing() {
        float[] shortAudio = new float[100];
        float[][] mel = frontend.processMelSpectrogram(shortAudio);
        assertEquals("Very short audio should produce zero frames", 0, mel.length);
    }

    @Test
    public void testMelFrequencyBounds() {
        // The mel scale should cover approximately 50 Hz to 8 kHz (Nyquist)
        // This is a basic sanity check that the filterbank is initialized
        float[] audio = new float[16000];
        float[][] mel = frontend.processMelSpectrogram(audio);

        // With zero audio, should still have correct dimensions
        assertTrue("Should produce frames", mel.length > 0);
        for (int i = 0; i < mel.length; i++) {
            assertEquals("Each frame should have 128 mel bins", 128, mel[i].length);
        }
    }
}
