package com.gileskayo.seal.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.gileskayo.seal.model.CaptionAlphabet
import com.gileskayo.seal.model.CaptionFont
import com.gileskayo.seal.model.CaptionLanguageSwitch
import com.gileskayo.seal.model.CaptionStyle
import com.gileskayo.seal.model.CaptionTextSize
import com.gileskayo.seal.model.IdleStopSetting
import com.gileskayo.seal.model.Lang
import com.gileskayo.seal.model.LanguageWords
import com.gileskayo.seal.model.Look
import com.gileskayo.seal.model.SerbianScript
import com.gileskayo.seal.packs.DownloadProblem

/** What Settings shows for the caption language (the iPhone's LanguageSettingsState, without translation: 1.1). */
data class LanguageUi(
    val captions: Lang,
    /** No language picked yet: captions follow the phone's language. */
    val followsDevice: Boolean,
    /** Only while captions are in Serbian. */
    val serbianScript: SerbianScript? = null,
    val download: CaptionLanguageSwitch.Phase = CaptionLanguageSwitch.Phase.Ready,
)

data class SettingsUi(
    val style: CaptionStyle,
    val idleStop: IdleStopSetting,
    val language: LanguageUi,
    val words: LanguageWords,
    /** Test builds only (the iPhone's TestFlight section): conversations measured and not yet sent. */
    val testVersion: Int? = null,
    /** Debug screenshots: the section to scroll to ("lettering", "language", "about", ...). */
    val scrollTo: String? = null,
)

class SettingsActions(
    val onGear: () -> Unit,
    val onStyle: (CaptionStyle) -> Unit,
    val onIdleStop: (IdleStopSetting) -> Unit,
    val onChooseCaptionLanguage: () -> Unit,
    val onSerbianScript: (SerbianScript) -> Unit,
    val onUseMobileData: () -> Unit,
    val onTestVersion: () -> Unit,
    val onPrivacyPolicy: () -> Unit,
    val onHelp: () -> Unit,
    val onCredits: () -> Unit,
)

/**
 * The iPhone's Settings page (Apps/Spike/Sources/SettingsPage.swift, design #96 / #118): on the captions' own
 * background, the gear staying exactly where it was, "Settings" in the middle of the same row. No borders or boxes,
 * one thin line between sections. 1.1 has no translation (ADR 0034), so its section is absent as on the iPhone.
 */
@Composable
fun SettingsPage(ui: SettingsUi, act: SettingsActions) {
    val look = ui.style.look
    val scroll = rememberScrollState()
    val sections = remember { mutableStateMapOf<String, Int>() }
    val target = ui.scrollTo?.let { sections[it] }
    LaunchedEffect(ui.scrollTo, target) { target?.let { scroll.scrollTo(it) } }
    fun Modifier.section(id: String) = onGloballyPositioned { sections[id] = it.positionInParent().y.toInt() }
    Box(Modifier.fillMaxSize().background(look.background.color())) {
        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
            Header(look, act.onGear)
            Column(Modifier.fillMaxWidth().verticalScroll(scroll).padding(start = 20.dp, end = 20.dp, bottom = 30.dp)) {
                Preview(ui, Modifier.section("preview"))
                Section(look, "Colors", first = true) { ColorsRow(ui.style, act.onStyle) }
                Section(look, "Size") { SizeRow(ui.style, act.onStyle) }
                Section(look, "Lettering", Modifier.section("lettering"),
                    note = "OpenDyslexic was made for people with dyslexia. Atkinson Hyperlegible was designed by the Braille Institute for low vision.") {
                    LetteringRows(ui.style, act.onStyle)
                    ui.style.font.missingLettersNote(shownAlphabet(ui))?.let {
                        BasicText(it, style = Type.style(13f, color = look.mutedColor()).copy(lineHeight = 17.5.sp))
                    }
                }
                Section(look, "Stop when it's quiet", Modifier.section("idleStop")) { IdleStopRow(look, ui.idleStop, act.onIdleStop) }
                ui.testVersion?.let { TestVersionSection(look, it, act.onTestVersion, Modifier.section("betaFeedback")) }
                Section(look, "Caption language", Modifier.section("language"),
                    note = "Seal captions the language people are speaking. Change it when you're somewhere they speak another language.") {
                    CaptionLanguageRow(look, ui.language, ui.words, act.onChooseCaptionLanguage)
                    ui.language.serbianScript?.let { SerbianScriptRow(look, it, act.onSerbianScript) }
                    CaptionLanguageDownloadLine(look, ui.language.download, ui.words, act.onUseMobileData)
                }
                Section(look, "About", Modifier.section("about")) { AboutRows(look, act) }
            }
        }
    }
}

/** The letters the captions being read are written in (#400). */
private fun shownAlphabet(ui: SettingsUi): CaptionAlphabet =
    CaptionAlphabet.of(ui.language.serbianScript?.applied(ui.language.captions) ?: ui.language.captions)

/** Mock-up round2/01 frame 4: the gear where it was on the captions screen, "Settings" centred on the same row. */
@Composable
private fun Header(look: Look, onGear: () -> Unit) {
    Box(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 16.dp).height(44.dp), contentAlignment = Alignment.Center) {
        BasicText("Settings", Modifier.semantics { heading() }, style = Type.style(20f, Type.heavy, look.text.color()), maxLines = 1)
        Row(Modifier.fillMaxWidth()) {
            val source = remember { MutableInteractionSource() }
            val pressed by source.collectIsPressedAsState()
            Box(Modifier.size(44.dp).clickable(source, indication = null, role = Role.Button, onClick = onGear)
                .semantics { contentDescription = "Back to captions" }, contentAlignment = Alignment.Center) {
                Image(rememberVectorPainter(Icons.Outlined.Settings), null, colorFilter = ColorFilter.tint(look.gear.color()),
                    modifier = Modifier.size(26.dp).alpha(if (pressed) 0.5f else 1f))
            }
            Spacer(Modifier.weight(1f))
        }
    }
}

@Composable
private fun Section(look: Look, title: String, modifier: Modifier = Modifier, first: Boolean = false, note: String? = null,
                    content: @Composable ColumnScope.() -> Unit) {
    val rule = look.rule()
    Column(modifier.fillMaxWidth().drawBehind { if (!first) drawRect(rule, size = size.copy(height = 1.dp.toPx())) }
        .padding(start = 4.dp, end = 4.dp, top = 18.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        BasicText(title, Modifier.semantics { heading() }, style = Type.style(14f, Type.heavy, look.mutedColor()).copy(letterSpacing = 0.6.sp))
        content()
        note?.let { BasicText(it, style = Type.style(13f, color = look.mutedColor()).copy(lineHeight = 17.5.sp)) }
    }
}

/** A live sample drawn exactly as a caption looks on the captions screen (#137), with a rule above it. */
@Composable
private fun Preview(ui: SettingsUi, modifier: Modifier) {
    val look = ui.style.look
    val rule = look.rule()
    val l = ui.language
    val original = LanguageWords.sample(l.serbianScript?.applied(l.captions) ?: l.captions) ?: LanguageWords.FALLBACK_SAMPLE
    val alphabet = shownAlphabet(ui)
    Column(modifier.fillMaxWidth().drawBehind { drawRect(rule, size = size.copy(height = 1.dp.toPx())) }
        .padding(start = 4.dp, end = 4.dp, top = 16.dp, bottom = 6.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        BasicText("HOW YOUR CAPTIONS WILL LOOK", Modifier.alpha(0.7f).semantics { heading() },
            style = Type.style(Type.FOOTNOTE, Type.heavy, look.text.color()))
        Column(Modifier.semantics(mergeDescendants = true) { contentDescription = "Sample caption: Speaker 1, Let's book a table for seven." },
            verticalArrangement = Arrangement.spacedBy(2.dp)) {
            BasicText("Speaker 1", style = Type.style(Type.HEADLINE, FontWeight.SemiBold, look.speakers[0].color()))
            BasicText(original, style = captionTextStyle(ui.style, original, alphabet))
        }
    }
}

/** The caption lettering and size, exactly as the captions screen draws a line (CaptionStyle.font(for:text:in:)).
 *  The size follows the phone's font size in a straight line, as the iPhone's follows Dynamic Type
 *  (SystemTextSizeCategory.scale): sp alone would go through Android 14's non-linear curve, which grows a 28 sp caption
 *  by about 4 % at the largest setting where the iPhone grows it by 35 %. */
@Composable
fun captionTextStyle(style: CaptionStyle, text: String, alphabet: CaptionAlphabet, italic: Boolean = false,
                     tablet: Boolean = false): TextStyle {
    val density = androidx.compose.ui.platform.LocalDensity.current
    val size = with(density) { (style.size.sp(tablet).toFloat() * density.fontScale).dp.toSp() }
    return TextStyle(color = style.look.text.color(), fontSize = size, fontFamily = style.font.drawn(alphabet, text).family(),
        fontStyle = if (italic) FontStyle.Italic else FontStyle.Normal)
}

@Composable
private fun ColorsRow(style: CaptionStyle, onStyle: (CaptionStyle) -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        for (preset in Look.all) {
            val selected = style.look.id == preset.id
            Column(Modifier.weight(1f).clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Button) {
                onStyle(style.applying(preset))
            }.semantics(mergeDescendants = true) { contentDescription = preset.name + if (selected) ", selected" else "" },
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
                val shape = RoundedCornerShape(15.dp)
                Box(Modifier.size(46.dp).shadow(1.5.dp, shape, ambientColor = Color.Black.copy(alpha = 0.18f), spotColor = Color.Black.copy(alpha = 0.18f))
                    .background(preset.background.color(), shape), contentAlignment = Alignment.Center) {
                    // Fixed: it sits in a fixed 46-pt swatch, whatever the phone's font size.
                    BasicText("Aa", style = TextStyle(color = preset.text.color(), fontSize = with(androidx.compose.ui.platform.LocalDensity.current) { 17.dp.toSp() },
                        fontWeight = Type.heavy))
                }
                // .lineLimit(1).minimumScaleFactor(0.7): at a big font size "Sea Glass" shrinks to fit instead of clipping.
                BasicText(preset.name, style = Type.style(11f, FontWeight.SemiBold, style.look.text.color()), maxLines = 1, softWrap = false,
                    overflow = TextOverflow.Clip,
                    autoSize = androidx.compose.foundation.text.TextAutoSize.StepBased(minFontSize = 7.7.sp, maxFontSize = 11.sp, stepSize = 0.25.sp))
                Check(style.look, 13f, Modifier.alpha(if (selected) 1f else 0f).height(16.dp))
            }
        }
    }
}

/** The SF Symbol "checkmark" at .heavy, in the gear's colour, the size of the text beside it. */
@Composable
private fun Check(look: Look, sizeSp: Float, modifier: Modifier = Modifier) = HeavyCheck(look.gear.color(), sizeSp, modifier)

@Composable
private fun SizeRow(style: CaptionStyle, onStyle: (CaptionStyle) -> Unit) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        SizeButton(style.look, "A−", 22f, "Smaller text", style.size == CaptionTextSize.SMALLEST, Modifier.weight(1f)) { onStyle(style.copy(size = style.size.smaller())) }
        SizeButton(style.look, "A+", 26f, "Larger text", style.size == CaptionTextSize.LARGEST, Modifier.weight(1f)) { onStyle(style.copy(size = style.size.larger())) }
    }
}

@Composable
private fun SizeButton(look: Look, title: String, points: Float, label: String, disabled: Boolean, modifier: Modifier, onClick: () -> Unit) {
    Box(modifier.heightIn(min = 56.dp).alpha(if (disabled) 0.45f else 1f).background(look.softFill(), RoundedCornerShape(18.dp))
        .clickable(remember { MutableInteractionSource() }, indication = null, enabled = !disabled, role = Role.Button, onClick = onClick)
        .semantics { contentDescription = label }, contentAlignment = Alignment.Center) {
        BasicText(title, style = Type.style(points, Type.heavy, look.text.color()))
    }
}

@Composable
private fun LetteringRows(style: CaptionStyle, onStyle: (CaptionStyle) -> Unit) {
    val look = style.look
    Column {
        for (f in CaptionFont.entries) {
            val selected = style.font == f
            Row(Modifier.fillMaxWidth().clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Button) {
                onStyle(style.copy(font = f))
            }.semantics(mergeDescendants = true) {
                contentDescription = f.label + (if (f == CaptionFont.standard) ", default" else "") + (if (selected) ", selected" else "")
            }.padding(vertical = 9.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                BasicText(f.label, style = TextStyle(color = look.text.color(), fontSize = 18.sp, fontFamily = f.family()))
                if (f == CaptionFont.standard) BasicText("· default", style = Type.style(12f, FontWeight.Bold, look.mutedColor()))
                Spacer(Modifier.weight(1f))
                Check(look, 18f, Modifier.alpha(if (selected) 1f else 0f))
            }
        }
    }
}

@Composable
private fun IdleStopRow(look: Look, chosen: IdleStopSetting, onChoose: (IdleStopSetting) -> Unit) {
    RowOrColumn(8.dp) {
        for (option in IdleStopSetting.entries) {
            val selected = option == chosen
            Pill(look, option.shortTitle, selected, option.title + if (selected) ", selected" else "") { onChoose(option) }
        }
    }
}

/** #204: Serbian's two scripts, each written in itself, in the same pills as "Stop when it's quiet". */
@Composable
private fun SerbianScriptRow(look: Look, chosen: SerbianScript, onChoose: (SerbianScript) -> Unit) {
    RowOrColumn(8.dp) {
        for (script in SerbianScript.entries) {
            val selected = script == chosen
            val name = if (script == SerbianScript.CYRILLIC) "Cyrillic" else "Latin"
            Pill(look, if (script == SerbianScript.CYRILLIC) "Ћирилица" else "Latinica", selected,
                "Write captions in $name" + if (selected) ", selected" else "") { onChoose(script) }
        }
    }
}

/** Test builds only (the iPhone's TestFlight-only section, ADR 0023): Send results, with how many are waiting. */
@Composable
private fun TestVersionSection(look: Look, conversations: Int, onOpen: () -> Unit, modifier: Modifier) {
    val rule = look.rule()
    Column(modifier.fillMaxWidth().drawBehind { drawRect(rule, size = size.copy(height = 1.dp.toPx())) }
        .padding(start = 4.dp, end = 4.dp, top = 18.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            BasicText("Test version", Modifier.semantics { heading() }, style = Type.style(14f, Type.heavy, look.mutedColor()).copy(letterSpacing = 0.6.sp))
            BasicText("Closed test only", Modifier.background(Color(if (look.background.isDark) 0xFF1F6F6B else 0xFF4FB3A9), CircleShape)
                .padding(horizontal = 9.dp, vertical = 3.dp), style = Type.style(12f, Type.heavy, Color.White))
        }
        val enabled = conversations > 0
        Row(Modifier.fillMaxWidth().alpha(if (enabled) 1f else 0.5f)
            .clickable(remember { MutableInteractionSource() }, indication = null, enabled = enabled, role = Role.Button, onClick = onOpen),
            verticalAlignment = Alignment.CenterVertically) {
            BasicText("Send results", style = Type.style(18f, Type.heavy, look.gear.color()))
            Spacer(Modifier.weight(1f))
            BasicText((if (conversations == 1) "1 conversation" else "$conversations conversations") + " ›", style = Type.style(Type.BODY, color = look.mutedColor()))
        }
        BasicText("Measurements like lag, memory and battery. Never what anyone said.", style = Type.style(13f, color = look.mutedColor()).copy(lineHeight = 17.5.sp))
    }
}

@Composable
private fun CaptionLanguageRow(look: Look, l: LanguageUi, words: LanguageWords, onChoose: () -> Unit) {
    val name = words.captionName(l.captions)
    Row(Modifier.fillMaxWidth().clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Button, onClick = onChoose)
        .semantics(mergeDescendants = true) { contentDescription = "Caption language, $name" },
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            BasicText(name, Modifier.weight(1f, fill = false), style = Type.style(18f, Type.heavy, look.text.color()))
            if (l.followsDevice) BasicText("· matches this ${words.deviceWord}", style = Type.style(12f, FontWeight.Bold, look.mutedColor()))
        }
        BasicText("›", style = Type.style(20f, Type.heavy, look.mutedColor()))
    }
}

/** A caption language on its way (#37): real progress in plain words, or what went wrong. Nothing when there's none. */
@Composable
fun CaptionLanguageDownloadLine(look: Look, phase: CaptionLanguageSwitch.Phase, words: LanguageWords, onUseMobileData: () -> Unit) {
    when (phase) {
        CaptionLanguageSwitch.Phase.Ready -> Unit
        is CaptionLanguageSwitch.Phase.Downloading -> Column(Modifier.padding(vertical = 8.dp).semantics(mergeDescendants = true) {},
            verticalArrangement = Arrangement.spacedBy(6.dp)) {
            ProgressBar(phase.progress, look, Modifier)
            BasicText("Downloading ${words.captionName(phase.lang)} · ${(phase.progress.coerceIn(0.0, 1.0) * 100 + 1e-4).toInt()}%",
                style = Type.style(Type.SUBHEADLINE, FontWeight.SemiBold, look.mutedColor()))
        }
        is CaptionLanguageSwitch.Phase.Failed -> Column(Modifier.padding(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            BasicText(phase.problem.message(words.captionName(phase.lang)), style = Type.style(Type.SUBHEADLINE, FontWeight.SemiBold, look.mutedColor()))
            if (phase.problem is DownloadProblem.MobileData) {
                Box(Modifier.heightIn(min = 44.dp).offset(x = (-14).dp), contentAlignment = Alignment.CenterStart) {   // its bracket lines up with the words above
                    RetroWords(phase.problem.button, look.gear.color(), Color.Transparent, 15, phase.problem.button, onClick = onUseMobileData)
                }
            }
        }
    }
}

@Composable
private fun AboutRows(look: Look, act: SettingsActions) {
    Column {
        AboutRow(look, "Privacy policy", "Opens in your browser", act.onPrivacyPolicy)
        AboutRow(look, "Help and contact", "Opens in your browser", act.onHelp)
        AboutRow(look, "Credits", null, act.onCredits)
    }
}

@Composable
private fun AboutRow(look: Look, title: String, hint: String?, onClick: () -> Unit) {
    Box(Modifier.clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Button, onClickLabel = hint, onClick = onClick)
        .padding(vertical = 7.dp)) {
        BasicText(title, style = Type.style(Type.BODY, FontWeight.SemiBold, look.gear.color()))
    }
}

