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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.gileskayo.seal.model.Look

/**
 * Until Settings is built (plan step 6), the gear opens this: the iPhone's Settings → "Test version" section on its own,
 * so testers can send the measurements every conversation records. [ Captions ] (or the back gesture) goes back.
 */
@Composable
fun TestVersionPage(look: Look, conversations: Int, onSend: () -> Unit, onBack: () -> Unit) {
    val text = look.text.color(); val bg = look.background.color()
    Box(Modifier.fillMaxSize().background(bg).windowInsetsPadding(WindowInsets.safeDrawing).padding(16.dp)) {
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            RetroWords("‹ Captions", look.gear.color(), bg, 17, "Back to captions", onClick = onBack)
            BasicText("Test version", style = TextStyle(color = text, fontSize = 28.sp, fontWeight = FontWeight.Bold))
            BasicText("Seal measures caption speed, memory, battery and heat during every conversation. It keeps numbers " +
                "only: no audio and no captions.", style = TextStyle(color = text, fontSize = 17.sp))
            BasicText(if (conversations == 1) "1 conversation measured" else "$conversations conversations measured",
                style = TextStyle(color = text, fontSize = 15.sp), modifier = Modifier.alpha(0.7f))
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                RetroWords("Send results", text, bg, 28, "Send results", onClick = onSend)
            }
            BasicText("The rest of Settings comes in a later test build.", style = TextStyle(color = text, fontSize = 13.sp),
                modifier = Modifier.alpha(0.7f))
        }
    }
}
