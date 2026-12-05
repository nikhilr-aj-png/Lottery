package `in`.earnflow.core.ui

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.res.AssetManager
import android.graphics.Rect
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.util.TypedValue
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.JsPromptResult
import android.webkit.JsResult
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.browser.customtabs.CustomTabColorSchemeParams
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeOut
import androidx.core.view.ViewCompat
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import java.io.ByteArrayInputStream
import java.io.IOException
import java.lang.ref.WeakReference
import kotlinx.coroutines.delay
import org.json.JSONObject

object EarnFlowWebOrigin {
    const val HOST = "appassets.earnflow.in"
    const val BASE_URL = "https://$HOST/"
    const val USER_AGENT_MARKER = "EarnFlowApp"
}

@Stable
class EarnFlowWebAppController {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var attachedWebView: WebView? = null
    private var pendingDeepLinkUrl: String? = null

    var isPageLoaded by mutableStateOf(false)
        internal set

    var canGoBack by mutableStateOf(false)
        internal set

    internal fun attach(webView: WebView) {
        attachedWebView = webView
    }

    internal fun detach(webView: WebView) {
        if (attachedWebView === webView) {
            attachedWebView = null
        }
    }

    fun deliverDeepLink(rawUrl: String?) {
        val cleaned = rawUrl?.trim().orEmpty()
        if (cleaned.isEmpty()) return

        mainHandler.post {
            val webView = attachedWebView
            if (webView != null && isPageLoaded) {
                webView.onResume()
                evaluateOAuthCallback(webView, cleaned)
            } else {
                pendingDeepLinkUrl = cleaned
            }
        }
    }

    internal fun flushPendingDeepLink(webView: WebView) {
        val pending = pendingDeepLinkUrl ?: return
        pendingDeepLinkUrl = null
        evaluateOAuthCallback(webView, pending)
    }

    fun goBack() {
        val webView = attachedWebView ?: return
        if (webView.canGoBack()) {
            webView.goBack()
        }
    }

    private fun evaluateOAuthCallback(webView: WebView, rawUrl: String) {
        val quoted = JSONObject.quote(rawUrl)
        val js = """
            (function() {
              var targetUrl = $quoted;
              var attempts = 0;
              function tryDispatch() {
                if (typeof window.__earnflowHandleOAuthCallback === 'function') {
                  window.__earnflowHandleOAuthCallback(targetUrl);
                } else if (attempts++ < 20) {
                  setTimeout(tryDispatch, 250);
                }
              }
              tryDispatch();
            })();
        """.trimIndent()
        webView.evaluateJavascript(js, null)
    }
}

private class EarnFlowJsBridge(context: Context) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val contextRef = WeakReference(context)
    private val appContext = context.applicationContext

    @JavascriptInterface
    fun openExternalOAuth(rawUrl: String?) {
        val url = rawUrl?.trim().orEmpty()
        if (!url.startsWith("https://") && !url.startsWith("http://")) return
        mainHandler.post {
            val launchCtx = contextRef.get() ?: appContext
            val targetUri = Uri.parse(url)
            val customTabsResult = runCatching {
                val colorScheme = CustomTabColorSchemeParams.Builder()
                    .setToolbarColor(0xFF0B0F19.toInt())
                    .setNavigationBarColor(0xFF07090D.toInt())
                    .build()
                val customTabs = CustomTabsIntent.Builder()
                    .setDefaultColorSchemeParams(colorScheme)
                    .setShowTitle(true)
                    .build()
                customTabs.intent.addFlags(Intent.FLAG_ACTIVITY_NO_HISTORY)
                if (launchCtx !is Activity) {
                    customTabs.intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                customTabs.launchUrl(launchCtx, targetUri)
            }
            if (customTabsResult.isFailure) {
                openExternalUri(launchCtx, targetUri)
            }
        }
    }

    @JavascriptInterface
    fun copyText(text: String?): Boolean {
        return runCatching {
            val clipboard = appContext.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                ?: return@runCatching false
            clipboard.setPrimaryClip(ClipData.newPlainText("EarnFlow", text ?: ""))
            true
        }.getOrDefault(false)
    }
}

internal data class MimeMeta(val mimeType: String, val encoding: String?)

internal object EarnFlowWebAssetResolver {
    fun isAppAssetRequest(scheme: String?, host: String?): Boolean {
        return scheme.equals("https", ignoreCase = true) &&
            host.equals(EarnFlowWebOrigin.HOST, ignoreCase = true)
    }

    fun normalizeRelativePath(rawUriPath: String?): String? {
        val rawPath = (rawUriPath ?: "/").trimStart('/').replace('\\', '/')
        val segments = rawPath.split('/')
        if (segments.any { it == ".." }) {
            return null
        }
        return if (rawPath.isEmpty()) "index.html" else rawPath
    }

    fun shouldFallbackToSpaIndex(relativePath: String): Boolean {
        val lastSegment = relativePath.substringAfterLast('/')
        return !relativePath.startsWith("assets/") && !lastSegment.contains('.')
    }

    fun resolveMimeMeta(path: String): MimeMeta {
        return when (path.substringAfterLast('.', "").lowercase()) {
            "html", "htm" -> MimeMeta("text/html", "UTF-8")
            "js", "mjs" -> MimeMeta("application/javascript", "UTF-8")
            "css" -> MimeMeta("text/css", "UTF-8")
            "json" -> MimeMeta("application/json", "UTF-8")
            "webmanifest" -> MimeMeta("application/manifest+json", "UTF-8")
            "map" -> MimeMeta("application/json", "UTF-8")
            "svg" -> MimeMeta("image/svg+xml", "UTF-8")
            "txt" -> MimeMeta("text/plain", "UTF-8")
            "xml" -> MimeMeta("application/xml", "UTF-8")
            "png" -> MimeMeta("image/png", null)
            "jpg", "jpeg" -> MimeMeta("image/jpeg", null)
            "webp" -> MimeMeta("image/webp", null)
            "gif" -> MimeMeta("image/gif", null)
            "ico" -> MimeMeta("image/x-icon", null)
            "woff2" -> MimeMeta("font/woff2", null)
            "woff" -> MimeMeta("font/woff", null)
            "ttf" -> MimeMeta("font/ttf", null)
            "mp3" -> MimeMeta("audio/mpeg", null)
            "wav" -> MimeMeta("audio/wav", null)
            else -> MimeMeta("application/octet-stream", null)
        }
    }
}

private class LocalAssetInterceptor(
    private val assetManager: AssetManager,
    private val assetSubDir: String = "www"
) {
    fun intercept(request: WebResourceRequest?): WebResourceResponse? {
        val uri = request?.url ?: return null
        if (!EarnFlowWebAssetResolver.isAppAssetRequest(uri.scheme, uri.host)) return null

        val requestedRelative = EarnFlowWebAssetResolver.normalizeRelativePath(uri.path)
            ?: return emptyErrorResponse(403, "Forbidden")
        val primaryAssetPath = "$assetSubDir/$requestedRelative"

        openAssetOrNull(primaryAssetPath)?.let { stream ->
            return buildResponse(requestedRelative, stream)
        }

        // SPA history-API fallback for clean navigation routes like /results, /wallet, etc.
        if (EarnFlowWebAssetResolver.shouldFallbackToSpaIndex(requestedRelative)) {
            openAssetOrNull("$assetSubDir/index.html")?.let { indexStream ->
                return buildResponse("index.html", indexStream)
            }
        }

        return emptyErrorResponse(404, "Not Found")
    }

    private fun openAssetOrNull(path: String) = runCatching {
        assetManager.open(path)
    }.getOrNull()

    private fun buildResponse(relativePath: String, stream: java.io.InputStream): WebResourceResponse {
        val meta = EarnFlowWebAssetResolver.resolveMimeMeta(relativePath)
        val cacheControl = if (relativePath.startsWith("assets/")) {
            "public, max-age=31536000, immutable"
        } else {
            "no-store"
        }
        val headers = mapOf(
            "Access-Control-Allow-Origin" to "*",
            "Cache-Control" to cacheControl
        )
        return WebResourceResponse(
            meta.mimeType,
            meta.encoding,
            200,
            "OK",
            headers,
            stream
        )
    }

    private fun emptyErrorResponse(statusCode: Int, reason: String): WebResourceResponse {
        return WebResourceResponse(
            "text/plain",
            "UTF-8",
            statusCode,
            reason,
            mapOf("Access-Control-Allow-Origin" to "*"),
            ByteArrayInputStream(ByteArray(0))
        )
    }
}

private sealed interface JsDialogRequest {
    data class Alert(val message: String, val result: JsResult) : JsDialogRequest
    data class Confirm(val message: String, val result: JsResult) : JsDialogRequest
    data class Prompt(
        val message: String,
        val defaultValue: String,
        val result: JsPromptResult
    ) : JsDialogRequest
}

@SuppressLint("SetJavaScriptEnabled")
@Composable
fun EarnFlowWebAppScreen(
    controller: EarnFlowWebAppController,
    splashLogo: Painter,
    brandPrefix: String,
    brandAccent: String,
    splashSubtitle: String,
    isAdminTheme: Boolean = false,
    backgroundColor: Color = if (isAdminTheme) EarnFlowColors.SurfaceDark else EarnFlowColors.Background,
    splashMinDurationMs: Long = 320L
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current

    var minimumSplashElapsed by remember { mutableStateOf(false) }
    var safetySplashTimedOut by remember { mutableStateOf(false) }
    var activeJsDialog by remember { mutableStateOf<JsDialogRequest?>(null) }
    var pendingFileCallback by remember { mutableStateOf<ValueCallback<Array<Uri>>?>(null) }
    var webViewInstance by remember { mutableStateOf<WebView?>(null) }

    val assetInterceptor = remember(context) {
        LocalAssetInterceptor(context.applicationContext.assets)
    }

    val filePickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.GetMultipleContents()
    ) { uris ->
        pendingFileCallback?.onReceiveValue(uris.toTypedArray())
        pendingFileCallback = null
    }

    LaunchedEffect(splashMinDurationMs) {
        delay(splashMinDurationMs)
        minimumSplashElapsed = true
    }

    LaunchedEffect(Unit) {
        delay(2800L)
        safetySplashTimedOut = true
    }

    DisposableEffect(lifecycleOwner, webViewInstance) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_RESUME -> {
                    webViewInstance?.let { wv ->
                        wv.onResume()
                        if (controller.isPageLoaded) {
                            controller.flushPendingDeepLink(wv)
                        }
                        wv.evaluateJavascript("window.dispatchEvent(new Event('earnflow:app-resume'));", null)
                    }
                }
                Lifecycle.Event.ON_PAUSE -> {
                    webViewInstance?.onPause()
                    runCatching { CookieManager.getInstance().flush() }
                }
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
            pendingFileCallback?.onReceiveValue(null)
            pendingFileCallback = null
            when (val dialog = activeJsDialog) {
                is JsDialogRequest.Alert -> dialog.result.cancel()
                is JsDialogRequest.Confirm -> dialog.result.cancel()
                is JsDialogRequest.Prompt -> dialog.result.cancel()
                null -> Unit
            }
            activeJsDialog = null
        }
    }

    DisposableEffect(Unit) {
        onDispose {
            webViewInstance?.let { wv ->
                controller.detach(wv)
                wv.stopLoading()
                wv.removeJavascriptInterface("EarnFlowAndroid")
                wv.destroy()
            }
            webViewInstance = null
        }
    }

    BackHandler(enabled = controller.canGoBack) {
        controller.goBack()
    }

    val showSplash = !((controller.isPageLoaded || safetySplashTimedOut) && minimumSplashElapsed)

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(backgroundColor)
            .windowInsetsPadding(
                WindowInsets.systemBars
                    .union(WindowInsets.displayCutout)
                    .union(WindowInsets.ime)
            )
    ) {
        AndroidView(
            modifier = Modifier.fillMaxSize(),
            factory = { viewContext ->
                val isDebuggable = (viewContext.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
                if (isDebuggable) {
                    WebView.setWebContentsDebuggingEnabled(true)
                }

                WebView(viewContext).apply {
                    setBackgroundColor(backgroundColor.toArgb())
                    overScrollMode = WebView.OVER_SCROLL_IF_CONTENT_SCROLLS
                    isVerticalScrollBarEnabled = false
                    isHorizontalScrollBarEnabled = false

                    // Exclude top-left 64dp header corner from Android back-gesture swipe interception
                    val exclSizePx = TypedValue.applyDimension(
                        TypedValue.COMPLEX_UNIT_DIP,
                        64f,
                        viewContext.resources.displayMetrics
                    ).toInt()
                    addOnLayoutChangeListener { v, _, _, _, _, _, _, _, _ ->
                        if (exclSizePx > 0 && v.width >= exclSizePx && v.height >= exclSizePx) {
                            ViewCompat.setSystemGestureExclusionRects(
                                v,
                                listOf(Rect(0, 0, exclSizePx, exclSizePx))
                            )
                        }
                    }

                    settings.apply {
                        javaScriptEnabled = true
                        domStorageEnabled = true
                        useWideViewPort = true
                        loadWithOverviewMode = true
                        setSupportZoom(false)
                        builtInZoomControls = false
                        displayZoomControls = false
                        mediaPlaybackRequiresUserGesture = false
                        allowFileAccess = false
                        allowContentAccess = true
                        setSupportMultipleWindows(true)
                        javaScriptCanOpenWindowsAutomatically = true
                        mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
                        cacheMode = WebSettings.LOAD_DEFAULT
                        textZoom = 100
                        if (!userAgentString.contains(EarnFlowWebOrigin.USER_AGENT_MARKER)) {
                            userAgentString = "$userAgentString ${EarnFlowWebOrigin.USER_AGENT_MARKER}"
                        }
                    }

                    runCatching {
                        val cookieManager = CookieManager.getInstance()
                        cookieManager.setAcceptCookie(true)
                        cookieManager.setAcceptThirdPartyCookies(this, true)
                    }

                    addJavascriptInterface(
                        EarnFlowJsBridge(viewContext),
                        "EarnFlowAndroid"
                    )

                    webViewClient = object : WebViewClient() {
                        override fun shouldInterceptRequest(
                            view: WebView?,
                            request: WebResourceRequest?
                        ): WebResourceResponse? {
                            return assetInterceptor.intercept(request)
                        }

                        override fun shouldOverrideUrlLoading(
                            view: WebView?,
                            request: WebResourceRequest?
                        ): Boolean {
                            val targetUri = request?.url ?: return false
                            val isAppAsset = targetUri.scheme.equals("https", ignoreCase = true) &&
                                targetUri.host.equals(EarnFlowWebOrigin.HOST, ignoreCase = true)
                            if (isAppAsset) return false

                            openExternalUri(viewContext, targetUri)
                            return true
                        }

                        override fun onPageStarted(
                            view: WebView?,
                            url: String?,
                            favicon: android.graphics.Bitmap?
                        ) {
                            super.onPageStarted(view, url, favicon)
                            view?.evaluateJavascript(NATIVE_BOOTSTRAP_JS, null)
                        }

                        override fun onPageFinished(view: WebView?, url: String?) {
                            super.onPageFinished(view, url)
                            controller.isPageLoaded = true
                            controller.canGoBack = view?.canGoBack() == true
                            if (view != null) {
                                view.evaluateJavascript(NATIVE_BOOTSTRAP_JS, null)
                                controller.flushPendingDeepLink(view)
                            }
                        }

                        override fun doUpdateVisitedHistory(
                            view: WebView?,
                            url: String?,
                            isReload: Boolean
                        ) {
                            super.doUpdateVisitedHistory(view, url, isReload)
                            controller.canGoBack = view?.canGoBack() == true
                        }

                        override fun onReceivedError(
                            view: WebView?,
                            request: WebResourceRequest?,
                            error: WebResourceError?
                        ) {
                            super.onReceivedError(view, request, error)
                            if (request?.isForMainFrame == true) {
                                controller.isPageLoaded = true
                            }
                        }
                    }

                    webChromeClient = object : WebChromeClient() {
                        override fun onProgressChanged(view: WebView?, newProgress: Int) {
                            super.onProgressChanged(view, newProgress)
                            controller.canGoBack = view?.canGoBack() == true
                            if (newProgress >= 85 && !controller.isPageLoaded) {
                                controller.isPageLoaded = true
                                view?.let { controller.flushPendingDeepLink(it) }
                            }
                        }

                        override fun onShowFileChooser(
                            webView: WebView?,
                            filePathCallback: ValueCallback<Array<Uri>>?,
                            fileChooserParams: FileChooserParams?
                        ): Boolean {
                            pendingFileCallback?.onReceiveValue(null)
                            pendingFileCallback = filePathCallback
                            val mimeType = fileChooserParams?.acceptTypes
                                ?.firstOrNull { it.isNotBlank() }
                                ?: "*/*"
                            return runCatching {
                                filePickerLauncher.launch(mimeType)
                                true
                            }.getOrElse {
                                pendingFileCallback?.onReceiveValue(null)
                                pendingFileCallback = null
                                false
                            }
                        }

                        override fun onCreateWindow(
                            view: WebView?,
                            isDialog: Boolean,
                            isUserGesture: Boolean,
                            resultMsg: Message?
                        ): Boolean {
                            val transport = resultMsg?.obj as? WebView.WebViewTransport ?: return false
                            val tempWebView = WebView(viewContext).apply {
                                webViewClient = object : WebViewClient() {
                                    override fun shouldOverrideUrlLoading(
                                        popupView: WebView?,
                                        request: WebResourceRequest?
                                    ): Boolean {
                                        val externalUri = request?.url
                                        if (externalUri != null) {
                                            openExternalUri(viewContext, externalUri)
                                        }
                                        popupView?.destroy()
                                        return true
                                    }
                                }
                            }
                            transport.webView = tempWebView
                            resultMsg.sendToTarget()
                            return true
                        }

                        override fun onJsAlert(
                            view: WebView?,
                            url: String?,
                            message: String?,
                            result: JsResult?
                        ): Boolean {
                            val safeResult = result ?: return false
                            activeJsDialog = JsDialogRequest.Alert(
                                message = message.orEmpty(),
                                result = safeResult
                            )
                            return true
                        }

                        override fun onJsConfirm(
                            view: WebView?,
                            url: String?,
                            message: String?,
                            result: JsResult?
                        ): Boolean {
                            val safeResult = result ?: return false
                            activeJsDialog = JsDialogRequest.Confirm(
                                message = message.orEmpty(),
                                result = safeResult
                            )
                            return true
                        }

                        override fun onJsPrompt(
                            view: WebView?,
                            url: String?,
                            message: String?,
                            defaultValue: String?,
                            result: JsPromptResult?
                        ): Boolean {
                            val safeResult = result ?: return false
                            activeJsDialog = JsDialogRequest.Prompt(
                                message = message.orEmpty(),
                                defaultValue = defaultValue.orEmpty(),
                                result = safeResult
                            )
                            return true
                        }
                    }

                    controller.attach(this)
                    webViewInstance = this
                    loadUrl(EarnFlowWebOrigin.BASE_URL)
                }
            }
        )

        AnimatedVisibility(
            visible = showSplash,
            exit = fadeOut(animationSpec = tween(durationMillis = 200))
        ) {
            EarnFlowSplashScreen(
                logoPainter = splashLogo,
                brandPrefix = brandPrefix,
                brandAccent = brandAccent,
                subtitle = splashSubtitle,
                isAdminTheme = isAdminTheme
            )
        }
    }

    activeJsDialog?.let { request ->
        EarnFlowJsDialog(
            request = request,
            onDismiss = { activeJsDialog = null }
        )
    }
}

@Composable
private fun EarnFlowJsDialog(
    request: JsDialogRequest,
    onDismiss: () -> Unit
) {
    var promptInput by remember(request) {
        mutableStateOf(if (request is JsDialogRequest.Prompt) request.defaultValue else "")
    }

    AlertDialog(
        onDismissRequest = {
            when (request) {
                is JsDialogRequest.Alert -> request.result.cancel()
                is JsDialogRequest.Confirm -> request.result.cancel()
                is JsDialogRequest.Prompt -> request.result.cancel()
            }
            onDismiss()
        },
        containerColor = EarnFlowColors.SurfaceModal,
        titleContentColor = EarnFlowColors.TextPrimary,
        textContentColor = EarnFlowColors.TextSoft,
        shape = RoundedCornerShape(20.dp),
        title = {
            Text(
                text = "EarnFlow",
                fontWeight = FontWeight.Bold,
                fontSize = 16.sp
            )
        },
        text = {
            Column(modifier = Modifier.fillMaxWidth()) {
                val message = when (request) {
                    is JsDialogRequest.Alert -> request.message
                    is JsDialogRequest.Confirm -> request.message
                    is JsDialogRequest.Prompt -> request.message
                }
                Text(text = message, fontSize = 14.sp, color = EarnFlowColors.TextSoft)
                if (request is JsDialogRequest.Prompt) {
                    Spacer(Modifier.height(12.dp))
                    OutlinedTextField(
                        value = promptInput,
                        onValueChange = { promptInput = it },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
        },
        confirmButton = {
            Button(
                onClick = {
                    when (request) {
                        is JsDialogRequest.Alert -> request.result.confirm()
                        is JsDialogRequest.Confirm -> request.result.confirm()
                        is JsDialogRequest.Prompt -> request.result.confirm(promptInput)
                    }
                    onDismiss()
                },
                colors = ButtonDefaults.buttonColors(
                    containerColor = EarnFlowColors.GoldSecondary,
                    contentColor = Color(0xFF0B0E14)
                ),
                shape = RoundedCornerShape(10.dp)
            ) {
                Text("OK", fontWeight = FontWeight.Bold)
            }
        },
        dismissButton = if (request !is JsDialogRequest.Alert) {
            {
                OutlinedButton(
                    onClick = {
                        when (request) {
                            is JsDialogRequest.Confirm -> request.result.cancel()
                            is JsDialogRequest.Prompt -> request.result.cancel()
                            is JsDialogRequest.Alert -> Unit
                        }
                        onDismiss()
                    },
                    border = BorderStroke(1.dp, EarnFlowColors.BorderControl),
                    shape = RoundedCornerShape(10.dp)
                ) {
                    Text("Cancel", color = EarnFlowColors.TextSoft)
                }
            }
        } else {
            null
        }
    )
}

private fun openExternalUri(context: Context, uri: Uri) {
    val intent = Intent(Intent.ACTION_VIEW, uri).apply {
        if (context !is Activity) {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
    }
    runCatching {
        context.startActivity(intent)
    }.onFailure {
        Toast.makeText(context, "Unable to open external link", Toast.LENGTH_SHORT).show()
    }
}

private const val NATIVE_BOOTSTRAP_JS = """
(function() {
  window.isNativeApp = true;
  window.isEarnFlowApp = true;
  try { sessionStorage.setItem('earnflow_in_native_app', 'true'); } catch (e) {}
  if (document.documentElement) {
    document.documentElement.classList.add('in-earnflow-app');
  }
  if (!window.__earnflowClipboardPatched && window.EarnFlowAndroid && typeof window.EarnFlowAndroid.copyText === 'function') {
    window.__earnflowClipboardPatched = true;
    var proto = window.Clipboard && window.Clipboard.prototype ? window.Clipboard.prototype : null;
    var origWrite = proto && typeof proto.writeText === 'function' ? proto.writeText : null;
    var fallbackWriteText = function(text) {
      var str = String(text || '');
      return new Promise(function(resolve, reject) {
        if (origWrite && navigator.clipboard) {
          try {
            Promise.resolve(origWrite.call(navigator.clipboard, str)).then(resolve).catch(function() {
              if (window.EarnFlowAndroid.copyText(str)) resolve();
              else reject(new Error('Clipboard unavailable'));
            });
            return;
          } catch (err) {}
        }
        if (window.EarnFlowAndroid.copyText(str)) resolve();
        else reject(new Error('Clipboard unavailable'));
      });
    };
    try {
      if (!navigator.clipboard) {
        Object.defineProperty(navigator, 'clipboard', {
          value: { writeText: fallbackWriteText },
          configurable: true
        });
      } else if (proto) {
        Object.defineProperty(proto, 'writeText', {
          value: fallbackWriteText,
          configurable: true,
          writable: true
        });
      } else {
        navigator.clipboard.writeText = fallbackWriteText;
      }
    } catch (e) {}
  }
})();
"""
