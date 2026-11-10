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

#ifdef KOALA_OHOS

#include <string>
#include <mutex>
#include <dlfcn.h>

// OpenHarmony backend — thin native stub.
//
// ArkWeb's `Web` ArkUI component cannot be instantiated from native code and
// cannot share a surface with the XComponent that hosts the ArkTS VM, so there
// is no native ArkWeb instance behind a WebViewState. The real browser is an
// ArkTS host `Web` component placed as a *sibling* of the XComponent in the host
// page's `Stack` (see arktsx/framework/platforms/ohos/.../components/WebviewHost.ets).
//
// Consequently every command below is a documented no-op: the host `WebviewController`
// performs the actual work, and this backend only keeps the polled WebViewState
// coherent so the unified `arktsx.webview` controller still sees a valid handle.
//
// The eventual JS bridge is the native ArkWeb controller API
//   OH_ArkWeb_GetNativeAPI(ARKWEB_NATIVE_COMPONENT) -> ArkWeb_ComponentAPI
//   OH_ArkWeb_GetNativeAPI(ARKWEB_NATIVE_CONTROLLER) -> ArkWeb_ControllerAPI
// whose `runJavaScript` / `registerJavaScriptProxy` / `refresh` map onto
// evaluateJavaScript / registerScriptHandler / reload. The rest of the IDL
// surface (loadUrl/goBack/...) has no native ArkWeb equivalent and always stays
// in the host shim, so `-lohweb` is intentionally NOT linked here.

namespace webview {

namespace {

// The native module is loaded by the Panda VM (not NAPI), so it has no napi_env
// of its own. It reaches the host `WebviewHostBridge` through the framework's
// exported `ohos_webview_send` (registered in arktsxcomponent.cpp) which the
// host wires up via NativeModuleContext.registerWebviewBridge(...).
using SendFn = void (*)(const char*, const char*, const char*);

SendFn webviewSend() {
    static SendFn fn = nullptr;
    static bool resolved = false;
    if (!resolved) {
        resolved = true;
        // libarktsxcomponent.so (the NAPI host module) is loaded RTLD_LOCAL, so
        // its symbols are not in the default scope. dlopen it explicitly (the
        // linker finds the already-loaded module) and resolve the bridge symbol
        // from that handle.
        void* lib = dlopen("libarktsxcomponent.so", RTLD_NOW | RTLD_GLOBAL);
        if (lib != nullptr) {
            fn = reinterpret_cast<SendFn>(dlsym(lib, "ohos_webview_send"));
        }
        if (fn == nullptr) LOGE("webview-ohos: ohos_webview_send NOT FOUND (dlopen=%{public}p)", lib);
    }
    return fn;
}

void sendCommand(const char* cmd, const char* a1 = nullptr, const char* a2 = nullptr) {
    auto fn = webviewSend();
    if (fn) fn(cmd, a1, a2);
}

// The most recently created WebViewState; the host -> native state bridge
// (ohos_webview_state_update) targets it. A single webview is the common case;
// multiple simultaneous webviews would need a handle-keyed map here.
WebViewState* g_current = nullptr;

} // namespace

// Host -> native state update, exported for the framework's NAPI glue to call
// (found via dlsym in arktsxcomponent.cpp). Each host `Web` callback forwards
// the page's live state here so the polled getters see currentUrl/title/
// progress/loading.
extern "C" void ohos_webview_state_update(const char* url, const char* title,
                                          int progress, int loading,
                                          int canGoBack, int canGoForward) {
    auto* s = g_current;
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->m);
    if (url) s->url = url;
    if (title) s->title = title;
    s->progress = progress;
    s->loading = loading != 0;
    s->canGoBackCache = canGoBack != 0;
    s->canGoForwardCache = canGoForward != 0;
}

WebViewState* create(const std::string& url, const std::string& html, const std::string& baseUrl,
                     bool jsEnabled, const std::string& userAgent, int width, int height,
                     void* environment, void* appContext) {
    (void)environment;
    (void)appContext;
    (void)html;
    (void)baseUrl;
    (void)jsEnabled;
    (void)userAgent;
    // No native ArkWeb instance exists; `platform` stays nullptr to mark the
    // "overlay / not-supported natively" mode. The state is still allocated so
    // the ArkTS side receives a valid handle whose polled getters return the
    // values mirrored here.
    auto* s = new WebViewState();
    s->platform = nullptr;
    s->w = width > 0 ? width : 800;
    s->h = height > 0 ? height : 600;
    s->url = url;
    // Wake the host `Web` component and hand it the initial URL; the host
    // WebviewHostBridge executes these against its WebviewController.
    g_current = s;
    sendCommand("show");
    if (!url.empty()) sendCommand("loadUrl", url.c_str());
    return s;
}

void destroy(WebViewState* s) {
    if (!s) return;
    {
        std::lock_guard<std::mutex> lock(s->m);
        if (s->destroyed) return;
        s->destroyed = true;
        s->platform = nullptr;
    }
    // Tell the host to hide the sibling `Web` overlay. sendCommand is outside
    // the lock — the host callback can be re-entrant.
    sendCommand("hide");
}

// --- navigation (documented no-ops — executed by the host WebviewController) ---

void loadUrl(WebViewState* s, const std::string& url) {
    if (!s) return;
    {
        std::lock_guard<std::mutex> lock(s->m);
        s->url = url;
    }
    // sendCommand crosses back into the host ArkUI thread; never hold s->m
    // across it (the host's state push can block on the same mutex → deadlock).
    sendCommand("loadUrl", url.c_str());
}

void loadHtml(WebViewState* s, const std::string& html, const std::string& baseUrl) {
    if (!s) return;
    sendCommand("loadHtml", html.c_str(), baseUrl.c_str());
}

void goBack(WebViewState* s) {
    (void)s;
    sendCommand("goBack");
}

void goForward(WebViewState* s) {
    (void)s;
    sendCommand("goForward");
}

void reload(WebViewState* s) {
    (void)s;
    sendCommand("reload");
}

void stopLoading(WebViewState* s) {
    (void)s;
    sendCommand("stopLoading");
}

bool canGoBack(WebViewState* s) {
    (void)s;
    return false; // Host shim: controller.accessBackward()
}

bool canGoForward(WebViewState* s) {
    (void)s;
    return false; // Host shim: controller.accessForward()
}

// --- JavaScript evaluation + script messages ---

void evaluateJavaScript(WebViewState* s, const std::string& script) {
    (void)s;
    sendCommand("evaluateJavaScript", script.c_str());
}

void registerScriptHandler(WebViewState* s, const std::string& name) {
    if (!s) return;
    // Record the handler name in the shared state (the future
    // ArkWeb_ControllerAPI.registerJavaScriptProxy bridge will key on it).
    std::lock_guard<std::mutex> lock(s->m);
    s->scriptHandler = name;
}

void unregisterScriptHandler(WebViewState* s, const std::string& name) {
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->m);
    if (s->scriptHandler == name) s->scriptHandler.clear();
}

// --- compositing ---

int snapshot(WebViewState* s, uint8_t* rgbaOut, int capacity) {
    (void)s;
    (void)rgbaOut;
    (void)capacity;
    // Mobile overlay: pixels never flow through the framework, so there is no
    // frame to write. The host `Web` component renders natively.
    return 0;
}

// --- geometry + input ---

void setBounds(WebViewState* s, int x, int y, int w, int h) {
    if (!s) return;
    bool changed = false;
    {
        std::lock_guard<std::mutex> lock(s->m);
        changed = (s->x != x || s->y != y || s->w != w || s->h != h);
        s->x = x;
        s->y = y;
        s->w = w;
        s->h = h;
    }
    // Forward only on change, and outside the lock (the host callback can be
    // re-entrant). The host sibling `Web` overlay positions itself over the
    // koala app's webview layout box.
    if (changed) {
        char bounds[64];
        snprintf(bounds, sizeof(bounds), "%d,%d,%d,%d", x, y, w, h);
        sendCommand("setBounds", bounds);
    }
}

void forwardPointerEvent(WebViewState*, int, float, float, int, int) {
    // The host `Web` component handles its own input natively (it is a real
    // ArkUI view overlaid on the XComponent); no synthetic input forwarding.
}

void forwardKeyEvent(WebViewState*, int, int, int, int) {
    // See forwardPointerEvent.
}

void forwardTextInput(WebViewState*, const std::string&) {
    // See forwardPointerEvent.
}

void tick(WebViewState* s) {
    (void)s;
    // No native event loop to service: the host `Web` callbacks update state
    // through the host bridge, not through this stub.
}

} // namespace webview

#endif // KOALA_OHOS
