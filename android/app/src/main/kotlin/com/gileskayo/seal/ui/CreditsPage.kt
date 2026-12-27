package com.gileskayo.seal.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.gileskayo.seal.model.CreditsEntry
import com.gileskayo.seal.model.Look

/**
 * Third-party credits (AboutCreditsView.swift, #120): a short intro, then a name and one line per entry with one thin
 * line between them, and the full licence texts one tap further. No boxes, no links per entry.
 */
@Composable
fun CreditsPage(look: Look, onBack: () -> Unit, onLicenseText: () -> Unit) {
    SubPage(look, "Credits", "Settings", onBack) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 8.dp, end = 8.dp, bottom = 40.dp)) {
            BasicText(CreditsEntry.INTRO, Modifier.padding(top = 18.dp, bottom = 10.dp), style = Type.style(Type.BODY, color = look.mutedColor()))
            CreditsEntry.all.forEachIndexed { i, entry ->
                if (i > 0) ThinRule(look)
                Column(Modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) {},
                    verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    BasicText(entry.name, style = Type.style(Type.HEADLINE, Type.heavy, look.text.color()))
                    BasicText(entry.line, style = Type.style(Type.SUBHEADLINE, color = look.mutedColor()))
                }
            }
            ThinRule(look)
            // The complete licence texts ship inside the app, so they can be read with no network.
            Box(Modifier.padding(top = 6.dp).heightIn(min = 48.dp)
                .clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Button, onClick = onLicenseText),
                contentAlignment = Alignment.CenterStart) {
                BasicText("Full license texts ›", style = Type.style(Type.BODY, FontWeight.Bold, look.gear.color()))
            }
        }
    }
}

/** The app's NOTICE.md (assets), read as it is: every licence in full, selectable. */
@Composable
fun LicenseTextPage(look: Look, text: String, onBack: () -> Unit) {
    SubPage(look, "License text", "Credits", onBack) {
        SelectionContainer {
            BasicText(text, Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 8.dp, vertical = 18.dp),
                style = Type.style(Type.FOOTNOTE, color = look.text.color(), family = FontFamily.Monospace))
        }
    }
}

@Composable
internal fun SubPage(look: Look, title: String, back: String, onBack: () -> Unit, content: @Composable () -> Unit) {
    Box(Modifier.fillMaxSize().background(look.background.color())) {
        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing).padding(horizontal = 16.dp)) {
            Box(Modifier.padding(top = 16.dp)) { PageHeader(look, title, back, onBack) }
            content()
        }
    }
}
