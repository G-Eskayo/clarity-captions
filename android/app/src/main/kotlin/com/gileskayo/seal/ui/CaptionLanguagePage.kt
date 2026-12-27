package com.gileskayo.seal.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.text.BasicText
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.gileskayo.seal.model.CaptionLanguageList
import com.gileskayo.seal.model.CaptionLanguageSwitch
import com.gileskayo.seal.model.Lang
import com.gileskayo.seal.model.LanguageWords
import com.gileskayo.seal.model.Look
import java.text.Collator

/**
 * The language people around her speak (Apps/Spike/Sources/CaptionLanguagePage.swift, #37 / #419): a short intro,
 * then one row per language, its own name and what choosing it means, one thin line between rows. The chosen language
 * stays first; the rest read in alphabetical order. Same page style as Credits.
 */
@Composable
fun CaptionLanguagePage(look: Look, rows: List<CaptionLanguageList.Row>, download: CaptionLanguageSwitch.Phase, words: LanguageWords,
                        onBack: () -> Unit, onChoose: (Lang) -> Unit, onUseMobileData: () -> Unit, scrollToRow: String? = null) {
    val list = rememberLazyListState()
    LaunchedEffect(scrollToRow, rows.size) {
        val i = rows.indexOfFirst { it.id == scrollToRow }
        if (i >= 0) {   // item 0 is the intro; the row about in the middle, as the iPhone's scrollTo(anchor: .center)
            list.scrollToItem(i + 1)
            list.scrollBy(-(list.layoutInfo.viewportSize.height / 2f) + 120f)
        }
    }
    Box(Modifier.fillMaxSize().background(look.background.color())) {
        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing).padding(horizontal = 16.dp)) {
            Box(Modifier.padding(top = 16.dp)) { PageHeader(look, "Caption language", "Settings", onBack) }
            LazyColumn(Modifier.fillMaxSize(), state = list, contentPadding = androidx.compose.foundation.layout.PaddingValues(start = 8.dp, end = 8.dp, bottom = 40.dp)) {
                item(key = "intro") {
                    Column {
                        BasicText("Pick the language people around you speak. Seal captions it.", Modifier.padding(top = 18.dp, bottom = 10.dp),
                            style = Type.style(Type.BODY, color = look.mutedColor()))
                        CaptionLanguageDownloadLine(look, download, words, onUseMobileData)
                    }
                }
                itemsIndexed(rows, key = { _, r -> r.id }) { i, row ->
                    if (i > 0) ThinRule(look)
                    LanguageRow(look, row, words) { onChoose(row.lang) }
                }
            }
        }
    }
}

@Composable
private fun LanguageRow(look: Look, row: CaptionLanguageList.Row, words: LanguageWords, onClick: () -> Unit) {
    val name = words.captionName(row.lang)
    val detail = detail(row, words)
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp)
        .clickable(remember { MutableInteractionSource() }, indication = null, enabled = row.supported, role = Role.Button, onClick = onClick)
        .semantics(mergeDescendants = true) { selected = row.isCurrent; contentDescription = "$name, $detail" }
        .padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            BasicText(name, style = Type.style(Type.HEADLINE, Type.heavy, look.text.color()))
            BasicText(detail, style = Type.detailLine(look.mutedColor()))
        }
        if (row.isCurrent) HeavyCheck(look.gear.color(), 17f)
    }
}

/** Its own name (so the other person can find theirs), then what choosing it means. */
fun detail(row: CaptionLanguageList.Row, words: LanguageWords): String {
    val parts = mutableListOf<String>()
    words.captionOwnName(row.lang)?.let { parts += it }
    parts += when {
        !row.supported -> "Not on this ${words.deviceWord} any more"
        row.onDevice -> "On this ${words.deviceWord}"
        else -> "Downloads once"
    }
    if (row.isEarly) parts += "early: more mistakes"
    // A left-to-right mark first: a line starting "עברית" would otherwise read right to left, its parts reversed.
    return "\u200E" + parts.joinToString(" · ")
}

/** The page's order (CaptionLanguagePage.loadRows): the chosen language first, the rest by name in her alphabet. */
fun orderedRows(rows: List<CaptionLanguageList.Row>, words: LanguageWords, collator: Collator): List<CaptionLanguageList.Row> {
    val first = rows.firstOrNull() ?: return rows
    return listOf(first) + rows.drop(1).sortedWith { a, b -> collator.compare(words.captionName(a.lang), words.captionName(b.lang)) }
}

