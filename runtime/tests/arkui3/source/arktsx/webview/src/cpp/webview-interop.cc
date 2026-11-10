/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "webview-interop.h"

#include <string>

// Register classpath for WebViewNativeModule
KOALA_ANI_INTEROP_MODULE_CLASSPATH(WebViewNativeModule, "arktsx.webview.generated.framework.WebViewNativeModule")

// ---------------------------------------------------------------------------
// Finalizer / lifecycle
// ---------------------------------------------------------------------------

static void deleteWebViewState(WebViewState* s) {
    if (!s) return;
    webview::destroy(s); // free platform resources (idempotent)
    releaseWebViewRef(s); // drop the owner's ref; delete when the last ref goes
}

KNativePointer impl_WebView_GetFinalizer() {
    return fnPtr<WebViewState>(&deleteWebViewState);
}
KOALA_INTEROP_DIRECT_0(WebView_GetFinalizer, KNativePointer)

KNativePointer impl_WebView_Create(const KStringPtr& url, const KStringPtr& html, const KStringPtr& baseUrl,
                                   KBoolean jsEnabled, const KStringPtr& userAgent, KInt width, KInt height,
                                   KNativePointer environment, KNativePointer appContext) {
    WebViewState* s = webview::create(
        url.c_str() ? url.c_str() : "",
        html.c_str() ? html.c_str() : "",
        baseUrl.c_str() ? baseUrl.c_str() : "",
        jsEnabled,
        userAgent.c_str() ? userAgent.c_str() : "",
        static_cast<int>(width), static_cast<int>(height),
        reinterpret_cast<void*>(environment), reinterpret_cast<void*>(appContext));
    return reinterpret_cast<KNativePointer>(s);
}
KOALA_INTEROP_9(WebView_Create, KNativePointer, KStringPtr, KStringPtr, KStringPtr, KBoolean, KStringPtr, KInt, KInt, KNativePointer, KNativePointer)

void impl_WebView_Destroy(KNativePointer self) {
    deleteWebViewState(getWebViewState(self));
}
KOALA_INTEROP_DIRECT_V1(WebView_Destroy, KNativePointer)

// ---------------------------------------------------------------------------
// Navigation commands
// ---------------------------------------------------------------------------

void impl_WebView_LoadUrl(KNativePointer self, const KStringPtr& url) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::loadUrl(s, url.c_str() ? url.c_str() : "");
}
KOALA_INTEROP_V2(WebView_LoadUrl, KNativePointer, KStringPtr)

void impl_WebView_LoadHtml(KNativePointer self, const KStringPtr& html, const KStringPtr& baseUrl) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::loadHtml(s, html.c_str() ? html.c_str() : "", baseUrl.c_str() ? baseUrl.c_str() : "");
}
KOALA_INTEROP_V3(WebView_LoadHtml, KNativePointer, KStringPtr, KStringPtr)

void impl_WebView_GoBack(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::goBack(s);
}
KOALA_INTEROP_DIRECT_V1(WebView_GoBack, KNativePointer)

void impl_WebView_GoForward(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::goForward(s);
}
KOALA_INTEROP_DIRECT_V1(WebView_GoForward, KNativePointer)

void impl_WebView_Reload(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::reload(s);
}
KOALA_INTEROP_DIRECT_V1(WebView_Reload, KNativePointer)

void impl_WebView_StopLoading(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::stopLoading(s);
}
KOALA_INTEROP_DIRECT_V1(WebView_StopLoading, KNativePointer)

KInt impl_WebView_CanGoBack(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return 0;
    webview::tick(s);
    return webview::canGoBack(s) ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(WebView_CanGoBack, KInt, KNativePointer)

KInt impl_WebView_CanGoForward(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return 0;
    webview::tick(s);
    return webview::canGoForward(s) ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(WebView_CanGoForward, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// JavaScript evaluation + script messages (polled)
// ---------------------------------------------------------------------------

void impl_WebView_EvaluateJavaScript(KNativePointer self, const KStringPtr& script) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::evaluateJavaScript(s, script.c_str() ? script.c_str() : "");
}
KOALA_INTEROP_V2(WebView_EvaluateJavaScript, KNativePointer, KStringPtr)

KInt impl_WebView_HasEvalResult(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return 0;
    webview::tick(s);
    std::lock_guard<std::mutex> lock(s->m);
    return s->evalReady ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(WebView_HasEvalResult, KInt, KNativePointer)

KStringPtr impl_WebView_PollEvalResult(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return KStringPtr("");
    webview::tick(s);
    std::lock_guard<std::mutex> lock(s->m);
    if (!s->evalReady) return KStringPtr("");
    KStringPtr result(s->lastEval.c_str());
    s->lastEval.clear();
    s->evalReady = false;
    return result;
}
KOALA_INTEROP_1(WebView_PollEvalResult, KStringPtr, KNativePointer)

void impl_WebView_RegisterScriptHandler(KNativePointer self, const KStringPtr& name) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::registerScriptHandler(s, name.c_str() ? name.c_str() : "");
}
KOALA_INTEROP_V2(WebView_RegisterScriptHandler, KNativePointer, KStringPtr)

void impl_WebView_UnregisterScriptHandler(KNativePointer self, const KStringPtr& name) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::unregisterScriptHandler(s, name.c_str() ? name.c_str() : "");
}
KOALA_INTEROP_V2(WebView_UnregisterScriptHandler, KNativePointer, KStringPtr)

KStringPtr impl_WebView_PollScriptMessage(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return KStringPtr("");
    webview::tick(s);
    std::lock_guard<std::mutex> lock(s->m);
    if (s->scriptMessages.empty()) return KStringPtr("");
    std::string msg = s->scriptMessages.front();
    s->scriptMessages.pop_front();
    return KStringPtr(msg.c_str());
}
KOALA_INTEROP_1(WebView_PollScriptMessage, KStringPtr, KNativePointer)

// ---------------------------------------------------------------------------
// Compositing
// ---------------------------------------------------------------------------

KInt impl_WebView_Snapshot(KNativePointer self, KInteropBuffer rgbaOut) {
    auto* s = getWebViewState(self);
    if (!s) return 0;
    uint8_t* out = reinterpret_cast<uint8_t*>(rgbaOut.data);
    int capacity = static_cast<int>(rgbaOut.length);
    return static_cast<KInt>(webview::snapshot(s, out, capacity));
}
KOALA_INTEROP_2(WebView_Snapshot, KInt, KNativePointer, KInteropBuffer)

// ---------------------------------------------------------------------------
// Polled state
// ---------------------------------------------------------------------------

KStringPtr impl_WebView_GetTitle(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return KStringPtr("");
    webview::tick(s);
    std::lock_guard<std::mutex> lock(s->m);
    return KStringPtr(s->title.c_str());
}
KOALA_INTEROP_1(WebView_GetTitle, KStringPtr, KNativePointer)

KStringPtr impl_WebView_GetUrl(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return KStringPtr("");
    webview::tick(s);
    std::lock_guard<std::mutex> lock(s->m);
    return KStringPtr(s->url.c_str());
}
KOALA_INTEROP_1(WebView_GetUrl, KStringPtr, KNativePointer)

KInt impl_WebView_GetProgress(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return 0;
    webview::tick(s);
    std::lock_guard<std::mutex> lock(s->m);
    return s->progress;
}
KOALA_INTEROP_DIRECT_1(WebView_GetProgress, KInt, KNativePointer)

KInt impl_WebView_IsLoading(KNativePointer self) {
    auto* s = getWebViewState(self);
    if (!s) return 0;
    webview::tick(s);
    std::lock_guard<std::mutex> lock(s->m);
    return s->loading ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(WebView_IsLoading, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Geometry + input
// ---------------------------------------------------------------------------

void impl_WebView_SetBounds(KNativePointer self, KInt x, KInt y, KInt w, KInt h) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::setBounds(s, static_cast<int>(x), static_cast<int>(y), static_cast<int>(w), static_cast<int>(h));
}
KOALA_INTEROP_DIRECT_V5(WebView_SetBounds, KNativePointer, KInt, KInt, KInt, KInt)

void impl_WebView_ForwardPointerEvent(KNativePointer self, KInt type, KFloat x, KFloat y, KInt button, KInt modifiers) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::forwardPointerEvent(s, static_cast<int>(type), static_cast<float>(x),
                                 static_cast<float>(y), static_cast<int>(button),
                                 static_cast<int>(modifiers));
}
KOALA_INTEROP_DIRECT_V6(WebView_ForwardPointerEvent, KNativePointer, KInt, KFloat, KFloat, KInt, KInt)

void impl_WebView_ForwardKeyEvent(KNativePointer self, KInt type, KInt key, KInt modifiers, KInt isPressed) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::forwardKeyEvent(s, static_cast<int>(type), static_cast<int>(key),
                             static_cast<int>(modifiers), static_cast<int>(isPressed));
}
KOALA_INTEROP_DIRECT_V5(WebView_ForwardKeyEvent, KNativePointer, KInt, KInt, KInt, KInt)

void impl_WebView_ForwardTextInput(KNativePointer self, const KStringPtr& text) {
    auto* s = getWebViewState(self);
    if (!s) return;
    webview::forwardTextInput(s, text.c_str() ? text.c_str() : "");
}
KOALA_INTEROP_V2(WebView_ForwardTextInput, KNativePointer, KStringPtr)
