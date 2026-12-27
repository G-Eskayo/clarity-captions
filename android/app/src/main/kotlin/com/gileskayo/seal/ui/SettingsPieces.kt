package com.gileskayo.seal.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.gileskayo.seal.R
import com.gileskayo.seal.model.CaptionFont
import com.gileskayo.seal.model.Look

/** The iPhone's small Settings colours (SettingsPage.muted / rule / softFill, OneScreenPieces.mutedColor / ThinRule). */
fun Look.mutedColor(): Color = Color(if (background.isDark) 0xFFB9B3A6 else 0xFF56625F)
fun Look.rule(): Color = if (background.isDark) Color(236, 230, 217).copy(alpha = 0.16f) else Color(20, 20, 25).copy(alpha = 0.12f)
fun Look.softFill(): Color = if (background.isDark) Color(236, 230, 217).copy(alpha = 0.10f) else Color(20, 20, 25).copy(alpha = 0.07f)

/** SwiftUI's text styles at the default size (Apple's published points), as sp so Android's font size scales them. */
object Type {
    val heavy = FontWeight.ExtraBold      // SwiftUI .heavy is 800
    fun style(size: Float, weight: FontWeight = FontWeight.Normal, color: Color = Color.Unspecified, family: FontFamily? = null) =
        TextStyle(fontSize = size.sp, fontWeight = weight, color = color, fontFamily = family)
    const val BODY = 17f; const val HEADLINE = 17f; const val SUBHEADLINE = 15f; const val FOOTNOTE = 13f; const val TITLE3 = 20f

    /** The language list's detail line ("עברית · Downloads once"): measured 7 pt taller on the iPhone than the font's own
     *  line (65 pt rows against 58), as its leading direction mark puts the line in a taller fallback font. Centred, and
     *  not trimmed, which Compose does to a paragraph's first and last line by default. */
    fun detailLine(color: Color) = style(SUBHEADLINE, color = color).copy(lineHeight = 24.5.sp,
        lineHeightStyle = androidx.compose.ui.text.style.LineHeightStyle(
            androidx.compose.ui.text.style.LineHeightStyle.Alignment.Center, androidx.compose.ui.text.style.LineHeightStyle.Trim.None))
}

/** SF Symbols' "checkmark" at .heavy: a short and a long stroke with round ends, in the gear's colour. Material's
 *  check is thin next to it. */
@Composable
fun HeavyCheck(color: Color, sizeSp: Float, modifier: Modifier = Modifier) {
    val d = with(androidx.compose.ui.platform.LocalDensity.current) { sizeSp.sp.toDp() }
    androidx.compose.foundation.Canvas(modifier.size(d * 1.05f, d)) {
        val w = size.width; val h = size.height
        val path = androidx.compose.ui.graphics.Path().apply {
            moveTo(w * 0.10f, h * 0.55f); lineTo(w * 0.38f, h * 0.85f); lineTo(w * 0.92f, h * 0.12f)
        }
        drawPath(path, color, style = androidx.compose.ui.graphics.drawscope.Stroke(width = h * 0.17f,
            cap = androidx.compose.ui.graphics.StrokeCap.Round, join = androidx.compose.ui.graphics.StrokeJoin.Round))
    }
}

/** Atkinson Hyperlegible, bundled like the iPhone's (SIL Open Font License). */
val AtkinsonHyperlegible = FontFamily(
    Font(R.font.atkinson_hyperlegible_regular, FontWeight.Normal, FontStyle.Normal),
    Font(R.font.atkinson_hyperlegible_italic, FontWeight.Normal, FontStyle.Italic),
)

/**
 * The six letterings on Android. OpenDyslexic and Atkinson Hyperlegible are the iPhone's own files. The other four are
 * Apple's system designs, which can't ship on Android: Standard is Android's sans-serif (Roboto), Serif its serif
 * (Noto Serif), Typewriter its monospace, and Rounded has no system match yet (owner's decision; Roboto until then).
 */
fun CaptionFont.family(): FontFamily = when (this) {
    CaptionFont.OPEN_DYSLEXIC -> OpenDyslexic
    CaptionFont.ATKINSON -> AtkinsonHyperlegible
    CaptionFont.STANDARD, CaptionFont.ROUNDED -> FontFamily.SansSerif
    CaptionFont.SERIF -> FontFamily.Serif
    CaptionFont.TYPEWRITER -> FontFamily.Monospace
}

/** One thin line between rows or sections (the only separator round 2 allows). */
@Composable
fun ThinRule(look: Look, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(1.dp).background(look.rule()))
}

/** A page's top row (PageHeader): "‹ Settings" in the gear's colour on the left, the title centred. No bar. */
@Composable
fun PageHeader(look: Look, title: String, backTitle: String, onBack: () -> Unit) {
    Box(Modifier.fillMaxWidth().heightIn(min = 44.dp), contentAlignment = Alignment.Center) {
        BasicText(title, Modifier.padding(horizontal = 96.dp).semantics { heading() },
            style = Type.style(Type.TITLE3, Type.heavy, look.text.color()).copy(textAlign = TextAlign.Center),
            maxLines = 1, overflow = TextOverflow.Ellipsis)
        Box(Modifier.align(Alignment.CenterStart).heightIn(min = 44.dp)
            .clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Button, onClick = onBack)
            .semantics { contentDescription = "Back to $backTitle" }, contentAlignment = Alignment.CenterStart) {
            BasicText("‹ $backTitle", style = Type.style(Type.BODY, FontWeight.Bold, look.gear.color()))
        }
    }
}

/** A choice pill ("5 min", "On", "Ћирилица"): the text colour filled when chosen, a soft fill when not. */
@Composable
fun Pill(look: Look, title: String, selected: Boolean, label: String, horizontal: Dp = 14.dp, enabled: Boolean = true, onClick: () -> Unit) {
    Box(Modifier.background(if (selected) look.text.color() else look.softFill(), RoundedCornerShape(16.dp))
        .clickable(remember { MutableInteractionSource() }, indication = null, enabled = enabled, role = Role.Button, onClick = onClick)
        .semantics { contentDescription = label }
        .padding(vertical = 9.dp, horizontal = horizontal)) {
        BasicText(title, style = Type.style(15f, FontWeight.Bold, if (selected) look.background.color() else look.text.color()), maxLines = 1, softWrap = false)
    }
}

/**
 * ViewThatFits(in: .horizontal) { HStack; VStack }: the children side by side when they fit at their own width,
 * else stacked, each at its own width. Used for the pill rows, which must never squeeze a word.
 */
@Composable
fun RowOrColumn(spacing: Dp, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Layout(content, modifier) { measurables, constraints ->
        val gap = spacing.roundToPx()
        val loose = Constraints(maxWidth = Constraints.Infinity, maxHeight = constraints.maxHeight)
        val placeables = measurables.map { it.measure(loose) }
        val rowWidth = placeables.sumOf { it.width } + gap * (placeables.size - 1).coerceAtLeast(0)
        if (rowWidth <= constraints.maxWidth) {
            val h = placeables.maxOfOrNull { it.height } ?: 0
            layout(rowWidth, h) {
                var x = 0
                placeables.forEach { it.placeRelative(x, (h - it.height) / 2); x += it.width + gap }
            }
        } else {
            val w = minOf(constraints.maxWidth, placeables.maxOfOrNull { it.width } ?: 0)
            val h = placeables.sumOf { it.height } + gap * (placeables.size - 1).coerceAtLeast(0)
            layout(w, h) {
                var y = 0
                placeables.forEach { it.placeRelative(0, y); y += it.height + gap }
            }
        }
    }
}
