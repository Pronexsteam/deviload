package com.pronexsteam.devilmusic.ui

import android.annotation.SuppressLint
import android.net.Uri
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.pronexsteam.devilmusic.core.AccountService
import com.pronexsteam.devilmusic.core.Core
import com.pronexsteam.devilmusic.core.WebCookie
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

val AccountService.title get() = if (this == AccountService.SPOTIFY) "Spotify" else "YouTube Music"

private const val GOOGLE = "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2F"
private const val SPOTIFY = "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F"

/** Whose cookies are asked for, and the domain they are kept under. */
private fun placesOf(service: AccountService) =
    if (service == AccountService.SPOTIFY) listOf("https://open.spotify.com" to ".spotify.com", "https://accounts.spotify.com" to "accounts.spotify.com")
    else listOf("https://www.youtube.com" to ".youtube.com", "https://www.google.com" to ".google.com", "https://accounts.google.com" to "accounts.google.com")

private fun cookiesOf(service: AccountService): List<WebCookie> {
    val known = HashSet<String>()
    return placesOf(service).flatMap { (address, domain) ->
        CookieManager.getInstance().getCookie(address).orEmpty().split(';').mapNotNull { part ->
            val name = part.substringBefore('=').trim(); val value = part.substringAfter('=', "").trim()
            // What the whole site has already given is not the inner page's own.
            if (name.isEmpty() || value.isEmpty() || (!domain.startsWith(".") && name in known)) null else WebCookie(name, value, domain, "/", true, null)
        }.also { found -> if (domain.startsWith(".")) known += found.map { it.name } }
    }
}

private fun forget() { CookieManager.getInstance().run { removeAllCookies(null); flush() }; WebStorage.getInstance().deleteAllData() }

/**
 * Signing in on the service's own page. The app never sees the password: when the service opens with the account, its
 * session goes to the core, which keeps it on this phone, and the page forgets everything.
 */
@SuppressLint("SetJavaScriptEnabled")
@Composable
fun SignInPage(service: AccountService, close: () -> Unit) {
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(true) }
    var hint by remember { mutableStateOf<String?>(null) }
    var done by remember { mutableStateOf(false) }
    var view by remember { mutableStateOf<WebView?>(null) }
    val start = if (service == AccountService.SPOTIFY) SPOTIFY else GOOGLE

    suspend fun look(): Boolean {
        if (done) return true
        val found = try { Library.signIn(service, cookiesOf(service)) } catch (error: Exception) { if (error is CancellationException) throw error; hint = Core.words(error); false }
        if (found && !done) { done = true; Library.message = t("Signed in to %@", service.title); Library.sync(service); close() }
        return found
    }

    DisposableEffect(Unit) { onDispose { view?.run { stopLoading(); destroy() }; forget() } }
    LaunchedEffect(Unit) { while (true) { delay(2000); look() } }
    BackHandler { view?.takeIf { it.canGoBack() }?.goBack() ?: close() }
    Column(Modifier.fillMaxSize().background(Ink.night).statusBarsPadding().navigationBarsPadding().imePadding()) {
        Row(Modifier.fillMaxWidth().padding(start = 6.dp, end = 14.dp, top = 4.dp, bottom = 6.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            SignKey(Signs.close, t("Close"), size = 20.dp, onClick = close)
            Words(service.title, Type.shelf, Modifier.weight(1f))
            if (busy) Ring(null, size = 18.dp, color = Ink.soft)
            Chip(t("Done"), true) { scope.launch { if (!look() && hint == null) hint = t("Not signed in yet") } }
        }
        Words(hint ?: if (service == AccountService.SPOTIFY) t("Finish signing in on the Spotify page. When the Spotify player opens, the sheet closes by itself.") else t("Finish signing in on the Google page. When YouTube opens with your account, the sheet closes by itself."),
            Type.small, Modifier.padding(start = SIDE, end = SIDE, bottom = 12.dp), Ink.soft, 4)
        AndroidView({ context ->
            forget()
            WebView(context).apply {
                view = this
                setBackgroundColor(0xFF0B0A0C.toInt())
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                settings.allowFileAccess = false
                settings.allowContentAccess = false
                CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
                var turned = false
                webViewClient = object : WebViewClient() {
                    // The page stays on the web: no other app is opened from here.
                    override fun shouldOverrideUrlLoading(page: WebView, request: WebResourceRequest) = request.url.scheme != "https"
                    override fun onPageStarted(page: WebView, url: String?, icon: android.graphics.Bitmap?) { busy = true; hint = null }
                    override fun onPageFinished(page: WebView, url: String?) {
                        busy = false
                        scope.launch { look() }
                        // After the password Google sometimes stays on its own account page instead of going on to YouTube.
                        val host = url?.let { Uri.parse(it).host }.orEmpty()
                        if (service == AccountService.YOU_TUBE && !turned && host.endsWith("google.com") && host != "accounts.google.com") { turned = true; page.loadUrl(GOOGLE) }
                    }
                }
                loadUrl(start)
            }
        }, Modifier.fillMaxSize())
    }
}
