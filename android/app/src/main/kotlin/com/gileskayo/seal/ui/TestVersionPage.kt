package com.gileskayo.seal.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.gileskayo.seal.model.Look

/**
 * Settings → Test version → Send results (#341, #440): the measurements every conversation records, sent by the share
 * sheet to MARVIN's mailbox. Test builds only, like the iPhone's TestFlight section. "‹ Settings" (or back) goes back.
 */
@Composable
fun TestVersionPage(look: Look, conversations: Int, onSend: () -> Unit, onBack: () -> Unit) {
    val text = look.text.color(); val bg = look.background.color()
    Box(Modifier.fillMaxSize().background(bg)) {
        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing).padding(horizontal = 16.dp)) {
            Box(Modifier.padding(top = 16.dp)) { PageHeader(look, "Test version", "Settings", onBack) }
            Column(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 18.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                BasicText("Seal measures caption speed, memory, battery and heat during every conversation. It keeps numbers " +
                    "only: no audio and no captions.", style = Type.style(Type.BODY, color = text))
                BasicText(if (conversations == 1) "1 conversation measured" else "$conversations conversations measured",
                    style = Type.style(Type.SUBHEADLINE, color = look.mutedColor()))
                Box(Modifier.fillMaxWidth().padding(top = 8.dp), contentAlignment = Alignment.Center) {
                    RetroWords("Send results", text, bg, 28, "Send results", onClick = onSend)
                }
            }
        }
    }
}
