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

// iOS backend: WKWebView sibling UIView overlay ("native-view host overlay").
//
// The WKWebView is a real UIView added as a sibling over the host window's
// render surface; the browser composites itself (zero-copy) and handles its own
// input/IME, so forwardPointerEvent/forwardKeyEvent/forwardTextInput and
// snapshot() are no-ops (snapshot returns 0). State is pushed from
// WKNavigationDelegate callbacks and KVO (title/estimatedProgress/URL) into the
// shared WebViewState under its mutex, then read by the polled getters.
//
// Memory management is MANUAL (MRC), not ARC: this TU is compiled via Meson's
// objcpp_args, which the webview meson.build does not wire (only cpp_args is
// passed to shared_library), so -fobjc-arc is NOT applied and the -DKOALA_*
// cflags do NOT reach this file. Do NOT add an `#ifdef KOALA_IOS` guard here —
// it would compile the TU empty. ObjC classes are declared at global scope
// (ObjC runtime uses flat names, so they cannot live inside namespace webview).

#import <WebKit/WebKit.h>
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>

#include "webview-interop.h"

#include <cstdint>
#include <mutex>
#include <string>

// ---------------------------------------------------------------------------
// ObjC <-> std::string helpers
// ---------------------------------------------------------------------------

static NSString* nsString(const std::string& s) {
    return [NSString stringWithUTF8String:s.c_str()];
}

static std::string stdString(NSString* s) {
    if (s == nil) return std::string();
    const char* utf8 = [s UTF8String];
    return utf8 ? std::string(utf8) : std::string();
}

// ---------------------------------------------------------------------------
// Thread marshalling. WKWebView is main-thread-only: every call that touches it
// is marshalled to the main queue. create()/destroy()/canGoBack()/canGoForward()
// use the synchronous variant so the WebViewState handle is valid when the call
// returns (a dispatch_async here would race the finalizer's delete).
// ---------------------------------------------------------------------------

typedef void (^VoidBlock)(void);

static void onMain(VoidBlock block) {
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_async(dispatch_get_main_queue(), block);
    }
}

static void onMainSync(VoidBlock block) {
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
}

static WKWebView* wkView(WebViewState* s) {
    return s ? (WKWebView*)s->platform : nil;
}

// ---------------------------------------------------------------------------
// ObjC bridge classes. A single WebViewBridge is attached to the WKWebView via
// an associated object (OBJC_ASSOCIATION_RETAIN_NONATOMIC); it owns strong
// references to the delegate/handler/observer objects, because WKWebView's
// navigationDelegate/UIDelegate properties are weak (assign) and would
// otherwise let them be deallocated immediately.
// ---------------------------------------------------------------------------

@interface WebViewScriptMessageHandler : NSObject <WKScriptMessageHandler>
{
@public
    WebViewState* state;
}
@end

@implementation WebViewScriptMessageHandler
- (void)userContentController:(WKUserContentController*)userContentController
       didReceiveScriptMessage:(WKScriptMessage*)message {
    (void)userContentController;
    std::string name = stdString(message.name);
    std::string body;
    id payload = message.body;
    if (payload == nil || payload == [NSNull null]) {
        body = "null";
    } else if ([payload isKindOfClass:[NSString class]]) {
        body = stdString((NSString*)payload);
    } else if ([payload isKindOfClass:[NSNumber class]]) {
        body = stdString([(NSNumber*)payload stringValue]);
    } else {
        NSData* data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
        if (data) {
            NSString* json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            body = stdString(json);
            [json release];
        } else {
            body = stdString([payload description]);
        }
    }
    // "name\0body" — mirrors the Linux WebKitGTK script-message serialization.
    std::string msg = name;
    msg.push_back('\0');
    msg += body;
    if (state) {
        std::lock_guard<std::mutex> lock(state->m);
        state->scriptMessages.push_back(msg);
    }
}
@end

@interface WebViewNavigationDelegate : NSObject <WKNavigationDelegate>
{
@public
    WebViewState* state;
}
@end

@implementation WebViewNavigationDelegate
- (void)webView:(WKWebView*)webView didStartProvisionalNavigation:(WKNavigation*)navigation {
    (void)navigation;
    std::lock_guard<std::mutex> lock(state->m);
    state->loading = true;
    state->progress = 0;
    NSURL* u = webView.URL;
    if (u) state->url = stdString(u.absoluteString);
}

- (void)webView:(WKWebView*)webView didFinishNavigation:(WKNavigation*)navigation {
    (void)navigation;
    std::lock_guard<std::mutex> lock(state->m);
    state->loading = false;
    state->progress = 100;
    NSURL* u = webView.URL;
    if (u) state->url = stdString(u.absoluteString);
}

- (void)webView:(WKWebView*)webView didFailNavigation:(WKNavigation*)navigation withError:(NSError*)error {
    (void)webView; (void)navigation; (void)error;
    // WebViewState has no error slot; the ArkTS side surfaces failure via
    // isLoading -> false. A follow-up could stash error.localizedDescription.
    std::lock_guard<std::mutex> lock(state->m);
    state->loading = false;
}

- (void)webView:(WKWebView*)webView didFailProvisionalNavigation:(WKNavigation*)navigation withError:(NSError*)error {
    (void)webView; (void)navigation; (void)error;
    std::lock_guard<std::mutex> lock(state->m);
    state->loading = false;
    state->progress = 100;
}
@end

@interface WebViewUIDelegate : NSObject <WKUIDelegate>
{
@public
    WebViewState* state;
}
@end

@implementation WebViewUIDelegate
// Route target=_blank / window.open() back into the same WKWebView instead of
// dropping the navigation (WKWebView has no new-window UI otherwise).
- (WKWebView*)webView:(WKWebView*)webView
    createWebViewWithConfiguration:(WKWebViewConfiguration*)configuration
               forNavigationAction:(WKNavigationAction*)navigationAction
                    windowFeatures:(WKWindowFeatures*)windowFeatures {
    (void)configuration; (void)windowFeatures;
    if (navigationAction.targetFrame == nil) {
        [webView loadRequest:navigationAction.request];
    }
    return nil;
}
@end

@interface WebViewStateObserver : NSObject
{
@public
    WebViewState* state;
}
@end

@implementation WebViewStateObserver
- (void)observeValueForKeyPath:(NSString*)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id>*)change
                       context:(void*)context {
    (void)change; (void)context;
    if (!state || ![object isKindOfClass:[WKWebView class]]) return;
    WKWebView* webView = (WKWebView*)object;
    std::lock_guard<std::mutex> lock(state->m);
    if ([keyPath isEqualToString:@"title"]) {
        state->title = stdString(webView.title);
    } else if ([keyPath isEqualToString:@"estimatedProgress"]) {
        state->progress = (int)(webView.estimatedProgress * 100.0 + 0.5);
    } else if ([keyPath isEqualToString:@"URL"]) {
        NSURL* u = webView.URL;
        if (u) state->url = stdString(u.absoluteString);
    }
}
@end

static char kBridgeKey;

@interface WebViewBridge : NSObject
{
@public
    WebViewNavigationDelegate* navigationDelegate;
    WebViewUIDelegate* uiDelegate;
    WebViewScriptMessageHandler* scriptHandler;
    WebViewStateObserver* observer;
    WebViewState* state;
}
@end

@implementation WebViewBridge
- (void)dealloc {
    if (navigationDelegate) [navigationDelegate release];
    if (uiDelegate) [uiDelegate release];
    if (scriptHandler) [scriptHandler release];
    if (observer) [observer release];
    [super dealloc];
}
@end

// ---------------------------------------------------------------------------
// Host view discovery. The iOS app shell's render surface is the host window's
// root view; WKWebView is added as a sibling above it. (Host glue may later
// expose the exact surface UIView explicitly; the key-window root is the
// default for now.)
// ---------------------------------------------------------------------------

static UIView* hostRootView() {
    UIApplication* app = [UIApplication sharedApplication];
    UIWindow* window = nil;
    for (UIScene* scene in app.connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            for (UIWindow* w in ((UIWindowScene*)scene).windows) {
                if (w.isKeyWindow) {
                    window = w;
                    break;
                }
            }
        }
        if (window) break;
    }
    if (!window) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        window = [app.windows firstObject];
#pragma clang diagnostic pop
    }
    UIView* root = window.rootViewController.view;
    return root ? root : window;
}

// ---------------------------------------------------------------------------
// webview namespace implementation
// ---------------------------------------------------------------------------

namespace webview {

WebViewState* create(const std::string& url, const std::string& html, const std::string& baseUrl,
                     bool jsEnabled, const std::string& userAgent, int width, int height,
                     void* environment, void* appContext) {
    (void)environment;
    (void)appContext;
    auto* s = new WebViewState();
    s->w = width > 0 ? width : 800;
    s->h = height > 0 ? height : 600;
    s->x = 0;
    s->y = 0;
    s->url = url;

    WebViewState* state = s;
    std::string ua = userAgent;
    std::string loadUrlStr = url;
    std::string loadHtmlStr = html;
    std::string loadBaseStr = baseUrl;
    bool js = jsEnabled;
    int w = s->w;
    int h = s->h;

    onMainSync(^{
        @autoreleasepool {
            WKWebViewConfiguration* configuration = [[WKWebViewConfiguration alloc] init];
            configuration.preferences.javaScriptEnabled = js;
            // DOM storage (localStorage/sessionStorage) is enabled by default via
            // the default website data store; there is no per-config toggle.

            WKWebView* view = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, w, h)
                                                 configuration:configuration];
            [configuration release];
            if (!view) {
                state->platform = nullptr;
                return;
            }

            if (!ua.empty()) {
                view.customUserAgent = nsString(ua);
            }

            WebViewNavigationDelegate* nav = [[WebViewNavigationDelegate alloc] init];
            nav->state = state;
            view.navigationDelegate = nav;

            WebViewUIDelegate* ui = [[WebViewUIDelegate alloc] init];
            ui->state = state;
            view.UIDelegate = ui;

            WebViewScriptMessageHandler* handler = [[WebViewScriptMessageHandler alloc] init];
            handler->state = state;

            WebViewStateObserver* observer = [[WebViewStateObserver alloc] init];
            observer->state = state;
            [view addObserver:observer forKeyPath:@"title" options:NSKeyValueObservingOptionNew context:nil];
            [view addObserver:observer forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:nil];
            [view addObserver:observer forKeyPath:@"URL" options:NSKeyValueObservingOptionNew context:nil];

            // Attach the auxiliary objects to the WKWebView for its lifetime.
            WebViewBridge* bridge = [[WebViewBridge alloc] init];
            bridge->navigationDelegate = nav;
            bridge->uiDelegate = ui;
            bridge->scriptHandler = handler;
            bridge->observer = observer;
            bridge->state = state;
            objc_setAssociatedObject(view, &kBridgeKey, bridge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [bridge release];

            state->platform = view;

            UIView* host = hostRootView();
            if (host) {
                view.autoresizingMask = UIViewAutoresizingNone;
                [host addSubview:view];
            }

            if (!loadUrlStr.empty()) {
                NSURL* u = [NSURL URLWithString:nsString(loadUrlStr)];
                if (u) [view loadRequest:[NSURLRequest requestWithURL:u]];
            } else if (!loadHtmlStr.empty()) {
                NSURL* base = loadBaseStr.empty() ? nil : [NSURL URLWithString:nsString(loadBaseStr)];
                [view loadHTMLString:nsString(loadHtmlStr) baseURL:base];
            }
        }
    });

    return s;
}

void destroy(WebViewState* s) {
    if (!s) return;
    {
        std::lock_guard<std::mutex> lock(s->m);
        if (s->destroyed) return;
        s->destroyed = true;
    }
    onMainSync(^{
        WKWebView* view = wkView(s);
        s->platform = nullptr;
        if (!view) return;

        WebViewBridge* bridge = (WebViewBridge*)objc_getAssociatedObject(view, &kBridgeKey);

        // KVO: removeObserver throws if the key path was never observed.
        if (bridge && bridge->observer) {
            @try {
                [view removeObserver:bridge->observer forKeyPath:@"title"];
                [view removeObserver:bridge->observer forKeyPath:@"estimatedProgress"];
                [view removeObserver:bridge->observer forKeyPath:@"URL"];
            } @catch (NSException* e) {
                (void)e;
            }
        }

        std::string handlerName;
        {
            std::lock_guard<std::mutex> lock(s->m);
            handlerName = s->scriptHandler;
            s->scriptHandler.clear();
        }
        if (!handlerName.empty() && bridge && bridge->scriptHandler) {
            [view.configuration.userContentController removeScriptMessageHandlerForName:nsString(handlerName)];
        }

        [view removeFromSuperview];
        [view release];  // releases the bridge (associated object) -> releases delegates/observer
        std::lock_guard<std::mutex> lock(s->m);
        s->loading = false;
    });
}

void loadUrl(WebViewState* s, const std::string& url) {
    NSString* u = nsString(url);
    onMain(^{
        WKWebView* v = wkView(s);
        if (!v) return;
        NSURL* nsu = [NSURL URLWithString:u];
        if (nsu) [v loadRequest:[NSURLRequest requestWithURL:nsu]];
    });
}

void loadHtml(WebViewState* s, const std::string& html, const std::string& baseUrl) {
    NSString* h = nsString(html);
    NSString* b = baseUrl.empty() ? nil : nsString(baseUrl);
    onMain(^{
        WKWebView* v = wkView(s);
        if (!v) return;
        NSURL* base = b ? [NSURL URLWithString:b] : nil;
        [v loadHTMLString:h baseURL:base];
    });
}

void goBack(WebViewState* s) {
    onMain(^{
        WKWebView* v = wkView(s);
        if (v) [v goBack];
    });
}

void goForward(WebViewState* s) {
    onMain(^{
        WKWebView* v = wkView(s);
        if (v) [v goForward];
    });
}

void reload(WebViewState* s) {
    onMain(^{
        WKWebView* v = wkView(s);
        if (v) [v reload];
    });
}

void stopLoading(WebViewState* s) {
    onMain(^{
        WKWebView* v = wkView(s);
        if (v) [v stopLoading];
    });
}

bool canGoBack(WebViewState* s) {
    __block bool result = false;
    onMainSync(^{
        WKWebView* v = wkView(s);
        result = v ? v.canGoBack : false;
    });
    return result;
}

bool canGoForward(WebViewState* s) {
    __block bool result = false;
    onMainSync(^{
        WKWebView* v = wkView(s);
        result = v ? v.canGoForward : false;
    });
    return result;
}

void evaluateJavaScript(WebViewState* s, const std::string& script) {
    NSString* js = nsString(script);
    WebViewState* state = s;
    onMain(^{
        WKWebView* v = wkView(state);
        if (!v) return;
        [v evaluateJavaScript:js completionHandler:^(id result, NSError* error) {
            std::string out;
            if (error) {
                out = "__error__: " + stdString(error.localizedDescription);
            } else if (result == nil || result == [NSNull null]) {
                out = "undefined";
            } else if ([result isKindOfClass:[NSString class]]) {
                out = stdString((NSString*)result);
            } else if ([result isKindOfClass:[NSNumber class]]) {
                out = stdString([(NSNumber*)result stringValue]);
            } else {
                NSData* data = [NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
                if (data) {
                    NSString* json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                    out = stdString(json);
                    [json release];
                } else {
                    out = stdString([result description]);
                }
            }
            std::lock_guard<std::mutex> lock(state->m);
            // Best-effort: a pending completion is not expected after destroy(),
            // but guard the polled slot anyway.
            if (!state->destroyed) state->lastEval = out;
        }];
    });
}

void registerScriptHandler(WebViewState* s, const std::string& name) {
    NSString* nsName = nsString(name);
    onMain(^{
        WKWebView* v = wkView(s);
        if (!v) return;
        WebViewBridge* bridge = (WebViewBridge*)objc_getAssociatedObject(v, &kBridgeKey);
        WKUserContentController* controller = v.configuration.userContentController;

        std::string previous;
        {
            std::lock_guard<std::mutex> lock(s->m);
            previous = s->scriptHandler;
        }
        if (previous == name) return;
        if (!previous.empty()) {
            [controller removeScriptMessageHandlerForName:nsString(previous)];
        }
        {
            std::lock_guard<std::mutex> lock(s->m);
            s->scriptHandler = name;
        }
        if (!name.empty() && bridge && bridge->scriptHandler) {
            [controller addScriptMessageHandler:bridge->scriptHandler name:nsName];
        }
    });
}

void unregisterScriptHandler(WebViewState* s, const std::string& name) {
    NSString* nsName = nsString(name);
    onMain(^{
        WKWebView* v = wkView(s);
        if (!v) return;
        WKUserContentController* controller = v.configuration.userContentController;
        if (!name.empty()) {
            [controller removeScriptMessageHandlerForName:nsName];
        }
        std::lock_guard<std::mutex> lock(s->m);
        if (s->scriptHandler == name) s->scriptHandler.clear();
    });
}

int snapshot(WebViewState* s, uint8_t* rgbaOut, int capacity) {
    (void)s; (void)rgbaOut; (void)capacity;
    // iOS composites the WKWebView natively (zero-copy overlay); no pixels flow
    // through Skia, so snapshot() reports 0 bytes. Future CPU fallback:
    // -[WKWebView takeSnapshotWithConfiguration:completionHandler:].
    return 0;
}

void setBounds(WebViewState* s, int x, int y, int w, int h) {
    {
        std::lock_guard<std::mutex> lock(s->m);
        s->x = x;
        s->y = y;
        s->w = w;
        s->h = h;
    }
    onMain(^{
        WKWebView* v = wkView(s);
        if (v) v.frame = CGRectMake((CGFloat)x, (CGFloat)y, (CGFloat)w, (CGFloat)h);
    });
}

void forwardPointerEvent(WebViewState*, int, float, float, int, int) {
    // WKWebView is a real view and handles its own input/IME natively; these
    // are only used by the desktop snapshot path (Linux).
}

void forwardKeyEvent(WebViewState*, int, int, int, int) {
    // See forwardPointerEvent.
}

void forwardTextInput(WebViewState*, const std::string&) {
    // See forwardPointerEvent.
}

void tick(WebViewState*) {
    // Delegate callbacks and KVO run on the main run loop, serviced by the host
    // app independently; the polled getters read state that is already updated.
}

} // namespace webview
