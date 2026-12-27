package com.gileskayo.seal.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.foundation.Image
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.gileskayo.seal.R
import com.gileskayo.seal.model.CaptionLine
import com.gileskayo.seal.model.CaptionState
import com.gileskayo.seal.model.ControlAction
import com.gileskayo.seal.model.Look
import com.gileskayo.seal.model.PrimaryControl
import com.gileskayo.seal.model.Rgba
import com.gileskayo.seal.model.SpeakerLabelState
import com.gileskayo.seal.model.SpeakerPalette
import com.gileskayo.seal.model.SpeakerWords
import com.gileskayo.seal.model.StatusWords
import com.gileskayo.seal.model.StopRed

/** What the captions screen draws. */
data class CaptionsUi(
    val look: Look,
    val state: CaptionState,
    val lines: List<CaptionLine>,
    val veilShown: Boolean,
    /** [ New ] asked "Start a new conversation?" (the conversation isn't saved as it stands). */
    val askingNew: Boolean = false,
    /** [ Save ], [ Saved ], or nothing to save (#442). */
    val saveButton: com.gileskayo.seal.model.ConversationSession.SaveButton = com.gileskayo.seal.model.ConversationSession.SaveButton.UNAVAILABLE,
    /** [ ✔ ] for a moment between [ Save ] and [ Saved ]. */
    val showingSaveCheck: Boolean = false,
    /** "Hold on empty space to bring back Save and New", the first three times the dim is cleared. */
    val veilHint: Boolean = false,
    /** "English · American spelling" while listening (#289's language line). */
    val language: String = "English · American spelling",
    val reduceMotion: Boolean = false,
    /** Settings' lettering and size (#440); its look is [look]. */
    val captionStyle: com.gileskayo.seal.model.CaptionStyle = com.gileskayo.seal.model.CaptionStyle(look),
    /** What the caption language is written in: lettering without those letters draws as Standard (#400). */
    val alphabet: com.gileskayo.seal.model.CaptionAlphabet = com.gileskayo.seal.model.CaptionAlphabet.Latin,
    /** [ Face to face ] in the top row (#443): a screen big enough for two halves, with translation on (1.2 only). */
    val offersFaceToFace: Boolean = false,
    /** What the room is doing while listening (#438): the Listening light and the "no one is talking" lines. */
    val activity: com.gileskayo.seal.model.ListeningActivity? = null,
    val roomLevelDbfs: Double? = null,
    /** Speaker labels run in this conversation: a line without a speaker says "Speaker" / "Speaker unknown". */
    val labelsSpeakers: Boolean = false,
)

fun Rgba.color() = Color(argb())

/** OpenDyslexic, the default lettering (#100), bundled like the iPhone's (SIL Open Font License). */
val OpenDyslexic = FontFamily(
    Font(R.font.opendyslexic_regular, FontWeight.Normal, FontStyle.Normal),
    Font(R.font.opendyslexic_italic, FontWeight.Normal, FontStyle.Italic),
)


/**
 * The iPhone's captions screen (Apps/Spike/Sources/ContentView.swift, portrait): the gear and the status on one row,
 * the captions under a soft top fade, and one control at the bottom that is the wide Start pill or, while captioning,
 * the small red Stop circle in the corner. Stopped with words on screen, a dim with [ Save ] over [ New ] sits over them;
 * the list icon opposite the gear opens the saved conversations (#442).
 */
@Composable
fun CaptionsScreen(
    ui: CaptionsUi,
    onControl: (ControlAction) -> Unit,
    onNew: () -> Unit,
    onAnswerNew: (startNew: Boolean) -> Unit,
    onClearVeil: () -> Unit,
    onGear: () -> Unit,
    onSave: () -> Unit = {},
    onSavedList: () -> Unit = {},
    onHoldEmptySpace: () -> Unit = {},
    onFaceToFace: () -> Unit = {},
) {
    val look = ui.look
    val t = Fluid.Timing(ui.reduceMotion)
    Box(Modifier.fillMaxSize().background(look.background.color())) {
        Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing).padding(16.dp)) {
            Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                TopRow(ui, t, onGear, onSavedList, onFaceToFace)
                Captions(ui, t, Modifier.weight(1f), onNew, onAnswerNew, onClearVeil, onSave, onHoldEmptySpace)
            }
            ControlBar(PrimaryControl.of(ui.state), look, t, Modifier.align(Alignment.BottomCenter)) { onControl(it) }
        }
    }
}

@Composable
private fun TopRow(ui: CaptionsUi, t: Fluid.Timing, onGear: () -> Unit, onSavedList: () -> Unit, onFaceToFace: () -> Unit) {
    val look = ui.look
    val headline = StatusWords.headline(ui.state, ui.activity, ui.lines.isNotEmpty())
    // TalkBack hears the change, as VoiceOver does (StatusWords.announcement).
    val view = androidx.compose.ui.platform.LocalView.current
    LaunchedEffect(ui.activity) {
        if (ui.activity != null) view.announceForAccessibility(StatusWords.announcement(ui.state, ui.activity, ui.lines.isNotEmpty()))
    }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.fillMaxWidth().height(44.dp), contentAlignment = Alignment.Center) {
            // The light and the headline side by side, 6 apart (statusLine's HStack). Each status word is its own view,
            // so a change fades out then in, in one spot.
            Row(Modifier.padding(horizontal = 52.dp), horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically) {
                StatusDotView(com.gileskayo.seal.model.StatusDot.select(ui.state, ui.activity, ui.roomLevelDbfs), look, ui.reduceMotion)
                AnimatedContent(headline, transitionSpec = {
                    fadeIn(Fluid.curve(t.wordIn, t.wordInDelay)) togetherWith fadeOut(Fluid.curve(t.wordOut))
                }, label = "status") { words ->
                    BasicText(words, style = TextStyle(color = look.text.color(), fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                        textAlign = TextAlign.Center), maxLines = 1, overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.alpha(0.8f))
                }
            }
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                IconButton(Icons.Outlined.Settings, "Settings", look.gear.color(), onGear)
                Spacer(Modifier.weight(1f))
                // #60: the split, offered on a screen big enough for two halves, in the top row (owner, 2026-10-29).
                if (ui.offersFaceToFace) {
                    RetroWords("Face to face", look.gear.color(), look.background.color(), 17, "Face to face", onClick = onFaceToFace)
                    Spacer(Modifier.width(8.dp))
                }
                // Option A (#137): Saved conversations one tap away, opposite the gear, same colour and size.
                SavedListButton(look.gear.color(), onSavedList)
            }
        }
        StatusWords.secondLine(ui.state, ui.activity)?.let {
            BasicText(it, style = TextStyle(color = look.text.color(), fontSize = 13.sp, textAlign = TextAlign.Center),
                modifier = Modifier.alpha(0.7f).padding(horizontal = 8.dp))
        }
        if (ui.state == CaptionState.Listening) {
            BasicText(ui.language, style = TextStyle(color = look.gear.color(), fontSize = 12.sp, fontWeight = FontWeight.Medium))
        }
    }
}

/**
 * The dot beside the status (StatusDot): the Listening light (#180), red, following the room in colour only, easing
 * between levels over 0.6 s; flat amber when nothing is heard; nothing otherwise. Hidden from TalkBack.
 */
@Composable
private fun StatusDotView(dot: com.gileskayo.seal.model.StatusDot, look: Look, reduceMotion: Boolean) {
    val target = when (dot) {
        is com.gileskayo.seal.model.StatusDot.Pulsing ->
            com.gileskayo.seal.model.ListeningLight.color(look.background, dot.levelDbfs, reduceMotion).color()
        com.gileskayo.seal.model.StatusDot.FlatAmber -> com.gileskayo.seal.model.StatusDot.AMBER.color()
        com.gileskayo.seal.model.StatusDot.Hidden -> return
    }
    val c by androidx.compose.animation.animateColorAsState(target,
        if (reduceMotion) androidx.compose.animation.core.snap() else Fluid.easeInOut(com.gileskayo.seal.model.ListeningLight.EASE_MS),
        label = "light")
    Box(Modifier.size(com.gileskayo.seal.model.ListeningLight.SIZE_DP.dp).clip(androidx.compose.foundation.shape.CircleShape).background(c))
}

/** The row over a caption line (speakerLabelRow): "Speaker 2" in their colour, or quiet "Speaker" / "Speaker unknown". */
@Composable
private fun SpeakerLabelRow(state: SpeakerLabelState, look: Look) {
    val (words, ink) = when (state) {
        SpeakerLabelState.None -> return
        SpeakerLabelState.Pending -> SpeakerWords.PENDING to SpeakerPalette.placeholder(look)
        is SpeakerLabelState.Resolved -> SpeakerWords.resolved(state.speaker) to SpeakerPalette.color(look, state.speaker)
        SpeakerLabelState.Unknown -> SpeakerWords.UNKNOWN to SpeakerPalette.placeholder(look)
    }
    BasicText(words, style = TextStyle(color = ink.color(), fontSize = 17.sp, fontWeight = FontWeight.SemiBold))
}

@Composable
private fun IconButton(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, tint: Color, onClick: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    Box(Modifier.size(44.dp).clickable(source, indication = null, role = Role.Button, onClick = onClick)
        .semantics { contentDescription = label }, contentAlignment = Alignment.Center) {
        Image(rememberVectorPainter(icon), null, colorFilter = ColorFilter.tint(tint),
            modifier = Modifier.size(26.dp).alpha(if (pressed) 0.5f else 1f))
    }
}

/** SF Symbols' "list.bullet" at .title2: three round dots and three lines, in the gear's colour. Material's list
 *  icon has square bullets, so it is drawn here. */
@Composable
private fun SavedListButton(tint: Color, onClick: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    Box(Modifier.size(44.dp).clickable(source, indication = null, role = Role.Button, onClick = onClick)
        .semantics { contentDescription = "Saved conversations" }, contentAlignment = Alignment.Center) {
        androidx.compose.foundation.Canvas(Modifier.size(width = 24.dp, height = 17.dp).alpha(if (pressed) 0.5f else 1f)) {
            val dot = size.height * 0.135f
            val stroke = size.height * 0.115f
            for (i in 0..2) {
                val y = dot + i * (size.height - 2 * dot) / 2
                drawCircle(tint, dot, androidx.compose.ui.geometry.Offset(dot, y))
                drawLine(tint, androidx.compose.ui.geometry.Offset(size.width * 0.32f, y), androidx.compose.ui.geometry.Offset(size.width - stroke / 2, y),
                    stroke, cap = androidx.compose.ui.graphics.StrokeCap.Round)
            }
        }
    }
}

/** Height of the soft fade under the status row; the first caption line starts below it (#117, #137). */
private val TOP_FADE = 56.dp
/** The control floats over the captions' bottom; the list keeps this margin so the newest line never sits under it. */
private val BOTTOM_RESERVE = (72 + 24).dp

@Composable
private fun Captions(ui: CaptionsUi, t: Fluid.Timing, modifier: Modifier, onNew: () -> Unit, onAnswerNew: (Boolean) -> Unit, onClearVeil: () -> Unit,
                     onSave: () -> Unit, onHoldEmptySpace: () -> Unit) {
    val look = ui.look
    val list = rememberLazyListState()
    var following by remember { mutableStateOf(true) }
    val atBottom by remember { derivedStateOf { !list.canScrollForward } }
    // Following the newest caption; stops only when she drags away, resumes at the bottom or via [ ↓ Latest ].
    LaunchedEffect(list) {
        snapshotFlow { list.isScrollInProgress to atBottom }.collect { (dragging, bottom) ->
            if (bottom) following = true else if (dragging) following = false
        }
    }
    LaunchedEffect(ui.lines.size, ui.lines.lastOrNull()?.text, following) {
        if (following && ui.lines.isNotEmpty()) list.scrollToItem(ui.lines.size)   // the spacer is item 0
    }
    val volatileAlpha = look.volatileOpacity.toFloat()
    Box(modifier.fillMaxWidth()) {
        LazyColumn(
            state = list,
            modifier = Modifier.fillMaxSize()
                // Paused with the dim cleared, press and hold brings back the dim and [ Save ] / [ New ] (the words
                // aren't selectable on Android's captions yet, so a hold anywhere counts as empty space).
                .pointerInput(Unit) { detectTapGestures(onLongPress = { onHoldEmptySpace() }) }
                // Captions scrolling up under the status row fade out softly instead of being cut in half.
                .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                .drawWithContent {
                    drawContent()
                    drawRect(Brush.verticalGradient(0f to Color.Transparent, TOP_FADE.toPx() to Color.Black, startY = 0f,
                        endY = TOP_FADE.toPx()), size = size.copy(height = TOP_FADE.toPx()), blendMode = BlendMode.DstIn)
                },
            verticalArrangement = Arrangement.spacedBy(16.dp),
            contentPadding = PaddingValues(bottom = BOTTOM_RESERVE),
        ) {
            item(key = "top") { Spacer(Modifier.height(TOP_FADE - 16.dp)) }
            itemsIndexed(ui.lines, key = { i, l -> if (l.id < 0) "tail-$i" else l.id }) { _, line ->
                Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    SpeakerLabelRow(SpeakerLabelState.of(line, ui.labelsSpeakers), look)
                    BasicText(line.text, style = captionTextStyle(ui.captionStyle, line.text, ui.alphabet, italic = line.isSound),
                        modifier = Modifier.alpha(if (line.isFinal) 1f else volatileAlpha)
                            .then(line.sound?.let { k -> Modifier.semantics { contentDescription = k.accessibilityText } } ?: Modifier))
                }
            }
        }
        // Approved in #120 as A: retro words, [ ↓ Latest ], fading in and out like everything else.
        AnimatedVisibility(!following && !ui.veilShown, Modifier.align(Alignment.BottomCenter).padding(bottom = 8.dp),
            enter = fadeIn(Fluid.curve(t.fade)), exit = fadeOut(Fluid.curve(t.fade))) {
            RetroWords("↓ Latest", look.text.color(), look.background.color(), 20, "Jump to latest") { following = true }
        }
        PauseVeil(ui, t, onClearVeil, onNew, onAnswerNew, onSave)
        AnimatedVisibility(ui.veilHint, Modifier.align(Alignment.BottomCenter).padding(bottom = BOTTOM_RESERVE + 8.dp),
            enter = fadeIn(Fluid.curve(t.fade)), exit = fadeOut(Fluid.curve(t.fade))) {
            HintCapsule(look, "Hold on empty space to bring back Save and New")
        }
    }
}

/**
 * The dim over a stopped conversation (DimLayer): the captions fade toward the theme's own background (86%) and
 * [ New ] sits on it. One tap on the dim clears it, to scroll back. Coming in, the dim lands first and the words
 * follow; going away, the words leave first and the dim lifts more slowly.
 */
@Composable
private fun PauseVeil(ui: CaptionsUi, t: Fluid.Timing, onTap: () -> Unit, onNew: () -> Unit, onAnswerNew: (Boolean) -> Unit, onSave: () -> Unit) {
    val visible = ui.veilShown; val asking = ui.askingNew; val look = ui.look
    val dim by animateFloatAsState(if (visible) 1f else 0f, Fluid.easeInOut(t.dim, if (visible) 0 else t.dimOutDelay), label = "dim")
    val words by animateFloatAsState(if (visible) 1f else 0f, Fluid.curve(t.dimWords, if (visible) t.dimWordsInDelay else 0), label = "words")
    if (dim == 0f && words == 0f) return
    Box(Modifier.fillMaxSize()) {
        Box(Modifier.fillMaxSize().alpha(dim).background(look.background.color().copy(alpha = 0.86f))
            .clickable(remember { MutableInteractionSource() }, indication = null, enabled = visible,
                onClickLabel = "Show the conversation", onClick = onTap))
        AnimatedContent(asking, Modifier.align(Alignment.Center).alpha(words), transitionSpec = {
            fadeIn(Fluid.curve(t.fade)) togetherWith fadeOut(Fluid.curve(t.fade))
        }, label = "veil words") { isAsking ->
            if (isAsking) NewQuestion(look, visible, onAnswerNew)
            else Column(verticalArrangement = Arrangement.spacedBy(24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                SaveButton(ui, visible, onSave)
                RetroWords("New", look.text.color(), look.background.color(), 28, "Start a new conversation", enabled = visible, onClick = onNew)
            }
        }
    }
}

/**
 * [ Save ] → [ ✔ ] → [ Saved ]: one view whose word changes (the brackets ease, the word fades out and in). [ Saved ]
 * and [ ✔ ] are solid green words, not buttons; nothing to save shows nothing.
 */
@Composable
private fun SaveButton(ui: CaptionsUi, enabled: Boolean, onSave: () -> Unit) {
    val look = ui.look
    val b = ui.saveButton
    if (!ui.showingSaveCheck && b == com.gileskayo.seal.model.ConversationSession.SaveButton.UNAVAILABLE) return
    val save = !ui.showingSaveCheck && b == com.gileskayo.seal.model.ConversationSession.SaveButton.SAVE
    MorphingRetroWords(if (ui.showingSaveCheck) "✔" else if (save) "Save" else "Saved",
        if (save) look.text.color() else look.savedGreen(), look.background.color(), 28,
        if (save) "Save conversation" else if (ui.showingSaveCheck) "Saved" else "Conversation saved", ui.reduceMotion,
        if (save && enabled) onSave else null)
}

/** InPlaceQuestionView, stacked: the question asked in place of [ New ], on the dim. */
@Composable
private fun NewQuestion(look: Look, enabled: Boolean, onAnswer: (Boolean) -> Unit) {
    val text = look.text.color(); val bg = look.background.color()
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        BasicText("Start a new conversation?", style = TextStyle(color = text, fontSize = 20.sp, fontWeight = FontWeight.ExtraBold,
            textAlign = TextAlign.Center), modifier = Modifier.background(bg).padding(horizontal = 6.dp))
        BasicText("This one isn't saved.", style = TextStyle(color = text, fontSize = 16.sp, textAlign = TextAlign.Center),
            modifier = Modifier.alpha(0.8f).background(bg).padding(horizontal = 6.dp))
        Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(18.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            RetroWords("Start new", text, bg, 28, "Start new", enabled) { onAnswer(true) }
            RetroWords("Keep it", text, bg, 28, "Keep it", enabled) { onAnswer(false) }
        }
    }
}

/**
 * The retro, literal-text buttons: [ New ], [ ↓ Latest ] (RetroWords). Monospaced bold on a feathered patch of the
 * theme's own background, so faded words never show through the letters.
 */
@Composable
fun RetroWords(word: String, color: Color, background: Color, sizeSp: Int, label: String, enabled: Boolean = true, onClick: () -> Unit) {
    Box(Modifier.clickable(remember { MutableInteractionSource() }, indication = null, enabled = enabled, role = Role.Button,
        onClickLabel = label, onClick = onClick).semantics { contentDescription = label }, contentAlignment = Alignment.Center) {
        // FeatheredPatch: a capsule of the background, 8 larger on every side, blurred 8.
        Box(Modifier.matchParentSize().blur(8.dp).clip(RoundedCornerShape(50)).background(background))
        BasicText("[ $word ]", style = TextStyle(color = color, fontSize = sizeSp.sp, fontWeight = FontWeight.Bold,
            fontFamily = FontFamily.Monospace), modifier = Modifier.padding(horizontal = 14.dp, vertical = 6.dp))
    }
}

/**
 * The single bottom control (MorphingControl): Start, Getting ready, Start again and Stop are the same view in
 * different shapes. The wide pill (the look's text colour, a thin darker lip under it that it sinks onto when pressed)
 * sweeps into the small red circle in the bottom-right corner, and back.
 */
@Composable
internal fun ControlBar(control: PrimaryControl, look: Look, t: Fluid.Timing, modifier: Modifier,
                        /** The pill's width, centred in the row; null: the whole row. The circle always sits at the row's end. */
                        pillWidth: androidx.compose.ui.unit.Dp? = null, onAction: (ControlAction) -> Unit) {
    BoxWithConstraints(modifier.fillMaxWidth().height(72.dp)) {
        val row = maxWidth
        val full = pillWidth?.coerceAtMost(row) ?: row
        val compact = control.compact
        val pillHeight = 69.dp      // 72 - the 3 pt resting lip
        val circle = PrimaryControl.COMPACT_DIAMETER_DP.dp
        val sweep = if (t.reduceMotion) Fluid.easeInOut<androidx.compose.ui.unit.Dp>(150)
            else spring(dampingRatio = 0.78f, stiffness = 158f)   // SwiftUI .spring(response: 0.5, dampingFraction: 0.78)
        val w by animateDpAsState(if (compact) circle else full, sweep, label = "w")
        val h by animateDpAsState(if (compact) circle else pillHeight, sweep, label = "h")
        val x by animateDpAsState(if (compact) row - circle else (row - full) / 2, sweep, label = "x")
        val fill = if (compact) StopRed.color() else look.text.color()
        val source = remember { MutableInteractionSource() }
        val down by source.collectIsPressedAsState()
        val sink by animateDpAsState(if (down && !compact) 2.dp else 0.dp,
            spring(dampingRatio = 0.55f, stiffness = 800f), label = "sink")   // .spring(response: 0.22, dampingFraction: 0.55)
        val labelAlpha by animateFloatAsState(if (compact) 0f else 1f,
            Fluid.curve(t.quick, if (compact) 0 else t.pillLabelInDelay), label = "label")
        val xAlpha by animateFloatAsState(if (compact) 1f else 0f, Fluid.curve(t.quick), label = "x")
        val lipAlpha by animateFloatAsState(if (compact) 0f else 1f, Fluid.curve(t.quick), label = "lip")
        val shape = RoundedCornerShape(h / 2)
        Box(Modifier.offset(x = x).align(Alignment.BottomStart).width(w).height(h + 3.dp)
            .alpha(if (control.isEnabled) 1f else 0.5f)) {
            // The lip: the same shape in the fill's lip colour, 3 lower.
            Box(Modifier.offset(y = 3.dp).width(w).height(h).alpha(lipAlpha).clip(shape).background(look.text.gummyLip.color()))
            Box(Modifier.offset(y = sink).width(w).height(h).clip(shape).background(if (down && compact) fill.copy(alpha = 0.85f) else fill)
                .clickable(source, indication = null, enabled = control.isEnabled && control.action != ControlAction.NONE, role = Role.Button) {
                    onAction(control.action)
                }
                .semantics { contentDescription = control.accessibilityLabel },
                contentAlignment = Alignment.Center) {
                // The label keeps the pill's full width while the pill sweeps, so it is never squeezed into "S…".
                AnimatedContent(control.title, transitionSpec = {
                    fadeIn(Fluid.curve(t.wordIn, t.wordInDelay)) togetherWith fadeOut(Fluid.curve(t.wordOut))
                }, modifier = Modifier.width(full).alpha(labelAlpha), label = "title") { title ->
                    BasicText(title, style = TextStyle(color = look.background.color(), fontSize = 28.sp, fontWeight = FontWeight.Bold,
                        textAlign = TextAlign.Center), maxLines = 1, modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp))
                }
                Image(rememberVectorPainter(Icons.Filled.Close), null, colorFilter = ColorFilter.tint(Color.White),
                    modifier = Modifier.size(28.dp).alpha(xAlpha))
            }
        }
    }
}
