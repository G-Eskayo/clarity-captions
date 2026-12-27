package com.gileskayo.seal.model

import kotlin.math.pow
import kotlin.math.sqrt

/**
 * The iPhone's looks, number for number (Packages/CaptionCore/Sources/CaptionCore/CaptionStyle.swift): the same
 * colours, the same contrast rules. Pure Kotlin so the JVM tests check them against the Swift values.
 */
data class Rgba(val r: Double, val g: Double, val b: Double, val a: Double = 1.0) {
    /** WCAG relative luminance. */
    val luminance: Double get() {
        fun lin(c: Double) = if (c <= 0.03928) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }
    val isDark: Boolean get() = luminance < 0.4

    /** The flat lip under the Start pill: a dark fill gets a lighter lip, a light fill a darker one, both by 28%. */
    val gummyLip: Rgba get() {
        val amount = 0.28
        fun shift(v: Double) = if (luminance < 0.25) v + (1 - v) * amount else v * (1 - amount)
        return Rgba(shift(r), shift(g), shift(b), a)
    }

    fun composited(over: Rgba): Rgba {
        val bg = over
        val outA = a + bg.a * (1 - a)
        if (outA == 0.0) return Rgba(0.0, 0.0, 0.0, 0.0)
        return Rgba((r * a + bg.r * bg.a * (1 - a)) / outA, (g * a + bg.g * bg.a * (1 - a)) / outA,
            (b * a + bg.b * bg.a * (1 - a)) / outA, outA)
    }

    fun withAlpha(alpha: Double) = copy(a = alpha)

    /** 0xAARRGGBB, for Compose's Color(Long). */
    fun argb(): Long {
        fun c(v: Double) = (v.coerceIn(0.0, 1.0) * 255 + 0.5).toLong()
        return (c(a) shl 24) or (c(r) shl 16) or (c(g) shl 8) or c(b)
    }

    companion object {
        fun hex(s: String): Rgba {
            val d = s.removePrefix("#")
            require(d.length == 6) { "bad hex colour $s" }
            val v = d.toLong(16)
            return Rgba(((v shr 16) and 0xFF) / 255.0, ((v shr 8) and 0xFF) / 255.0, (v and 0xFF) / 255.0)
        }

        fun contrast(x: Rgba, y: Rgba): Double {
            val hi = maxOf(x.luminance, y.luminance); val lo = minOf(x.luminance, y.luminance)
            return (hi + 0.05) / (lo + 0.05)
        }
    }

    fun distance(o: Rgba) = sqrt((r - o.r).pow(2) + (g - o.g).pow(2) + (b - o.b).pow(2))
}

/** A theme: CaptionPreset.all, same ids, names and colours. */
data class Look(
    val id: String, val name: String, val background: Rgba, val text: Rgba, val gear: Rgba,
    val speakers: List<Rgba>, val saved: Rgba,
) {
    /**
     * How faint words still being heard are drawn: CaptionLine.volatileOpacity (0.6), raised a step at a time until
     * they reach 4.5:1 against the background (CaptionStyle.volatileOpacity).
     */
    val volatileOpacity: Double get() {
        var o = VOLATILE_OPACITY
        while (o < 1 && Rgba.contrast(text.withAlpha(o).composited(over = background), background) < 4.5) o = minOf(1.0, o + 0.01)
        return o
    }

    companion object {
        const val VOLATILE_OPACITY = 0.6
        private fun look(id: String, name: String, bg: String, text: String, gear: String, sp: List<String>, saved: String) =
            Look(id, name, Rgba.hex(bg), Rgba.hex(text), Rgba.hex(gear), sp.map(Rgba::hex), Rgba.hex(saved))

        /** Three light, then three dark (CaptionPreset.all). */
        val all = listOf(
            look("paper", "Paper", "#FAF5E6", "#141419", "#14514B", listOf("#14514B", "#7A350C"), "#12512F"),
            look("seaglass", "Sea Glass", "#DCEFEA", "#0D2F2C", "#0B4842", listOf("#0B4842", "#6E2E0A"), "#12512F"),
            look("peach", "Peach", "#FBE8D2", "#2B1A10", "#6E2E0A", listOf("#0B4842", "#6E2E0A"), "#12512F"),
            look("charcoal", "Charcoal", "#2B2D31", "#ECE6D9", "#E2D9C6", listOf("#93DCD1", "#F2C994"), "#9BE3B4"),
            look("night", "Night", "#1D2536", "#E9E3D5", "#C9D6F2", listOf("#93DCD1", "#F2C994"), "#9BE3B4"),
            look("harbor", "Harbor", "#173331", "#ECE4D3", "#F2DDB5", listOf("#A3E3D9", "#F2C994"), "#A6E8BC"),
        )

        /** A new install starts on Paper (owner's answer on #105). */
        val standard: Look get() = named("paper")

        fun named(id: String): Look = all.first { it.id == id }
        fun namedOrNull(id: String?): Look? = all.firstOrNull { it.id == id }
    }
}

/** The red of the Stop circle (MorphingControl.stopRed). */
val StopRed = Rgba(0.80, 0.12, 0.12)
