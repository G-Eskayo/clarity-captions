package com.gileskayo.eval.onnx;

import android.util.Log;

import java.util.Arrays;

public class MelFrontend {
    private static final String TAG = "MelFrontend";

    private static final int N_FFT = 512;
    private static final int WIN = 400;
    private static final int HOP = 160;
    private static final int N_MELS = 128;
    private static final int SR = 16000;
    private static final float PREEMPH = 0.97f;
    private static final float LOG_FLOOR = (float) Math.pow(2.0, -24);

    private float[] hannWindow;
    private float[][] melFilterbank;

    public MelFrontend() {
        initHannWindow();
        initMelFilterbank();
    }

    private void initHannWindow() {
        hannWindow = new float[WIN];
        for (int i = 0; i < WIN; i++) {
            hannWindow[i] = (float) (0.5 * (1.0 - Math.cos(2.0 * Math.PI * i / (WIN - 1))));
        }
    }

    private void initMelFilterbank() {
        try {
            float[] melPoints = new float[N_MELS + 2];
            float[] hertzPoints = getHertzPoints(N_MELS);
            for (int i = 0; i < N_MELS + 2; i++) {
                melPoints[i] = hertzPoints[i];
            }

            int numBins = N_FFT / 2 + 1;
            melFilterbank = new float[N_MELS][numBins];

            for (int m = 0; m < N_MELS; m++) {
                float l = melPoints[m];
                float c = melPoints[m + 1];
                float r = melPoints[m + 2];
                float norm = 2.0f / (r - l);

                for (int k = 0; k < numBins; k++) {
                    float freqHz = k * SR / (float) N_FFT;
                    if (freqHz >= l && freqHz < c) {
                        melFilterbank[m][k] = norm * (freqHz - l) / (c - l);
                    } else if (freqHz >= c && freqHz <= r) {
                        melFilterbank[m][k] = norm * (r - freqHz) / (r - c);
                    }
                }
            }
            Log.d(TAG, "Mel filterbank initialized: " + N_MELS + " bins x " + numBins + " FFT bins");
        } catch (Exception e) {
            Log.e(TAG, "Failed to init mel filterbank: " + e.getMessage());
        }
    }

    private float[] getHertzPoints(int numMels) {
        float minHz = 50.0f;
        float maxHz = SR / 2.0f; // Nyquist frequency = 8000 Hz
        float minMel = hzToMel(minHz);
        float maxMel = hzToMel(maxHz);

        float[] points = new float[numMels + 2];
        for (int i = 0; i < numMels + 2; i++) {
            float mel = minMel + (i * (maxMel - minMel) / (numMels + 1));
            points[i] = melToHz(mel);
        }
        return points;
    }

    private static float hzToMel(float hz) {
        return 2595.0f * (float) Math.log10(1.0f + hz / 700.0f);
    }

    private static float melToHz(float mel) {
        return 700.0f * ((float) Math.pow(10.0f, mel / 2595.0f) - 1.0f);
    }

    public float[][] processMelSpectrogram(float[] audioSamples16k) {
        int numFrames = availableMelFrames(audioSamples16k.length);
        if (numFrames <= 0) {
            Log.w(TAG, "Not enough samples for mel processing: " + audioSamples16k.length);
            return new float[0][N_MELS];
        }

        float[] preemphasisSamples = applyPreemphasis(audioSamples16k);
        float[][] melFrames = new float[numFrames][N_MELS];

        for (int frameIdx = 0; frameIdx < numFrames; frameIdx++) {
            int startSample = frameIdx * HOP;
            float[] window = extractAndWindowFrame(preemphasisSamples, startSample);
            float[] spectrum = computePowerSpectrum(window);
            float[] melFrame = applyMelFilterbank(spectrum);
            melFrames[frameIdx] = melFrame;
        }

        return melFrames;
    }

    private int availableMelFrames(int numSamples) {
        return numSamples < WIN / 2 ? 0 : (numSamples - WIN / 2) / HOP + 1;
    }

    private float[] applyPreemphasis(float[] samples) {
        float[] result = new float[samples.length];
        result[0] = samples[0];
        for (int i = 1; i < samples.length; i++) {
            result[i] = samples[i] - PREEMPH * samples[i - 1];
        }
        return result;
    }

    private float[] extractAndWindowFrame(float[] samples, int startIdx) {
        float[] frame = new float[N_FFT];
        int windowStart = startIdx - WIN / 2;
        int windowCenter = startIdx;

        for (int i = 0; i < N_FFT; i++) {
            int sampleIdx = windowStart + i;
            float sample = 0;

            // Calculate which position in the window this FFT slot corresponds to
            int windowPos = i - (windowCenter - windowStart);

            // Apply window and zero-padding
            if (windowPos >= 0 && windowPos < WIN && sampleIdx >= 0 && sampleIdx < samples.length) {
                sample = samples[sampleIdx] * hannWindow[windowPos];
            } else {
                sample = 0;
            }

            frame[i] = sample;
        }

        return frame;
    }

    private float[] computePowerSpectrum(float[] frame) {
        float[] magnitude = new float[N_FFT / 2 + 1];
        float[] real = new float[N_FFT];
        float[] imag = new float[N_FFT];
        System.arraycopy(frame, 0, real, 0, N_FFT);

        fft(real, imag);

        for (int k = 0; k <= N_FFT / 2; k++) {
            float re = real[k];
            float im = imag[k];
            magnitude[k] = re * re + im * im;
        }

        return magnitude;
    }

    private void fft(float[] real, float[] imag) {
        int N = real.length;
        if (N <= 1) return;

        int levels = 31 - Integer.numberOfLeadingZeros(N);

        for (int i = 0; i < N; i++) {
            int j = Integer.reverse(i) >>> (32 - levels);
            if (i < j) {
                float tr = real[i];
                float ti = imag[i];
                real[i] = real[j];
                imag[i] = imag[j];
                real[j] = tr;
                imag[j] = ti;
            }
        }

        for (int s = 1; s <= levels; s++) {
            int m = 1 << s;
            float wr = (float) Math.cos(2 * Math.PI / m);
            float wi = (float) -Math.sin(2 * Math.PI / m);

            for (int k = 0; k < N; k += m) {
                float wir = 1;
                float wii = 0;
                for (int j = 0; j < m / 2; j++) {
                    int t = k + j;
                    int u = k + j + m / 2;
                    float tr = wir * real[u] - wii * imag[u];
                    float ti = wir * imag[u] + wii * real[u];
                    real[u] = real[t] - tr;
                    imag[u] = imag[t] - ti;
                    real[t] = real[t] + tr;
                    imag[t] = imag[t] + ti;

                    float temp = wir * wr - wii * wi;
                    wii = wir * wi + wii * wr;
                    wir = temp;
                }
            }
        }
    }

    private float[] applyMelFilterbank(float[] spectrum) {
        float[] result = new float[N_MELS];
        for (int m = 0; m < N_MELS; m++) {
            float sum = 0;
            for (int k = 0; k < spectrum.length; k++) {
                sum += melFilterbank[m][k] * spectrum[k];
            }
            result[m] = (float) Math.log(Math.max(sum, LOG_FLOOR));
        }
        return result;
    }
}
