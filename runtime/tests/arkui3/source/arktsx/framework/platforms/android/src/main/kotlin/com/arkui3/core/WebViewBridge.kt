/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.arkui3.core

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.ViewGroup
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Java-side bridge for the @arktsx/webview native module (android.webkit.WebView
 * overlay over the SurfaceView). Mirrors DeviceBridge: the native module drives
 * everything through @JvmStatic entry points keyed by a `handle` (the native
 * WebViewState pointer), and events flow back through the nativeOn* up-calls
 * bound with RegisterNatives from webview-android.cc.
 *
 * The Activity is captured at onCreate; WebView is main-thread-only, so every
 * operation marshals to the main looper (blocking with a bounded wait only for
 * the calls that return a synchronous result).
 */
object WebViewBridge {

    @Volatile
    var currentActivity: Activity? = null
        private set

    /** Called from [Arkui3Activity.onCreate]; a field update only, no native code. */
    fun onActivityCreated(activity: Activity) {
        currentActivity = activity
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    private fun isMainThread(): Boolean = Looper.myLooper() == Looper.getMainLooper()

    /** Run [block] on the main thread, inline when already there, else post. */
    private fun postToMain(block: () -> Unit) {
        if (isMainThread()) block() else mainHandler.post(block)
    }

    /** Run [block] on the main thread and wait for it (bounded, ~5s). */
    private fun postToMainAndWait(block: () -> Unit) {
        if (isMainThread()) {
            block()
            return
        }
        val latch = CountDownLatch(1)
        mainHandler.post {
            try {
                block()
            } finally {
                latch.countDown()
            }
        }
        try {
            latch.await(5, TimeUnit.SECONDS)
        } catch (_: InterruptedException) {
        }
    }

    /** handle -> live WebViewHost; owned by the main thread. */
    private val holders = HashMap<Long, WebViewHost>()

    // ---- Native up-calls (bound via RegisterNatives from webview-android.cc) ----
    // These must stay in sync with the JNINativeMethod table in that file.
    // Instance methods of the singleton (no @JvmStatic), exactly like
    // DeviceBridge.nativeOnLocation/nativeOnTag/nativeOnSensor.

    external fun nativeOnPageStarted(handle: Long, url: String)
    external fun nativeOnPageFinished(handle: Long, url: String)
    external fun nativeOnProgressChanged(handle: Long, progress: Int)
    external fun nativeOnTitleChanged(handle: Long, title: String)
    external fun nativeOnEvalResult(handle: Long, result: String)
    external fun nativeOnScriptMessage(handle: Long, name: String, body: String)

    // ---- Construction / teardown ----

    @JvmStatic
    fun createWebView(
        handle: Long,
        x: Int, y: Int, w: Int, h: Int,
        url: String, html: String, baseUrl: String,
        jsEnabled: Boolean, userAgent: String,
    ): WebViewHost? {
        val activity = currentActivity ?: return null
        // Fire-and-forget: post WebView construction to the main looper and
        // return immediately. The native side addresses the instance by `handle`
        // through the holders map, so it never needs the WebViewHost back.
        postToMain {
            val host = WebViewHost(activity, handle)
            host.configure(x, y, w, h, url, html, baseUrl, jsEnabled, userAgent)
            activity.addContentView(host.webView, host.layoutParams)
            holders[handle] = host
        }
        return null
    }

    @JvmStatic
    fun destroyWebView(handle: Long) {
        // Block the calling (ArkTS) thread until the main thread has detached
        // the WebView + removed its clients, so no up-call can be in flight by
        // the time the native side frees the WebViewState — otherwise the
        // WebViewClient/WebChromeClient callbacks dereference freed memory when
        // the component is disposed (crash on leaving the page).
        postToMainAndWait {
            val host = holders.remove(handle) ?: return@postToMainAndWait
            host.detach()
        }
    }

    // ---- Commands (fire-and-forget) ----

    @JvmStatic fun loadUrl(handle: Long, url: String) =
        postToMain { holders[handle]?.loadUrl(url) }

    @JvmStatic fun loadHtml(handle: Long, html: String, baseUrl: String) =
        postToMain { holders[handle]?.loadHtml(html, baseUrl) }

    @JvmStatic fun goBack(handle: Long) =
        postToMain { holders[handle]?.webView?.goBack() }

    @JvmStatic fun goForward(handle: Long) =
        postToMain { holders[handle]?.webView?.goForward() }

    @JvmStatic fun reload(handle: Long) =
        postToMain { holders[handle]?.webView?.reload() }

    @JvmStatic fun stopLoading(handle: Long) =
        postToMain { holders[handle]?.webView?.stopLoading() }

    @JvmStatic fun evaluateJavaScript(handle: Long, script: String) =
        postToMain { holders[handle]?.evaluateJavaScript(script) }

    @JvmStatic fun registerScriptHandler(handle: Long, name: String) =
        postToMain { holders[handle]?.registerScriptHandler(name) }

    @JvmStatic fun unregisterScriptHandler(handle: Long, name: String) =
        postToMain { holders[handle]?.unregisterScriptHandler(name) }

    @JvmStatic fun setBounds(handle: Long, x: Int, y: Int, w: Int, h: Int) =
        postToMain { holders[handle]?.setBounds(x, y, w, h) }

    // ---- Synchronous queries (block the caller, bounded) ----

    @JvmStatic
    fun canGoBack(handle: Long): Boolean {
        var result = false
        postToMainAndWait { result = holders[handle]?.webView?.canGoBack() ?: false }
        return result
    }

    @JvmStatic
    fun canGoForward(handle: Long): Boolean {
        var result = false
        postToMainAndWait { result = holders[handle]?.webView?.canGoForward() ?: false }
        return result
    }
}

/**
 * Wraps a main-thread android.webkit.WebView, its overlay LayoutParams, the
 * WebViewClient/WebChromeClient that push state to native, and the
 * addJavascriptInterface bridge used for script messages. Every method must run
 * on the main thread (the bridge guarantees it).
 */
class WebViewHost(private val activity: Activity, private val handle: Long) {

    val webView: WebView = WebView(activity)
    val layoutParams: FrameLayout.LayoutParams = FrameLayout.LayoutParams(1, 1).apply {
        gravity = Gravity.TOP or Gravity.START
    }

    private var scriptBridge: ScriptMessageBridge? = null

    fun configure(
        x: Int, y: Int, w: Int, h: Int,
        url: String, html: String, baseUrl: String,
        jsEnabled: Boolean, userAgent: String,
    ) {
        webView.setBackgroundColor(Color.TRANSPARENT)
        val settings = webView.settings
        settings.javaScriptEnabled = jsEnabled
        settings.domStorageEnabled = true
        if (userAgent.isNotEmpty()) {
            settings.userAgentString = userAgent
        }

        webView.webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                WebViewBridge.nativeOnPageStarted(handle, url ?: "")
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                WebViewBridge.nativeOnPageFinished(handle, url ?: "")
            }
        }
        webView.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView?, newProgress: Int) {
                WebViewBridge.nativeOnProgressChanged(handle, newProgress)
            }

            override fun onReceivedTitle(view: WebView?, title: String?) {
                WebViewBridge.nativeOnTitleChanged(handle, title ?: "")
            }
        }

        setBounds(x, y, w, h)

        if (url.isNotEmpty()) {
            webView.loadUrl(url)
        } else if (html.isNotEmpty()) {
            webView.loadDataWithBaseURL(baseUrl, html, "text/html", "utf-8", null)
        }
    }

    fun setBounds(x: Int, y: Int, w: Int, h: Int) {
        // The framework reports bounds in logical (dp) units; the overlay
        // LayoutParams need physical px, so scale by the display density.
        val d = activity.resources.displayMetrics.density
        val lp = layoutParams
        lp.width = if (w > 0) (w * d).toInt() else FrameLayout.LayoutParams.MATCH_PARENT
        lp.height = if (h > 0) (h * d).toInt() else FrameLayout.LayoutParams.MATCH_PARENT
        lp.leftMargin = (x * d).toInt()
        lp.topMargin = (y * d).toInt()
        webView.layoutParams = lp
    }

    fun loadUrl(url: String) {
        webView.loadUrl(url)
    }

    fun loadHtml(html: String, baseUrl: String) {
        webView.loadDataWithBaseURL(baseUrl, html, "text/html", "utf-8", null)
    }

    fun evaluateJavaScript(script: String) {
        webView.evaluateJavascript(script, ValueCallback { result ->
            WebViewBridge.nativeOnEvalResult(handle, result ?: "null")
        })
    }

    fun registerScriptHandler(name: String) {
        if (name.isEmpty()) return
        unregisterScriptHandler(name) // drop any stale binding under the same name
        val bridge = ScriptMessageBridge(handle, name)
        webView.addJavascriptInterface(bridge, name)
        scriptBridge = bridge
    }

    fun unregisterScriptHandler(name: String) {
        if (name.isEmpty()) return
        try {
            webView.removeJavascriptInterface(name)
        } catch (_: Exception) {
        }
        scriptBridge = null
    }

    /**
     * Detach + remove the view. `WebView.destroy()` is the authoritative
     * teardown: after it returns the WebView fires no further client callbacks
     * or script-message deliveries, so no nativeOn* up-call can reference the
     * native handle once destroyWebView has completed on the main thread.
     */
    fun detach() {
        try {
            scriptBridge?.let { webView.removeJavascriptInterface(it.name) }
        } catch (_: Exception) {
        }
        scriptBridge = null
        webView.stopLoading()
        (webView.parent as? ViewGroup)?.removeView(webView)
        webView.destroy()
    }
}

/**
 * addJavascriptInterface target: `window.<name>.postMessage(body)` appends a
 * "name\0body" message to the native polled queue.
 */
class ScriptMessageBridge(private val handle: Long, val name: String) {

    @JavascriptInterface
    fun postMessage(body: String) {
        WebViewBridge.nativeOnScriptMessage(handle, name, body)
    }
}
