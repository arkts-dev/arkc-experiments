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

#ifndef WEBVIEW_INTEROP_H
#define WEBVIEW_INTEROP_H

#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <string>
#include <deque>
#include <vector>
#include <mutex>
#include <condition_variable>
#include <atomic>

#include "koala-types.h"
#include "common-interop.h"
#include "interop-logging.h"
#include "callback-resource.h"

// Shared state for one webview instance. One WebViewState per native handle
// (the opaque pointer returned by WebView.create()). The platform backend runs
// on its own thread and updates the polled fields from its signal callbacks;
// the interop layer reads them under `m`. The mutex therefore guards every
// field written by the backend thread and read by the ArkTS thread.
struct WebViewState {
    void* platform;                 // platform handle (WebKitWebView*, etc.)
    int w;                          // requested width (backend-thread owned)
    int h;                          // requested height (backend-thread owned)
    int x;                          // overlay x (setBounds)
    int y;                          // overlay y
    std::string url;
    std::string title;
    std::string lastEval;           // polled evaluateJavaScript result (empty = none)
    bool evalReady;                 // lastEval holds a staged result (even empty)
    std::deque<std::string> scriptMessages; // "name\0body"
    std::string scriptHandler;      // currently registered script handler name
    bool loading;
    int progress;                   // 0..100
    bool canGoBackCache;            // cached navigation state (backend-thread owned)
    bool canGoForwardCache;
    std::mutex m;
    std::condition_variable cv;     // signals create()/destroy() completion
    bool created;                   // platform view created on the backend thread
    bool destroyed;
    // Async snapshot staging: the backend thread swizzles the latest frame into
    // snapshotStage and sets snapshotReady; snapshot() copies it out under `m`
    // and requests the next capture.
    std::vector<uint8_t> snapshotStage;
    int snapshotBytes;              // staged bytes (0 = none ready)
    bool snapshotReady;
    bool snapshotPending;           // a capture is already in flight
    std::atomic<int> refCount;      // 1 = ArkTS owner; +1 per in-flight async op

    WebViewState()
        : platform(nullptr), w(0), h(0), x(0), y(0),
          evalReady(false), loading(false), progress(0),
          canGoBackCache(false), canGoForwardCache(false),
          created(false), destroyed(false),
          snapshotBytes(0), snapshotReady(false), snapshotPending(false),
          refCount(1) {}
};

inline WebViewState* getWebViewState(KNativePointer handle) {
    return reinterpret_cast<WebViewState*>(handle);
}

// Refcount helpers: the ArkTS owner holds one ref (from the constructor); each
// in-flight async operation (snapshot, eval) holds another so the state is not
// freed while a backend callback can still touch it. The last release deletes.
inline void acquireWebViewRef(WebViewState* s) {
    s->refCount.fetch_add(1, std::memory_order_relaxed);
}

inline void releaseWebViewRef(WebViewState* s) {
    if (s->refCount.fetch_sub(1, std::memory_order_acq_rel) == 1) {
        delete s;
    }
}

// Per-platform backend, implemented in src/cpp/<platform>/webview-<platform>.cc.
// Linux (WebKitGTK offscreen snapshot) is the Phase-1 reference; Android/OHOS/
// iOS/macOS are added by follow-up phases and only linked for their own target.
namespace webview {

WebViewState* create(const std::string& url, const std::string& html, const std::string& baseUrl,
                     bool jsEnabled, const std::string& userAgent, int width, int height,
                     void* environment, void* appContext);
// Frees platform resources owned by the state. Idempotent (guarded by
// `destroyed`); does NOT free the WebViewState itself — the caller (explicit
// destroy() or the finalizer) deletes it.
void destroy(WebViewState* s);
void loadUrl(WebViewState* s, const std::string& url);
void loadHtml(WebViewState* s, const std::string& html, const std::string& baseUrl);
void goBack(WebViewState* s);
void goForward(WebViewState* s);
void reload(WebViewState* s);
void stopLoading(WebViewState* s);
bool canGoBack(WebViewState* s);
bool canGoForward(WebViewState* s);
void evaluateJavaScript(WebViewState* s, const std::string& script);
void registerScriptHandler(WebViewState* s, const std::string& name);
void unregisterScriptHandler(WebViewState* s, const std::string& name);
// Writes an RGBA_8888 frame (up to width*height*4 bytes) into rgbaOut and
// returns bytes written (0 = none / mobile overlay).
int snapshot(WebViewState* s, uint8_t* rgbaOut, int capacity);
void setBounds(WebViewState* s, int x, int y, int w, int h);
void forwardPointerEvent(WebViewState* s, int type, float x, float y, int button, int modifiers);
void forwardKeyEvent(WebViewState* s, int type, int key, int modifiers, int isPressed);
void forwardTextInput(WebViewState* s, const std::string& text);
// Services the platform event loop so backend signal callbacks (load-changed,
// title, progress, script messages, eval results) refresh the polled state.
// A no-op on the push-based mobile backends.
void tick(WebViewState* s);

} // namespace webview

#endif // WEBVIEW_INTEROP_H
