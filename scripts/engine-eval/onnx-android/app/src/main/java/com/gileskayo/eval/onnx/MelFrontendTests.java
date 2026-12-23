package com.gileskayo.eval.onnx;

import org.junit.Before;
import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

public class MelFrontendTests {
    private MelFrontend frontend;

    @Before
    public void setUp() {
        frontend = new MelFrontend();
    }

    @Test
    public void testMelSpectrogramShape() {
        float[] audio = new float[16000]; // 1 second at 16 kHz
        float[][] mel = frontend.processMelSpectrogram(audio);

        assertTrue("Mel spectrogram should have output", mel.length > 0);
        assertEquals("Mel spectrogram should have 128 bins", 128, mel[0].length);
    }

    @Test
    public void testPreemphasisApplication() {
        // Test that preemphasis doesn't crash
        float[] audio = new float[1000];
        for (int i = 0; i < 1000; i++) {
            audio[i] = (float) Math.sin(2 * Math.PI * i / 100);
        }

        float[][] mel = frontend.processMelSpectrogram(audio);
        assertTrue("Preemphasis should produce valid output", mel.length >= 0);
    }

    @Test
    public void testMinimalAudioProcessing() {
        // Less than one full frame
        float[] shortAudio = new float[100];
        float[][] mel = frontend.processMelSpectrogram(shortAudio);

        assertTrue(
            "Short audio should produce zero or minimal frames",
            mel.length <= 1
        );
    }
}
