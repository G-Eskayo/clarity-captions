package com.gileskayo.seal.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.gileskayo.seal.model.Look
import com.gileskayo.seal.model.Rgba
import com.gileskayo.seal.packs.SetupCopy
import com.gileskayo.seal.packs.SetupState
import kotlinx.coroutines.delay

/** Muted secondary text, readable on every theme (the iPhone's `mutedColor`). */
fun Look.muted(): Rgba = if (background.isDark) Rgba.hex("#B9B3A6") else Rgba.hex("#56625F")

/**
 * Getting the caption language ready (#437): the iPhone's first-run speech-model step (FirstRunView.swift). The title,
 * the reason under it, a progress bar in the gear colour with the whole percent under it, and the big gummy button when
 * it stopped. Words fade between states. Checking shows nothing for its first half second, so a pack that is already
 * checked opens straight to the captions with no flash.
 */
@Composable
fun SetupScreen(look: Look, state: SetupState, reduceMotion: Boolean, onButton: () -> Unit) {
    val copy = SetupCopy.of(state)
    val muted = look.muted().color()
    var shown by remember { mutableStateOf(state !is SetupState.Checking) }
    LaunchedEffect(Unit) { delay(500); shown = true }
    val t = Fluid.Timing(reduceMotion)
    Box(Modifier.fillMaxSize().background(look.background.color())) {
        if (!shown) return@Box
        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing).padding(start = 24.dp, end = 24.dp, bottom = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally) {
            Spacer(Modifier.weight(1f).height(40.dp))
            // One key per screen of words, so the old words fade out and the new fade in (the iPhone's screenID).
            AnimatedContent(copy.title to copy.message, transitionSpec = { fadeIn(Fluid.curve(t.fade)) togetherWith fadeOut(Fluid.curve(t.fade)) },
                label = "setup-words") { (title, message) ->
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    BasicText(title, style = TextStyle(color = look.text.color(), fontSize = 28.sp, fontWeight = FontWeight.Bold,
                        textAlign = TextAlign.Center), modifier = Modifier.fillMaxWidth().semantics { heading() })
                    BasicText(message, style = TextStyle(color = muted, fontSize = 20.sp, textAlign = TextAlign.Center),
                        modifier = Modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite })
                }
            }
            when (state) {
                is SetupState.Downloading -> {
                    ProgressBar(state.progress, look, Modifier.padding(start = 40.dp, end = 40.dp, top = 24.dp))
                    BasicText(SetupCopy.percent(state.progress), style = TextStyle(color = muted, fontSize = 17.sp,
                        fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, fontFeatureSettings = "tnum"),
                        modifier = Modifier.padding(top = 12.dp))
                }
                SetupState.Checking -> Spinner(look, Modifier.padding(top = 24.dp))
                else -> Unit
            }
            Spacer(Modifier.weight(1f).height(40.dp))
            copy.button?.let { GummyButton(it, look, onButton) }
        }
    }
}

/** The iPhone's linear ProgressView: a 4 dp rounded track, filled in the gear colour. */
@Composable
internal fun ProgressBar(progress: Double, look: Look, modifier: Modifier) {
    val p = progress.coerceIn(0.0, 1.0).toFloat()
    val track = look.text.withAlpha(0.15).composited(look.background).color()
    Canvas(modifier.fillMaxWidth().height(4.dp).semantics {
        progressBarRangeInfo = ProgressBarRangeInfo(p, 0f..1f)
        contentDescription = "Download " + SetupCopy.percent(progress)
    }) {
        val r = androidx.compose.ui.geometry.CornerRadius(size.height / 2)
        drawRoundRect(track, cornerRadius = r)
        if (p > 0f) drawRoundRect(look.gear.color(), size = Size(size.width * p, size.height), cornerRadius = r)
    }
}

/** The iPhone's spinning ProgressView, in the gear colour. */
@Composable
private fun Spinner(look: Look, modifier: Modifier) {
    val turn by rememberInfiniteTransition(label = "spin").animateFloat(0f, 360f,
        infiniteRepeatable(tween(1000, easing = LinearEasing), RepeatMode.Restart), label = "turn")
    Canvas(modifier.size(28.dp).semantics { contentDescription = "Getting ready" }) {
        val w = 3.dp.toPx()
        drawArc(look.gear.color(), startAngle = turn, sweepAngle = 270f, useCenter = false,
            topLeft = Offset(w / 2, w / 2), size = Size(size.width - w, size.height - w), style = Stroke(w, cap = StrokeCap.Round))
    }
}

/** The approved button A (#105, #113): the same gummy pill as Start captions, 60 tall, its label in the background colour. */
@Composable
private fun GummyButton(title: String, look: Look, onClick: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    val down by source.collectIsPressedAsState()
    val sink by animateDpAsState(if (down) 2.dp else 0.dp, spring(dampingRatio = 0.55f, stiffness = 800f), label = "sink")
    val shape = RoundedCornerShape(30.dp)
    Box(Modifier.fillMaxWidth().height(63.dp)) {
        Box(Modifier.offset(y = 3.dp).fillMaxWidth().height(60.dp).clip(shape).background(look.text.gummyLip.color()))
        Box(Modifier.offset(y = sink).fillMaxWidth().height(60.dp).clip(shape).background(look.text.color())
            .clickable(source, indication = null, role = Role.Button, onClick = onClick), contentAlignment = Alignment.Center) {
            BasicText(title, style = TextStyle(color = look.background.color(), fontSize = 20.sp, fontWeight = FontWeight.Bold,
                textAlign = TextAlign.Center), maxLines = 1, modifier = Modifier.alpha(1f))
        }
    }
}
