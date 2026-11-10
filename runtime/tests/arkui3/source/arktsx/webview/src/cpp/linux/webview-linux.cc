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

#ifdef KOALA_LINUX

#include <string>

// Linux stub backend.
//
// On Linux the webview is driven by a headless Chromium process over the Chrome
// DevTools Protocol (arktsx/webview/lib/chromium.ets), not by a native browser
// surface. The ANI native module must still build so the ArkTS layer can link
// against the WebViewNative bindings (used by the mobile overlays), but every
// operation here is a no-op: no native view is ever created on Linux, so
// create() just allocates the shared WebViewState shell and the polled slots
// stay at their defaults.

namespace webview {

WebViewState* create(const std::string& url, const std::string&, const std::string&,
                     bool, const std::string&, int, int, KNativePointer, KNativePointer) {
    auto* s = new WebViewState();
    s->url = url;
    return s;
}

void destroy(WebViewState* s) {
    delete s;
}

void loadUrl(WebViewState* s, const std::string& url) {
    s->url = url;
}

void loadHtml(WebViewState*, const std::string&, const std::string&) {}
void goBack(WebViewState*) {}
void goForward(WebViewState*) {}
void reload(WebViewState*) {}
void stopLoading(WebViewState*) {}
bool canGoBack(WebViewState*) { return false; }
bool canGoForward(WebViewState*) { return false; }
void evaluateJavaScript(WebViewState*, const std::string&) {}
void registerScriptHandler(WebViewState*, const std::string&) {}
void unregisterScriptHandler(WebViewState*, const std::string&) {}
int snapshot(WebViewState*, uint8_t*, int) { return 0; }
void setBounds(WebViewState* s, int x, int y, int w, int h) {
    s->x = x;
    s->y = y;
    s->w = w;
    s->h = h;
}
void forwardPointerEvent(WebViewState*, int, float, float, int, int) {}
void forwardKeyEvent(WebViewState*, int, int, int, int) {}
void forwardTextInput(WebViewState*, const std::string&) {}
void tick(WebViewState*) {}

} // namespace webview

#endif // KOALA_LINUX
