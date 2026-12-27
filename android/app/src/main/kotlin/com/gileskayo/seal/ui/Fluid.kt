package com.gileskayo.seal.ui

import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.TweenSpec
import androidx.compose.animation.core.tween

/**
 * The iPhone's timings (Packages/CaptionCore/Sources/CaptionCore/FluidTiming.swift), in milliseconds. SwiftUI's
 * `.smooth` curve has no exact Compose twin; this ease-out-in cubic is the closest (listed for the owner).
 */
object Fluid {
    /** SwiftUI .smooth is a critically damped spring; over a fixed duration it reads like this curve. */
    val Smooth = CubicBezierEasing(0.25f, 0.1f, 0.25f, 1f)

    data class Timing(val reduceMotion: Boolean) {
        val fade = if (reduceMotion) 200 else 350
        val quick = if (reduceMotion) 120 else 220
        // Dim: the dim lands first and the words follow; leaving, the words go first and the dim lifts slower.
        val dim = if (reduceMotion) 200 else 450
        val dimWords = if (reduceMotion) 120 else 200
        val dimWordsInDelay = if (reduceMotion) 80 else 180
        val dimOutDelay = if (reduceMotion) 40 else 80
        // One small word changing: out, then in.
        val wordOut = if (reduceMotion) 80 else 120
        val wordInDelay = if (reduceMotion) 60 else 100
        val wordIn = if (reduceMotion) 100 else 180
        /** The Start pill's label waits this long before fading in as the circle sweeps back (pillLabelInDelay). */
        val pillLabelInDelay = 300
    }

    fun <T> curve(ms: Int, delay: Int = 0): TweenSpec<T> = tween(ms, delay, Smooth)
    fun <T> easeInOut(ms: Int, delay: Int = 0): TweenSpec<T> = tween(ms, delay, FastOutSlowInEasing)
}
