package com.gileskayo.seal.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.LinearOutSlowInEasing
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.InlineTextContent
import androidx.compose.foundation.text.appendInlineContent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.Placeholder
import androidx.compose.ui.text.PlaceholderVerticalAlign
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import com.gileskayo.seal.model.CaptionAlphabet
import com.gileskayo.seal.model.CaptionStyle
import com.gileskayo.seal.model.ControlAction
import com.gileskayo.seal.model.FaceToFaceEntry
import com.gileskayo.seal.model.FaceToFaceHalf
import com.gileskayo.seal.model.PrimaryControl
import com.gileskayo.seal.model.SaidFold

/** One half of the split as the screen draws it. */
data class FaceToFaceHalfUi(
    val entries: List<FaceToFaceEntry>,
    /** The half's language, named in itself ("Español"); empty before it picks. */
    val language: String,
    val alphabet: CaptionAlphabet,
    /** The stacked list of languages while the half picks (or picks again); null once it has picked. */
    val choices: List<String>?,
    /** What the half says is happening ("Tap your language to start", "Listening"). */
    val status: String,
)

/** What the face-to-face split draws (#443). */
data class FaceToFaceUi(
    val style: CaptionStyle,
    val owner: FaceToFaceHalfUi,
    val partner: FaceToFaceHalfUi,
    /** Her half's control: the Stop circle, or Start captions while paused. */
    val control: PrimaryControl,
    /** [ Leave ] beside Start while paused (#245). */
    val offersLeave: Boolean,
    /** Captions a quarter bigger on a tablet, as on the iPad. */
    val tablet: Boolean = true,
    val reduceMotion: Boolean = false,
    /** Debug screenshots only (the iPhone's -ClarityDemoSaidOpen): each half's newest translated line starts open. */
    val demoOpensNewestSaid: Boolean = false,
)

/**
 * The iPhone's face-to-face split (Apps/Spike/Sources/FaceToFaceView.swift) on a tablet or an unfolded foldable. Her
 * half is at the bottom, facing her; the other person's half is at the top, turned 180° to face them. A short line
 * across the middle divides them. Each half shows its own speaker's words as said and the other person's words
 * translated: folded, just the translation with the translate mark after it; a tap shows what was said underneath.
 */
@Composable
fun FaceToFaceScreen(
    ui: FaceToFaceUi,
    choose: (FaceToFaceHalf, Int) -> Unit,
    pickAgain: (FaceToFaceHalf) -> Unit,
    onControl: (ControlAction) -> Unit,
    onLeave: () -> Unit,
) {
    val look = ui.style.look
    val t = Fluid.Timing(ui.reduceMotion)
    // Each reader taps their own lines open; the folds live here so they survive scrolling.
    var ownerFold by remember { mutableStateOf(SaidFold()) }
    var partnerFold by remember { mutableStateOf(SaidFold()) }
    Box(Modifier.fillMaxSize().background(look.background.color())) {
        BoxWithConstraints(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing).padding(16.dp)) {
            val width = maxWidth
            Column(Modifier.fillMaxSize()) {
                Half(ui, ui.partner, FaceToFaceHalf.PARTNER, partnerFold, { partnerFold = it }, choose, pickAgain,
                    Modifier.weight(1f).rotate(180f).semantics { contentDescription = "The other person's half" })
                // The middle line: well short of both edges (owner, 2026-10-29).
                Box(Modifier.align(Alignment.CenterHorizontally).padding(vertical = 10.dp).width(width * 0.4f).height(3.dp)
                    .background(look.mutedColor().copy(alpha = 0.6f), RoundedCornerShape(50)).semantics { hideFromAccessibility() })
                Box(Modifier.weight(1f)) {
                    Half(ui, ui.owner, FaceToFaceHalf.OWNER, ownerFold, { ownerFold = it }, choose, pickAgain, Modifier.fillMaxSize())
                    // Start / Stop in her half only: Stop is the way out. The pill is the iPhone's 47 % of the screen, 440 at most.
                    ControlBar(ui.control, look, t, Modifier.align(Alignment.BottomCenter), pillWidth = minOf(width * 0.47f, 440.dp)) { onControl(it) }
                    if (ui.offersLeave) {
                        Box(Modifier.align(Alignment.BottomStart).height(72.dp), contentAlignment = Alignment.Center) {
                            RetroWords("Leave", look.gear.color(), look.background.color(), 17, "Leave face to face", onClick = onLeave)
                        }
                    }
                }
            }
        }
    }
}

/** A half: its status at the top from its reader's side (the middle of the screen), then its list or its lines. */
@Composable
private fun Half(ui: FaceToFaceUi, half: FaceToFaceHalfUi, which: FaceToFaceHalf, fold: SaidFold, setFold: (SaidFold) -> Unit,
                 choose: (FaceToFaceHalf, Int) -> Unit, pickAgain: (FaceToFaceHalf) -> Unit, modifier: Modifier) {
    val muted = ui.style.look.mutedColor()
    val isOwner = which == FaceToFaceHalf.OWNER
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        if (half.status.isNotEmpty()) {
            BasicText(half.status, style = Type.style(Type.FOOTNOTE, FontWeight.SemiBold, muted).copy(textAlign = TextAlign.Center),
                modifier = Modifier.padding(top = 6.dp).semantics { liveRegion = LiveRegionMode.Polite })
        }
        val choices = half.choices
        if (choices != null) Picker(ui, choices, isOwner, { choose(which, it) }, Modifier.weight(1f))
        else Lines(ui, half, isOwner, fold, setFold, { pickAgain(which) }, Modifier.weight(1f))
    }
}

/** The half's languages stacked in the middle of the half, dimmed until one is tapped. Above Stop in her half. */
@Composable
private fun Picker(ui: FaceToFaceUi, choices: List<String>, isOwner: Boolean, choose: (Int) -> Unit, modifier: Modifier) {
    val look = ui.style.look
    Column(modifier.fillMaxWidth().padding(bottom = if (isOwner) 72.dp else 0.dp).semantics { contentDescription = "Choose your language" },
        verticalArrangement = Arrangement.spacedBy(18.dp, Alignment.CenterVertically), horizontalAlignment = Alignment.CenterHorizontally) {
        choices.forEachIndexed { i, name ->
            RetroWords(name, look.mutedColor(), look.background.color(), 28, name) { choose(i) }
        }
    }
}

/** TOP fade over each half's lines (the iPhone's 24-pt mask). */
private val HALF_FADE = 24.dp

@Composable
private fun Lines(ui: FaceToFaceUi, half: FaceToFaceHalfUi, isOwner: Boolean, fold: SaidFold, setFold: (SaidFold) -> Unit,
                  pickAgain: () -> Unit, modifier: Modifier) {
    val look = ui.style.look
    val muted = look.mutedColor()
    val list = rememberLazyListState()
    val entries = half.entries
    // Each half follows its newest line; a new conversation starts folded (ids are reused).
    LaunchedEffect(entries) {
        setFold(fold.keepOnly(entries.map { it.id }))
        if (entries.isNotEmpty()) list.scrollToItem(entries.size - 1, Int.MAX_VALUE / 2)
    }
    LaunchedEffect(ui.demoOpensNewestSaid, entries.lastOrNull { it.isTranslated }?.id) {
        val newest = entries.lastOrNull { it.isTranslated }?.id
        if (ui.demoOpensNewestSaid && newest != null) setFold(SaidFold(setOf(newest)))
    }
    // Following the newest line: what was said opening under the last lines pushes them up, never off the end.
    var following by remember { mutableStateOf(true) }
    LaunchedEffect(list) {
        androidx.compose.runtime.snapshotFlow { list.isScrollInProgress to list.canScrollForward }.collect { (dragging, more) ->
            if (!more) following = true else if (dragging) following = false
        }
    }
    LaunchedEffect(fold) {
        if (following && entries.isNotEmpty()) list.animateScrollToItem(entries.size - 1, Int.MAX_VALUE / 2)
    }
    // Turned sideways, or the font size changed mid-conversation: the lines re-flow; the newest stays in view (the
    // iPhone's bottom-edge scroll position does this by itself; Compose keeps the first line instead).
    val fontScale = androidx.compose.ui.platform.LocalDensity.current.fontScale
    var height by remember { mutableStateOf(0) }
    LaunchedEffect(fontScale, height) {
        if (following && entries.isNotEmpty()) list.scrollToItem(entries.size - 1, Int.MAX_VALUE / 2)
    }
    Column(modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(4.dp),
        horizontalAlignment = Alignment.CenterHorizontally) {
        // From each reader's side the top of their half is the middle of the screen. Tap it to pick again.
        Box(Modifier.defaultMinSize(minWidth = 88.dp, minHeight = 44.dp)
            .clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Button, onClickLabel = "Pick another language",
                onClick = pickAgain), contentAlignment = Alignment.Center) {
            BasicText(half.language, style = Type.style(Type.SUBHEADLINE, FontWeight.SemiBold, muted))
        }
        LazyColumn(
            state = list,
            modifier = Modifier.fillMaxWidth().weight(1f)
                .onSizeChanged { height = it.height }
                .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                .drawWithContent {
                    drawContent()
                    drawRect(Brush.verticalGradient(0f to Color.Transparent, 1f to Color.Black, startY = 0f, endY = HALF_FADE.toPx()),
                        size = size.copy(height = HALF_FADE.toPx()), blendMode = BlendMode.DstIn)
                },
            // The iPhone's .defaultScrollAnchor(.bottom): a few lines sit at the bottom of the half, by its reader.
            verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.Bottom),
            contentPadding = PaddingValues(start = 8.dp, end = 8.dp, bottom = if (isOwner) (72 + 12).dp else 12.dp),
        ) {
            items(entries, key = { it.id }) { entry ->
                Line(ui, entry, half.alphabet, fold.isOpen(entry.id)) { setFold(fold.tap(entry.id)) }
            }
        }
    }
}

@Composable
private fun Line(ui: FaceToFaceUi, entry: FaceToFaceEntry, alphabet: CaptionAlphabet, isOpen: Boolean, onTap: () -> Unit) {
    val look = ui.style.look
    // SwiftUI's .leading: lines sit at the layout's start (right, right to left), and each runs in its own words'
    // direction, so English in a right-to-left layout keeps its full stop at the end.
    val rtl = androidx.compose.ui.platform.LocalLayoutDirection.current == androidx.compose.ui.unit.LayoutDirection.Rtl
    val style = captionTextStyle(ui.style, entry.text, alphabet, italic = entry.isSound, tablet = ui.tablet)
        .copy(textDirection = androidx.compose.ui.text.style.TextDirection.Content, textAlign = if (rtl) TextAlign.Right else TextAlign.Left)
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        val said = entry.said
        if (said == null) {
            PushOutText(androidx.compose.ui.text.AnnotatedString(entry.text), style,
                Modifier.fillMaxWidth().alpha(if (entry.isFinal) 1f else look.volatileOpacity.toFloat()))
        } else {
            TranslatedCaption(ui, entry.text, said, style, isOpen, onTap)
        }
    }
}

/**
 * The iPhone's TranslatedCaptionView (#246, look C, "Folded"): just the translation, with the translate mark after its
 * last word; a tap shows what was said underneath in the muted colour, another hides it.
 */
@Composable
private fun TranslatedCaption(ui: FaceToFaceUi, translated: String, said: String, style: androidx.compose.ui.text.TextStyle,
                              isOpen: Boolean, onTap: () -> Unit) {
    val muted = ui.style.look.mutedColor()
    val text = buildAnnotatedString { append(translated); append("  "); appendInlineContent(MARK, MARK_CHAR) }
    // The mark is footnote-sized whatever the caption's size, as SF Symbols' "translate" in .footnote.bold().
    val bg = ui.style.look.background.color()
    val placeholder = Placeholder(20.5.sp, 14.5.sp, PlaceholderVerticalAlign.TextCenter)
    val inline = mapOf(MARK to InlineTextContent(placeholder) { TranslateMark(muted, bg, Modifier.fillMaxSize()) })
    Column(Modifier.fillMaxWidth()
        .clickable(remember { MutableInteractionSource() }, indication = null, onClick = onTap)
        .semantics(mergeDescendants = true) {
            contentDescription = "Translated: $translated"
            stateDescription = if (isOpen) "Said: $said" else ""
            onClick(if (isOpen) "Hides what was said" else "Shows what was said") { onTap(); true }
        }, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        PushOutText(text, style, Modifier.fillMaxWidth(), inline,
            listOf(androidx.compose.ui.text.AnnotatedString.Range(placeholder, text.length - 1, text.length)))
        AnimatedVisibility(isOpen, enter = fadeIn(tween(200, easing = LinearOutSlowInEasing)),
            exit = fadeOut(tween(200, easing = LinearOutSlowInEasing))) {
            BasicText(said, style = Type.style(Type.BODY, color = muted).copy(textAlign = style.textAlign,
                textDirection = androidx.compose.ui.text.style.TextDirection.Content))
        }
    }
}

private const val MARK = "translate-mark"
/** The mark's one character in the text (the object replacement character), not a word. */
private const val MARK_CHAR = "\uFFFC"

/**
 * Text broken as Apple's text system breaks it (LineBreakStrategy.pushOut, [com.gileskayo.seal.model.LineBreaks]): never
 * one lone word on the last line. Laid out greedily first, then once more with the break moved, before it is drawn.
 */
@Composable
private fun PushOutText(text: androidx.compose.ui.text.AnnotatedString, style: androidx.compose.ui.text.TextStyle, modifier: Modifier,
                        inlineContent: Map<String, InlineTextContent> = emptyMap(),
                        placeholders: List<androidx.compose.ui.text.AnnotatedString.Range<Placeholder>> = emptyList()) {
    val measurer = androidx.compose.ui.text.rememberTextMeasurer()
    BoxWithConstraints(modifier) {
        val width = constraints.maxWidth
        val shown = remember(text, style, width, placeholders) {
            val layout = measurer.measure(text, style, constraints = androidx.compose.ui.unit.Constraints(maxWidth = width), placeholders = placeholders)
            val lines = 0 until layout.lineCount
            com.gileskayo.seal.model.LineBreaks.pushOut(text.text, lines.map(layout::getLineStart), lines.map { layout.getLineEnd(it) }) { it == '\uFFFC' }
                ?.let { i -> text.subSequence(0, i) + androidx.compose.ui.text.AnnotatedString("\n") + text.subSequence(i + 1, text.length) }
                ?: text
        }
        BasicText(shown, style = style, inlineContent = inlineContent)
    }
}

/**
 * SF Symbols' "translate" at .footnote.bold(), drawn by hand from the iPad's own pixels: an outlined bubble holding an A
 * (its tail bottom left) behind a filled bubble with 文 cut out (its tail bottom right). Material's core icons have no
 * translate mark, and the extended set's is a different picture. 20.5 × 14.5 pt; it grows with the font size, as the
 * symbol does.
 */
@Composable
fun TranslateMark(color: Color, background: Color, modifier: Modifier = Modifier) {
    androidx.compose.foundation.Canvas(modifier) {
        val u = size.width / 20.5f
        fun o(x: Float, y: Float) = androidx.compose.ui.geometry.Offset(x * u, y * u)
        fun sz(w: Float, h: Float) = androidx.compose.ui.geometry.Size(w * u, h * u)
        val r = androidx.compose.ui.geometry.CornerRadius(3f * u)
        val line = androidx.compose.ui.graphics.drawscope.Stroke(1.25f * u, join = androidx.compose.ui.graphics.StrokeJoin.Round)
        // The outlined bubble and its tail.
        drawRoundRect(color, o(0.6f, 0.6f), sz(11.4f, 8.6f), r, style = line)
        val tail = androidx.compose.ui.graphics.Path().apply { moveTo(2.6f * u, 9.2f * u); lineTo(3.1f * u, 11.6f * u); lineTo(5.6f * u, 9.2f * u) }
        drawPath(tail, color, style = line)
        // The A.
        val a = androidx.compose.ui.graphics.Path().apply {
            moveTo(3.9f * u, 7.6f * u); lineTo(6.2f * u, 2.3f * u); lineTo(8.5f * u, 7.6f * u)
            moveTo(4.7f * u, 5.9f * u); lineTo(7.7f * u, 5.9f * u)
        }
        drawPath(a, color, style = androidx.compose.ui.graphics.drawscope.Stroke(1.2f * u, join = androidx.compose.ui.graphics.StrokeJoin.Miter))
        // The filled bubble, cut out of the outlined one by a ring of background, then its tail.
        val front = androidx.compose.ui.graphics.Path().apply {
            addRoundRect(androidx.compose.ui.geometry.RoundRect(8.75f * u, 3.25f * u, 20.3f * u, 12.6f * u, r))
            moveTo(15.4f * u, 12.4f * u); lineTo(17.6f * u, 14.4f * u); lineTo(17.7f * u, 12.4f * u); close()
        }
        drawPath(front, background, style = androidx.compose.ui.graphics.drawscope.Stroke(1.6f * u))
        drawPath(front, color)
        // 文, in the background colour.
        drawIntoCanvas { c ->
            val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                this.color = background.toArgb(); textSize = 7.2f * u; textAlign = android.graphics.Paint.Align.CENTER
                typeface = android.graphics.Typeface.DEFAULT_BOLD
            }
            c.nativeCanvas.drawText("文", 14.5f * u, 10.6f * u, paint)
        }
    }
}

/** Whether the split shows in this window: [com.gileskayo.seal.model.FaceToFace.offersSplit] on the window's dp. */
fun androidx.compose.ui.unit.DpSize.offersFaceToFace(translationOn: Boolean) =
    com.gileskayo.seal.model.FaceToFace.offersSplit(width.value.toDouble(), height.value.toDouble(), translationOn)
