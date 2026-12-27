package com.gileskayo.seal.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.LocalTextSelectionColors
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.text.selection.TextSelectionColors
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.gileskayo.seal.model.InPlaceQuestion
import com.gileskayo.seal.model.Look
import com.gileskayo.seal.model.Rgba
import com.gileskayo.seal.model.SavedConversation
import com.gileskayo.seal.model.SavedConversationExport
import com.gileskayo.seal.model.SavedConversationSearch
import com.gileskayo.seal.model.SavedConversationVeil
import com.gileskayo.seal.model.SavedDates
import com.gileskayo.seal.model.SavedListQuestion

/** The red of a destructive answer ([ Delete all ], [ Delete ]): DestructiveRed, readable on light and dark themes. */
fun Look.destructiveRed(): Color = Color(if (background.isDark) 0xFFFF8A80 else 0xFFA8261B)

/** SavedGreen: [ ✔ ] and [ Saved ], a deep green on light themes and a soft one on dark, both AAA. */
fun Look.savedGreen(): Color = Color(if (background.isDark) 0xFF9BE3B4 else 0xFF12512F)

/** UIColor.placeholderText: the search line's "Search" before she types. */
private fun Look.placeholder(): Color = if (background.isDark) Color(235, 235, 245).copy(alpha = 0.3f) else Color(60, 60, 67).copy(alpha = 0.3f)

/** SelectionColors (CaptionSelection.swift): the teal handles and the tint behind selected words. */
fun Look.selectionColors(): TextSelectionColors {
    val bg = background
    val handle = Rgba.hex(if (bg.isDark) "#6FD3C3" else "#1E7F74")
    val tint = Rgba.hex(if (bg.isDark) "#14665D" else "#1E7F74").withAlpha(if (bg.isDark) 0.6 else 0.26).composited(bg)
    return TextSelectionColors(handleColor = handle.color(), backgroundColor = tint.color())
}

/** What the saved list knows: null until the folder has been read once. */
data class SavedListUi(val look: Look, val conversations: List<SavedConversation>?, val backTitle: String = "Captions")

/**
 * Saved conversations (SavedConversationsView.swift, #118 mock-up round2/02): the captions' own background, plain rows
 * with one thin line between them, a plain underlined search line, and [ Delete all ] asked in place. "‹ Captions"
 * goes back; a row opens the conversation.
 */
@Composable
fun SavedConversationsPage(ui: SavedListUi, reduceMotion: Boolean, onBack: () -> Unit, onOpen: (String) -> Unit, onDeleteAll: () -> Unit,
                           askDeleteAll: Boolean = false) {
    val look = ui.look
    val t = Fluid.Timing(reduceMotion)
    var search by rememberSaveable { mutableStateOf("") }
    var question by remember { mutableStateOf(InPlaceQuestion<SavedListQuestion>(if (askDeleteAll) SavedListQuestion.DeleteAll else null)) }
    val all = ui.conversations
    SubPage(look, "Saved", ui.backTitle, onBack) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 8.dp, end = 8.dp, bottom = 40.dp)) {
            BasicText("Kept for 30 days, then deleted.", Modifier.padding(top = 18.dp), style = Type.style(Type.BODY, color = look.mutedColor()))
            if (all != null && all.isEmpty()) {
                BasicText("Conversations you save show up here.", Modifier.fillMaxWidth().padding(top = 24.dp),
                    style = Type.style(Type.BODY, color = look.mutedColor()))
            } else {
                SearchLine(look, search) { search = it }
                for (c in SavedConversationSearch.filter(all.orEmpty(), search)) {
                    SavedRow(c, look) { onOpen(c.id) }
                    ThinRule(look)
                }
                if (!all.isNullOrEmpty()) {
                    AnimatedContent(question.asking == SavedListQuestion.DeleteAll, Modifier.fillMaxWidth().padding(top = 26.dp),
                        transitionSpec = { fadeIn(Fluid.curve(t.fade)) togetherWith fadeOut(Fluid.curve(t.fade)) },
                        contentAlignment = Alignment.Center, label = "delete all") { asking ->
                        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                            if (asking) InPlaceQuestionView(look, "Delete all ${all.size} conversations?", "This can't be undone.",
                                yes = "Delete all", yesIsDestructive = true, no = "Keep", stacked = false,
                                onYes = { question = InPlaceQuestion(); onDeleteAll() }, onNo = { question = InPlaceQuestion() })
                            else RetroWords("Delete all", look.mutedColor(), look.background.color(), 28, "Delete all saved conversations") {
                                question = InPlaceQuestion(SavedListQuestion.DeleteAll)
                            }
                        }
                    }
                }
            }
        }
    }
}

/** A plain underlined search line: the field, 8 below it one thin line. */
@Composable
private fun SearchLine(look: Look, text: String, onChange: (String) -> Unit) {
    Column(Modifier.fillMaxWidth().padding(top = 22.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        BasicTextField(text, onChange, Modifier.fillMaxWidth().semantics { contentDescription = "Search" }, singleLine = true,
            textStyle = Type.style(Type.BODY, color = look.text.color()), cursorBrush = SolidColor(look.gear.color()),
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Search),
            decorationBox = { field ->
                Box {
                    if (text.isEmpty()) BasicText("Search", style = Type.style(Type.BODY, color = look.placeholder()))
                    field()
                }
            })
        ThinRule(look)
    }
}

/** One saved conversation in the list: when it was saved, heavy, and two muted lines of its words. */
@Composable
private fun SavedRow(c: SavedConversation, look: Look, onClick: () -> Unit) {
    val title = SavedDates.title(c.savedAt)
    Column(Modifier.fillMaxWidth()
        .clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Button, onClick = onClick)
        .semantics(mergeDescendants = true) {}
        .padding(vertical = 14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        BasicText(title, style = Type.style(Type.HEADLINE, Type.heavy, look.text.color()))
        BasicText(SavedDates.preview(c.transcript), style = Type.style(Type.BODY, color = look.mutedColor()),
            maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

/** What one saved conversation page is showing. [conversation] null: still reading it. */
data class SavedConversationUi(val look: Look, val conversation: SavedConversation?)

/**
 * One saved conversation (SavedConversationPage, #139): "‹ Saved", its words (selectable), and a dim like a paused
 * conversation's with [ Share ] over [ Delete ]. A tap clears the dim to read and copy; holding empty space (not words)
 * brings it back. [ Delete ] asks in place. [hintsShownBefore] / [onHintShown]: the hint about all that, once ever.
 */
@Composable
fun SavedConversationPage(ui: SavedConversationUi, reduceMotion: Boolean, hintsShownBefore: Int, onHintShown: () -> Unit,
                          onBack: () -> Unit, onShare: (SavedConversation) -> Unit, onDelete: (String) -> Unit,
                          startCleared: Boolean = false, showHint: Boolean = false, askDelete: Boolean = false) {
    val look = ui.look
    val c = ui.conversation
    val t = Fluid.Timing(reduceMotion)
    var veil by remember { mutableStateOf(SavedConversationVeil(isVisible = !startCleared)) }
    var hint by remember { mutableStateOf(showHint) }
    var question by remember { mutableStateOf(InPlaceQuestion<SavedListQuestion>(if (askDelete && c != null) SavedListQuestion.Delete(c.id) else null)) }
    // While the dim is up a selection can't stay under it: each time it comes back, the words start unselected.
    var dimmings by remember { mutableIntStateOf(0) }
    val list = rememberLazyListState()
    fun clear() {
        question = InPlaceQuestion()
        val (next, first) = veil.tap(hintsShownBefore)
        veil = next
        if (first) { hint = true; onHintShown() }
    }
    fun bringBack() { if (!veil.isVisible) { veil = veil.holdOnEmptySpace(); hint = false; dimmings++ } }
    SubPage(look, c?.let { SavedDates.title(it.savedAt) } ?: "", "Saved", onBack) {
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val viewport = maxHeight
            if (c != null) {
                key(dimmings) { SavedTranscriptText(c.transcript, look, list, minHeight = viewport - 58.dp, onHoldEmptySpace = ::bringBack) }
                DimLayer(veil.isVisible, look, t, onTap = ::clear, label = "Saved conversation") {
                    AnimatedContent(question.isAsking, transitionSpec = { fadeIn(Fluid.curve(t.fade)) togetherWith fadeOut(Fluid.curve(t.fade)) },
                        contentAlignment = Alignment.Center, label = "saved veil words") { asking ->
                        if (asking) InPlaceQuestionView(look, "Delete this conversation?", "This can't be undone.",
                            yes = "Delete", yesIsDestructive = true, no = "Keep", stacked = true, enabled = veil.isVisible,
                            onYes = { (question.asking as? SavedListQuestion.Delete)?.let { question = InPlaceQuestion(); onDelete(it.id) } },
                            onNo = { question = InPlaceQuestion() })
                        else Column(verticalArrangement = Arrangement.spacedBy(24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                            if (SavedConversationExport.canShare(c))
                                RetroWords("Share", look.text.color(), look.background.color(), 28, "Share this conversation", enabled = veil.isVisible) { onShare(c) }
                            RetroWords("Delete", look.text.color(), look.background.color(), 28, "Delete this conversation", enabled = veil.isVisible) {
                                question = InPlaceQuestion(SavedListQuestion.Delete(c.id))
                            }
                        }
                    }
                }
            }
            AnimatedVisibility(hint, Modifier.align(Alignment.BottomCenter).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
                enter = fadeIn(Fluid.curve(t.fade)), exit = fadeOut(Fluid.curve(t.fade))) {
                HintCapsule(look, "Hold words to copy. Hold empty space to bring back Share and Delete.")
            }
        }
    }
}

/** The hint's look, as on the paused screen: the background's colour on a capsule of the text's colour. */
@Composable
fun HintCapsule(look: Look, words: String) {
    BasicText(words, Modifier.background(look.text.color(), RoundedCornerShape(50)).padding(horizontal = 16.dp, vertical = 10.dp),
        style = Type.style(Type.FOOTNOTE, FontWeight.SemiBold, look.background.color()).copy(textAlign = TextAlign.Center))
}

/**
 * A saved conversation's words (SavedTranscriptText): one body line per caption, no gap between them, selected and
 * copied by holding a word (Android's own text selection, in the iPhone's teal). Lazy, so a transcript of hours opens at
 * once. The space under the last line fills the page, and holding it calls [onHoldEmptySpace].
 */
@Composable
fun SavedTranscriptText(transcript: String, look: Look, list: androidx.compose.foundation.lazy.LazyListState, minHeight: androidx.compose.ui.unit.Dp,
                        onHoldEmptySpace: () -> Unit) {
    val lines = remember(transcript) { SavedConversationExport.shownLines(transcript) }
    val density = LocalDensity.current
    // How much of the page is left under the last line (0 once the words fill it): the empty space she can hold.
    val filler by remember(lines, minHeight) {
        derivedStateOf {
            val info = list.layoutInfo
            val last = info.visibleItemsInfo.lastOrNull { it.index == lines.size } ?: return@derivedStateOf 0.dp
            val fromTop = last.offset - info.viewportStartOffset
            with(density) { (minHeight.toPx() + info.beforeContentPadding - fromTop).coerceAtLeast(0f).toDp() }
        }
    }
    val holdEmpty = Modifier.pointerInput(Unit) { detectTapGestures(onLongPress = { onHoldEmptySpace() }) }
    CompositionLocalProvider(LocalTextSelectionColors provides look.selectionColors()) {
        SelectionContainer {
            LazyColumn(Modifier.fillMaxSize(), state = list, contentPadding = PaddingValues(start = 8.dp, end = 8.dp, top = 18.dp)) {
                itemsIndexed(lines) { _, line ->
                    BasicText(line, Modifier.fillMaxWidth(), style = Type.style(Type.BODY, color = look.text.color()))
                }
                item(key = "empty space") {
                    Spacer(Modifier.fillMaxWidth().height(filler + 40.dp).then(holdEmpty)
                        .semantics { onClick("Show Share and Delete") { onHoldEmptySpace(); true } })
                }
            }
        }
    }
}

/**
 * A dim with words on it (DimLayer): about 86% of the theme's background over the page. Arriving, the dim lands first
 * and the words follow; leaving, the words go first and the dim lifts more slowly. A tap on the dim calls [onTap].
 */
@Composable
fun DimLayer(visible: Boolean, look: Look, t: Fluid.Timing, onTap: () -> Unit, label: String, words: @Composable () -> Unit) {
    val dim by animateFloatAsState(if (visible) 1f else 0f, Fluid.easeInOut(t.dim, if (visible) 0 else t.dimOutDelay), label = "dim")
    val shown by animateFloatAsState(if (visible) 1f else 0f, Fluid.curve(t.dimWords, if (visible) t.dimWordsInDelay else 0), label = "words")
    if (dim == 0f && shown == 0f) return
    Box(Modifier.fillMaxSize()) {
        Box(Modifier.fillMaxSize().alpha(dim).background(look.background.color().copy(alpha = 0.86f))
            .clickable(remember { MutableInteractionSource() }, indication = null, enabled = visible,
                onClickLabel = "Show the conversation", onClick = onTap)
            .semantics { contentDescription = label })
        Box(Modifier.align(Alignment.Center).alpha(shown)) { words() }
    }
}

/**
 * A question asked in place in retro words (InPlaceQuestionView): a bold line, a plain one, and the two answers, side
 * by side when they fit (else stacked), or always stacked on a dim. Nothing is boxed.
 */
@Composable
fun InPlaceQuestionView(look: Look, title: String, message: String, yes: String, yesIsDestructive: Boolean, no: String, stacked: Boolean,
                        enabled: Boolean = true, onYes: () -> Unit, onNo: () -> Unit) {
    val text = look.text.color(); val bg = look.background.color()
    val size = if (stacked) 28 else 22
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        BasicText(title, Modifier.background(bg).padding(horizontal = 6.dp).semantics { heading() },
            style = Type.style(Type.TITLE3, Type.heavy, text).copy(textAlign = TextAlign.Center))
        BasicText(message, Modifier.alpha(0.8f).background(bg).padding(horizontal = 6.dp),
            style = Type.style(16f, color = text).copy(textAlign = TextAlign.Center))
        val yesButton = @Composable { RetroWords(yes, if (yesIsDestructive) look.destructiveRed() else text, bg, size, yes, enabled, onYes) }
        val noButton = @Composable { RetroWords(no, text, bg, size, no, enabled, onNo) }
        if (stacked) Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(18.dp),
            horizontalAlignment = Alignment.CenterHorizontally) { yesButton(); noButton() }
        else Box(Modifier.padding(top = 4.dp)) {
            // ViewThatFits: HStack(spacing 14), else VStack(spacing 12).
            RowOrColumn(14.dp) { yesButton(); noButton() }
        }
    }
}

/**
 * [ Save ] → [ ✔ ] → [ Saved ] (RetroWordsText): one button whose word changes. The brackets ease narrower for ✔ and
 * wider for Saved while the word fades out and in, over saveMorph (0.4 s); the colour turns green with it.
 */
@Composable
fun MorphingRetroWords(word: String, color: Color, background: Color, sizeSp: Int, label: String, reduceMotion: Boolean, onClick: (() -> Unit)?) {
    val morph = if (reduceMotion) 200 else 400
    val swapOut = if (reduceMotion) 80 else 160; val swapInDelay = if (reduceMotion) 80 else 160; val swapIn = if (reduceMotion) 120 else 260
    val tint by animateColorAsState(color, Fluid.curve(morph), label = "save colour")
    Box(Modifier.clickable(remember { MutableInteractionSource() }, indication = null, enabled = onClick != null,
        role = if (onClick != null) Role.Button else null, onClickLabel = label) { onClick?.invoke() }
        .semantics { contentDescription = label }, contentAlignment = Alignment.Center) {
        // FeatheredPatch: a capsule of the background, 8 larger on every side, blurred 8.
        Box(Modifier.matchParentSize().blur(8.dp).clip(RoundedCornerShape(50)).background(background))
        val style = TextStyle(color = tint, fontSize = sizeSp.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
        Row(Modifier.padding(horizontal = 14.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            BasicText("[ ", style = style)
            AnimatedContent(word, transitionSpec = {
                (fadeIn(tween(swapIn, swapInDelay, Fluid.Smooth)) togetherWith fadeOut(tween(swapOut, 0, Fluid.Smooth)))
                    .using(SizeTransform(clip = false) { _, _ -> tween(morph, 0, Fluid.Smooth) })
            }, contentAlignment = Alignment.Center, label = "save word") { w -> BasicText(w, style = style, maxLines = 1, softWrap = false) }
            BasicText(" ]", style = style)
        }
    }
}
