package com.gileskayo.seal.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** The looks must be the iPhone's, number for number, and keep its contrast promises. */
class LookTest {
    @Test fun sameSixThemesAsTheIPhoneInTheSameOrder() {
        assertEquals(listOf("paper", "seaglass", "peach", "charcoal", "night", "harbor"), Look.all.map { it.id })
        assertEquals("paper", Look.standard.id)
    }

    @Test fun paperAndHarborColoursAreExactlyCaptionPresets() {
        val p = Look.named("paper"); val h = Look.named("harbor")
        assertEquals(0xFFFAF5E6, p.background.argb()); assertEquals(0xFF141419, p.text.argb()); assertEquals(0xFF14514B, p.gear.argb())
        assertEquals(0xFF173331, h.background.argb()); assertEquals(0xFFECE4D3, h.text.argb()); assertEquals(0xFFF2DDB5, h.gear.argb())
        assertEquals(listOf(0xFFA3E3D9, 0xFFF2C994), h.speakers.map { it.argb() })
    }

    @Test fun everyThemeTextIsAtLeastAAA() {
        for (l in Look.all) assertTrue("${l.id} text", Rgba.contrast(l.text, l.background) >= 7.0)
    }

    @Test fun wordsStillBeingHeardStayAtLeast4point5to1() {
        for (l in Look.all) {
            val o = l.volatileOpacity
            assertTrue(o in 0.6..1.0)
            val shown = l.text.copy(a = o).composited(over = l.background)
            assertTrue("${l.id} volatile $o", Rgba.contrast(shown, l.background) >= 4.5)
        }
    }

    @Test fun volatileOpacityIsRaisedOnlyAsFarAsNeeded() {
        for (l in Look.all) {
            val o = l.volatileOpacity
            if (o > Look.VOLATILE_OPACITY + 1e-9) {
                val below = l.text.copy(a = o - 0.01).composited(over = l.background)
                assertTrue("${l.id}: one step lower would already pass", Rgba.contrast(below, l.background) < 4.5)
            }
        }
    }

    @Test fun lipIsDarkerUnderALightFillAndLighterUnderADarkOne() {
        val paperFill = Look.named("paper").text      // dark pill on Paper
        assertTrue(paperFill.gummyLip.luminance > paperFill.luminance)
        val harborFill = Look.named("harbor").text    // light pill on Harbor
        assertTrue(harborFill.gummyLip.luminance < harborFill.luminance)
    }

    @Test(expected = IllegalArgumentException::class) fun aBadHexIsRefused() { Rgba.hex("#12345") }
}
