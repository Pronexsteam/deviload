package com.pronexsteam.devilmusic.ui

import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.data.Settings
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

val TABS = 60.dp

@Composable
fun Root() {
    DevilApp.startFailure?.let { failure -> Box(Modifier.fillMaxSize().background(Ink.night).padding(32.dp), Alignment.Center) { Words(failure, Type.body, lines = 12, align = TextAlign.Center) }; return }
    val scope = rememberCoroutineScope()
    // How far the full player has risen over the pages: 0 is the bar, 1 is the whole screen.
    val rise = remember { Animatable(if (Nav.player) 1f else 0f) }
    val up by remember { derivedStateOf { rise.value > 0.001f } }
    var face by remember { mutableStateOf(Face.COVER) }
    suspend fun settle(open: Boolean) { Nav.player = open; rise.animateTo(if (open) 1f else 0f, tween(if (open) 420 else 320, easing = FastOutSlowInEasing)) }
    LaunchedEffect(Nav.player) { if ((rise.targetValue == 1f) != Nav.player) settle(Nav.player) }

    BoxWithConstraints(Modifier.fillMaxSize().background(Ink.night)) {
        val high = constraints.maxHeight.toFloat()
        val drag = rememberDraggableState { delta -> scope.launch { rise.snapTo((rise.value - delta / high).coerceIn(0f, 1f)) } }
        val stop: suspend (Float) -> Unit = { speed -> settle(if (speed < -900) true else if (speed > 900) false else rise.value > 0.5f) }

        // The pages step back a little while the player is over them.
        Box(Modifier.fillMaxSize().graphicsLayer { val s = 1f - rise.value * 0.04f; scaleX = s; scaleY = s; alpha = 1f - rise.value * 0.5f }) {
            PageLight()
            Pages()
            Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().background(Brush.verticalGradient(0f to Color.Transparent, 0.3f to Ink.night.copy(alpha = 0.88f), 0.55f to Ink.night, 1f to Ink.night)).padding(top = 34.dp)) {
                Column(Modifier.align(Alignment.BottomCenter).widthIn(max = 640.dp).navigationBarsPadding()) {
                    Note(Modifier.align(Alignment.CenterHorizontally))
                    AnimatedVisibility(Playback.current != null, enter = fadeIn(tween(240)) + slideInVertically(tween(320)) { it }, exit = fadeOut()) {
                        MiniPlayer(Modifier.padding(horizontal = 10.dp).draggable(drag, Orientation.Vertical, onDragStopped = { stop(it) })) { scope.launch { settle(true) } }
                    }
                    TabRow()
                }
            }
        }

        if (up && Playback.current != null) Box(
            Modifier.fillMaxSize()
                .graphicsLayer { translationY = (1f - rise.value) * size.height; shape = RoundedCornerShape(((1f - rise.value) * 120f).coerceIn(0f, 30f).dp); clip = rise.value < 1f }
                .draggable(drag, Orientation.Vertical, onDragStopped = { stop(it) }),
        ) { FullPlayer(face, { face = it }) { scope.launch { settle(false) } } }
    }

    PredictiveBackHandler(Nav.stack.isNotEmpty() || Nav.tab != Tab.HOME || Nav.player) { steps ->
        val over = Nav.player
        try {
            steps.collect { step -> if (over) rise.snapTo(1f - step.progress * 0.16f) }
            if (!over) Nav.back() else if (face != Face.COVER) { face = Face.COVER; scope.launch { settle(true) } } else scope.launch { settle(false) }
        } catch (stopped: CancellationException) { if (over) scope.launch { settle(true) }; throw stopped }
    }
    AnimatedContent(Nav.over, Modifier.fillMaxSize(), transitionSpec = { (fadeIn(tween(240)) + slideInVertically(tween(340, easing = FastOutSlowInEasing)) { it / 12 }) togetherWith (fadeOut(tween(200)) + slideOutVertically(tween(260, easing = FastOutSlowInEasing)) { it / 14 }) }, label = "over") { over ->
        fun close() { if (Nav.over == over) Nav.over = null }
        when (over) {
            null -> {}
            is Over.SignIn -> SignInPage(over.service, ::close)
            is Over.Scan -> ScanPage(over.link, ::close)
            Over.Listen -> ListenPage(::close)
            Over.Clip -> ClipPage(::close)
            is Over.Wrapped -> WrappedPage(over.stats, ::close)
        }
    }
    Sheets()
}

/** The page is lit from above by the cover of the song that plays. */
@Composable
private fun PageLight() {
    if (!Settings.coverLight || Playback.colours.isEmpty()) return
    val light = songColours()
    Box(Modifier.fillMaxSize().drawBehind {
        drawRect(Brush.radialGradient(listOf(light[0].copy(alpha = 0.62f), Color.Transparent), Offset(size.width * 0.18f, -size.width * 0.12f), size.width * 1.25f))
        drawRect(Brush.radialGradient(listOf(light[1].copy(alpha = 0.4f), Color.Transparent), Offset(size.width * 1.05f, size.width * 0.05f), size.width * 0.95f))
    })
}

@Composable
private fun Pages() {
    val holder = rememberSaveableStateHolder()
    val here = Nav.tab to Nav.stack.lastOrNull()
    AnimatedContent(here, Modifier.fillMaxSize(), transitionSpec = {
        if (initialState.first != targetState.first) fadeIn(tween(170)) togetherWith fadeOut(tween(110))
        else {
            val way = if (Nav.forward) 1 else -1
            (fadeIn(tween(220, 40)) + slideInHorizontally(tween(300, easing = FastOutSlowInEasing)) { way * it / 9 }) togetherWith (fadeOut(tween(130)) + slideOutHorizontally(tween(300, easing = FastOutSlowInEasing)) { -way * it / 14 })
        }
    }, label = "pages") { (tab, step) ->
        holder.SaveableStateProvider("$tab:${step?.id ?: 0}") {
            if (step != null) PlaceView(step.place) else when (tab) { Tab.HOME -> HomePageView(); Tab.SEARCH -> SearchPageView(); Tab.LINKS -> LinksPageView(); Tab.LIBRARY -> LibraryPageView() }
        }
    }
}

@Composable
private fun TabRow() =
    Row(Modifier.fillMaxWidth().height(TABS).padding(horizontal = 18.dp), Arrangement.SpaceEvenly, Alignment.CenterVertically) {
        TabKey(Tab.HOME, Signs.home0, Signs.home1, t("Home"))
        TabKey(Tab.SEARCH, Signs.search, Signs.search, t("Search"))
        TabKey(Tab.LINKS, Signs.load0, Signs.load1, t("Downloads"))
        TabKey(Tab.LIBRARY, Signs.shelf0, Signs.shelf1, t("Library"))
    }

@Composable
private fun TabKey(tab: Tab, rest: ImageVector, chosen: ImageVector, name: String) {
    val on = Nav.tab == tab
    Column(Modifier.widthIn(min = 76.dp).height(TABS).press(sink = 0.9f) { Nav.choose(tab) }.semantics { contentDescription = name; selected = on }, Arrangement.spacedBy(3.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
        Sign(if (on) chosen else rest, size = 25.dp, color = if (on) Ink.white else Ink.faint)
        Words(name, Type.tiny, color = if (on) Ink.white else Ink.faint)
    }
}

/** A short word about something that was done or could not be done. */
@Composable
private fun Note(modifier: Modifier) {
    val text = Library.message
    LaunchedEffect(text) { if (text != null) { delay(3600); if (Library.message == text) Library.message = null } }
    AnimatedVisibility(text != null, modifier, enter = fadeIn(tween(160)) + slideInVertically(tween(220)) { it / 2 }, exit = fadeOut(tween(160)) + slideOutVertically(tween(200)) { it / 2 }) {
        val kept = remember { text.orEmpty() }
        Words(text ?: kept, Type.small, Modifier.padding(bottom = 10.dp, start = 20.dp, end = 20.dp).glass(CircleShape).press { Library.message = null }.padding(horizontal = 18.dp, vertical = 11.dp), lines = 3)
    }
}
