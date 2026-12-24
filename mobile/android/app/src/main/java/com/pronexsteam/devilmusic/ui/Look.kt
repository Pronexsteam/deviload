package com.pronexsteam.devilmusic.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.pronexsteam.devilmusic.R
import com.pronexsteam.devilmusic.player.Playback

/** Colours. Red is only for what is alive: the progress, a like, the song that plays. A choice is a lighter tone. */
object Ink {
    val night = Color(0xFF0B0A0C)
    val raised = Color(0xFF17151A)
    val sheet = Color(0xFF1A181D)
    val white = Color(0xFFF6F3F1)
    val soft = Color(0xB3F6F3F1)
    val faint = Color(0x80F6F3F1)
    val plate = Color(0x14FFFFFF)
    val chosen = Color(0x29FFFFFF)
    val line = Color(0x14FFFFFF)
    val alive = Color(0xFFFF3B4E)
}

private val Onest = FontFamily(
    Font(R.font.onest_regular, FontWeight.Normal), Font(R.font.onest_medium, FontWeight.Medium),
    Font(R.font.onest_semibold, FontWeight.SemiBold), Font(R.font.onest_bold, FontWeight.Bold),
)

/** Type: one family, few sizes. */
object Type {
    private fun of(size: Int, line: Int, weight: FontWeight, tight: Float = 0f) = TextStyle(fontFamily = Onest, fontSize = size.sp, lineHeight = line.sp, fontWeight = weight, letterSpacing = tight.sp, color = Ink.white)
    val page = of(30, 36, FontWeight.Bold, -0.6f)
    val title = of(22, 28, FontWeight.SemiBold, -0.3f)
    val shelf = of(19, 24, FontWeight.SemiBold, -0.2f)
    val row = of(15, 20, FontWeight.Medium)
    val body = of(15, 21, FontWeight.Normal)
    val key = of(15, 20, FontWeight.SemiBold)
    val small = of(13, 17, FontWeight.Normal)
    val tiny = of(11, 14, FontWeight.Medium)
    val digits = small.copy(fontFeatureSettings = "tnum")
    val sung = of(27, 35, FontWeight.Bold, -0.4f)
}

/** Glass without a blur of what is under it: a light plate with a rim that is brighter at the top. */
fun Modifier.glass(shape: Shape, tone: Color = Color(0xE61D1A21)): Modifier = this
    .clip(shape)
    .background(tone)
    .background(Brush.verticalGradient(0f to Color(0x17FFFFFF), 0.55f to Color(0x05FFFFFF), 1f to Color(0x0AFFFFFF)))
    .border(0.7.dp, Brush.verticalGradient(listOf(Color(0x3DFFFFFF), Color(0x0FFFFFFF))), shape)

/** A press sinks the thing a little under the finger; a long press opens its menu. */
fun Modifier.press(enabled: Boolean = true, sink: Float = 0.96f, label: String? = null, onLong: (() -> Unit)? = null, onClick: () -> Unit): Modifier = composed {
    val touch = remember { MutableInteractionSource() }
    val down by touch.collectIsPressedAsState()
    val haptic = LocalHapticFeedback.current
    val scale by animateFloatAsState(if (down) sink else 1f, spring(dampingRatio = 0.75f, stiffness = 900f), label = "press")
    graphicsLayer { scaleX = scale; scaleY = scale; alpha = if (scale < 1f) 1f - (1f - scale) * 3f else 1f }
        .combinedClickable(interactionSource = touch, indication = null, enabled = enabled, role = Role.Button, onClickLabel = label,
            onLongClick = onLong?.let { { haptic.performHapticFeedback(HapticFeedbackType.LongPress); it() } }, onClick = onClick)
}

/** The position in the song, new for every frame while it plays. Read it while drawing, not while composing. */
@Composable
fun rememberPosition(running: Boolean = true): State<Double> = produceState(Playback.position, running, Playback.jumps, Playback.isPlaying, Playback.phase) {
    value = Playback.position
    while (running && Playback.isPlaying) withFrameNanos { value = Playback.position }
}

fun mix(a: Float, b: Float, part: Float) = a + (b - a) * part
