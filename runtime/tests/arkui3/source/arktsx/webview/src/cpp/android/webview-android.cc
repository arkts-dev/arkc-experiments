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

#ifdef KOALA_ANDROID

#include <jni.h>
#include <android/log.h>

#include <map>
#include <mutex>
#include <string>
#include <tuple>
#include <unordered_map>

#define LOG_TAG "WebViewAndroid"

// Android backend: android.webkit.WebView as a sibling view overlaid on the
// SurfaceView in the host Activity, following the "native-view host overlay"
// pattern. The heavy lifting (WebView construction, clients, layout) lives in
// the Kotlin `com.arkui3.core.WebViewBridge` shell object; this translation
// unit only seeds the JVM, binds the native up-calls (RegisterNatives), and
// dispatches the webview::* contract to WebViewBridge's @JvmStatic methods.
//
// The Android WebView is main-thread-only, so every operation is marshalled to
// the main looper by WebViewBridge; synchronous queries (canGoBack/Forward,
// create/destroy) block the calling thread with a bounded wait. State (title/
// url/progress/loading/eval result/script messages) is pushed eagerly from the
// WebViewClient/WebChromeClient callbacks through the registered up-calls and
// stored under WebViewState::m — tick() is therefore a no-op here.

namespace webview {
namespace {

// Per-instance platform handle stored in WebViewState::platform. The global
// ref to the Kotlin WebViewHost doubles as the "created" sentinel; the shell
// object keeps its own strong reference in its holders map, so the WebView
// outlives this struct.
struct AndroidPlatform {
    JavaVM* vm = nullptr;    // the process VM, passed in via create(environment)
};

constexpr const char* kBridge = "com/arkui3/core/WebViewBridge";

// ---- JNI bridge state (per-.so, mirrors graphics/android/bridges.cc) ----

std::mutex g_cacheMutex;
std::unordered_map<std::string, jclass> g_classes;
std::map<std::tuple<jclass, bool, std::string, std::string>, jmethodID> g_methods;

// ---- string helpers ----

std::string jstrToStd(JNIEnv* env, jstring js) {
    if (!js) return "";
    const char* utf = env->GetStringUTFChars(js, nullptr);
    if (!utf) return "";
    std::string out(utf);
    env->ReleaseStringUTFChars(js, utf);
    return out;
}

jstring stdToJstr(JNIEnv* env, const std::string& s) {
    return env->NewStringUTF(s.c_str());
}

// ---- VM / env ----

// The JavaVM* comes in through create(environment, appContext) — the framework
// hands it over via ForeignContext. We keep it per-instance (AndroidPlatform),
// never as a file-scope global, and thread it to the helpers that need a JNIEnv.
JNIEnv* getEnv(JavaVM* vm) {
    if (!vm) return nullptr;
    JNIEnv* env = nullptr;
    jint rc = vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6);
    if (rc == JNI_OK) return env;
    if (rc == JNI_EDETACHED) {
        if (vm->AttachCurrentThread(&env, nullptr) == JNI_OK) return env;
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "getEnv: AttachCurrentThread failed");
    } else {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "getEnv: GetEnv returned %d", rc);
    }
    return nullptr;
}

JavaVM* vmOf(WebViewState* s) {
    if (!s || !s->platform) return nullptr;
    return static_cast<AndroidPlatform*>(s->platform)->vm;
}

// Resolve the app ClassLoader without an Activity reference: the boot-class
// ActivityThread.currentActivityThread().getApplication().getClassLoader() can
// see the app's dex classes, so WebViewBridge (an app class) is reachable from
// any attached native thread.
jobject appClassLoader(JNIEnv* env) {
    jclass atClass = env->FindClass("android/app/ActivityThread");
    if (env->ExceptionCheck()) { env->ExceptionClear(); return nullptr; }
    if (!atClass) return nullptr;

    jmethodID current = env->GetStaticMethodID(atClass, "currentActivityThread",
                                               "()Landroid/app/ActivityThread;");
    if (env->ExceptionCheck()) { env->ExceptionClear(); return nullptr; }
    jobject at = env->CallStaticObjectMethod(atClass, current);
    if (env->ExceptionCheck()) { env->ExceptionClear(); return nullptr; }
    env->DeleteLocalRef(atClass);
    if (!at) return nullptr;

    jmethodID getApp = env->GetMethodID(env->GetObjectClass(at), "getApplication",
                                        "()Landroid/app/Application;");
    if (env->ExceptionCheck()) { env->ExceptionClear(); return nullptr; }
    jobject app = env->CallObjectMethod(at, getApp);
    if (env->ExceptionCheck()) { env->ExceptionClear(); return nullptr; }
    env->DeleteLocalRef(at);
    if (!app) return nullptr;

    jmethodID getCl = env->GetMethodID(env->GetObjectClass(app), "getClassLoader",
                                       "()Ljava/lang/ClassLoader;");
    if (env->ExceptionCheck()) { env->ExceptionClear(); return nullptr; }
    jobject cl = env->CallObjectMethod(app, getCl);
    if (env->ExceptionCheck()) { env->ExceptionClear(); return nullptr; }
    env->DeleteLocalRef(app);
    return cl;
}

// FindClass resolves against the calling thread's classloader. A thread
// attached via AttachCurrentThread has no Java frames, so FindClass sees the
// boot classloader only; app classes fall back to Class.forName through the
// app loader (see simple-jni.h / the DeviceAndroid module for the same fix).
jclass findClass(JavaVM* vm, const char* className) {
    std::lock_guard<std::mutex> lock(g_cacheMutex);
    auto it = g_classes.find(className);
    if (it != g_classes.end()) return it->second;

    JNIEnv* env = getEnv(vm);
    if (!env) return nullptr;

    jclass local = env->FindClass(className);
    if (env->ExceptionCheck()) env->ExceptionClear();
    if (!local) {
        jobject loader = appClassLoader(env);
        if (loader) {
            jclass classClass = env->FindClass("java/lang/Class");
            if (env->ExceptionCheck()) env->ExceptionClear();
            if (classClass) {
                jmethodID forName = env->GetStaticMethodID(
                    classClass, "forName",
                    "(Ljava/lang/String;ZLjava/lang/ClassLoader;)Ljava/lang/Class;");
                if (env->ExceptionCheck()) env->ExceptionClear();
                if (forName) {
                    std::string dotted(className);
                    for (char& c : dotted) {
                        if (c == '/') c = '.';
                    }
                    jstring name = env->NewStringUTF(dotted.c_str());
                    local = reinterpret_cast<jclass>(env->CallStaticObjectMethod(
                        classClass, forName, name, JNI_FALSE, loader));
                    env->DeleteLocalRef(name);
                    if (env->ExceptionCheck()) { env->ExceptionClear(); local = nullptr; }
                }
                env->DeleteLocalRef(classClass);
            }
            env->DeleteLocalRef(loader);
        }
    }
    if (!local) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "findClass: %s not found", className);
        return nullptr;
    }
    jclass global = reinterpret_cast<jclass>(env->NewGlobalRef(local));
    env->DeleteLocalRef(local);
    g_classes[className] = global;
    return global;
}

jmethodID getMethodID(JavaVM* vm, jclass clazz, const char* name, const char* sig, bool isStatic) {
    std::lock_guard<std::mutex> lock(g_cacheMutex);
    auto key = std::make_tuple(clazz, isStatic, name, sig);
    auto it = g_methods.find(key);
    if (it != g_methods.end()) return it->second;
    JNIEnv* env = getEnv(vm);
    if (!env) return nullptr;
    jmethodID mid = isStatic ? env->GetStaticMethodID(clazz, name, sig)
                             : env->GetMethodID(clazz, name, sig);
    if (env->ExceptionCheck()) env->ExceptionClear();
    g_methods[key] = mid;
    return mid;
}

// ---- Native up-calls (bound into WebViewBridge via RegisterNatives) ----
// These run on the Android main thread (the Looper thread). They only touch
// WebViewState under its mutex and bail out once the state is destroyed. The
// destroy() path detaches the WebView clients on the main thread before the
// state is freed, so no up-call is in flight by the time delete runs.

void nativeOnPageStarted(JNIEnv* env, jobject, jlong handle, jstring url) {
    auto* s = reinterpret_cast<WebViewState*>(handle);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->m);
    if (s->destroyed) return;
    s->url = jstrToStd(env, url);
    s->loading = true;
    s->progress = 0;
}

void nativeOnPageFinished(JNIEnv* env, jobject, jlong handle, jstring url) {
    auto* s = reinterpret_cast<WebViewState*>(handle);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->m);
    if (s->destroyed) return;
    s->url = jstrToStd(env, url);
    s->loading = false;
    s->progress = 100;
}

void nativeOnProgressChanged(JNIEnv*, jobject, jlong handle, jint progress) {
    auto* s = reinterpret_cast<WebViewState*>(handle);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->m);
    if (s->destroyed) return;
    s->progress = static_cast<int>(progress);
}

void nativeOnTitleChanged(JNIEnv* env, jobject, jlong handle, jstring title) {
    auto* s = reinterpret_cast<WebViewState*>(handle);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->m);
    if (s->destroyed) return;
    s->title = jstrToStd(env, title);
}

void nativeOnEvalResult(JNIEnv* env, jobject, jlong handle, jstring result) {
    auto* s = reinterpret_cast<WebViewState*>(handle);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->m);
    if (s->destroyed) return;
    s->lastEval = jstrToStd(env, result);
}

void nativeOnScriptMessage(JNIEnv* env, jobject, jlong handle, jstring name, jstring body) {
    auto* s = reinterpret_cast<WebViewState*>(handle);
    if (!s) return;
    std::string msg = jstrToStd(env, name);
    msg.push_back('\0');
    msg += jstrToStd(env, body);
    std::lock_guard<std::mutex> lock(s->m);
    if (s->destroyed) return;
    s->scriptMessages.push_back(std::move(msg));
}

bool bindBridge(JavaVM* vm) {
    static bool bound = false;
    static bool attempted = false;
    if (bound) return true;
    if (attempted) return false;
    attempted = true;

    JNIEnv* env = getEnv(vm);
    if (!env) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "bindBridge: no JNIEnv");
        return false;
    }
    jclass clazz = findClass(vm, kBridge);
    if (!clazz) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "bindBridge: WebViewBridge not found");
        return false;
    }
    JNINativeMethod methods[] = {
        {const_cast<char*>("nativeOnPageStarted"),
         const_cast<char*>("(JLjava/lang/String;)V"),
         reinterpret_cast<void*>(&nativeOnPageStarted)},
        {const_cast<char*>("nativeOnPageFinished"),
         const_cast<char*>("(JLjava/lang/String;)V"),
         reinterpret_cast<void*>(&nativeOnPageFinished)},
        {const_cast<char*>("nativeOnProgressChanged"),
         const_cast<char*>("(JI)V"),
         reinterpret_cast<void*>(&nativeOnProgressChanged)},
        {const_cast<char*>("nativeOnTitleChanged"),
         const_cast<char*>("(JLjava/lang/String;)V"),
         reinterpret_cast<void*>(&nativeOnTitleChanged)},
        {const_cast<char*>("nativeOnEvalResult"),
         const_cast<char*>("(JLjava/lang/String;)V"),
         reinterpret_cast<void*>(&nativeOnEvalResult)},
        {const_cast<char*>("nativeOnScriptMessage"),
         const_cast<char*>("(JLjava/lang/String;Ljava/lang/String;)V"),
         reinterpret_cast<void*>(&nativeOnScriptMessage)},
    };
    if (env->RegisterNatives(clazz, methods, 6) != JNI_OK) {
        if (env->ExceptionCheck()) env->ExceptionClear();
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "bindBridge: RegisterNatives failed");
        return false;
    }
    bound = true;
    return true;
}

jlong handleOf(WebViewState* s) {
    return reinterpret_cast<jlong>(s);
}

// ---- typed WebViewBridge static-call helpers ----

void callVoidNoArg(const char* name, WebViewState* s) {
    JavaVM* vm = vmOf(s);
    JNIEnv* env = getEnv(vm);
    if (!env) return;
    jclass clazz = findClass(vm, kBridge);
    if (!clazz) return;
    jmethodID mid = getMethodID(vm, clazz, name, "(J)V", true);
    if (!mid) return;
    env->CallStaticVoidMethod(clazz, mid, handleOf(s));
    if (env->ExceptionCheck()) env->ExceptionClear();
}

void callVoidString(const char* name, WebViewState* s, const std::string& a) {
    JavaVM* vm = vmOf(s);
    JNIEnv* env = getEnv(vm);
    if (!env) return;
    jclass clazz = findClass(vm, kBridge);
    if (!clazz) return;
    jmethodID mid = getMethodID(vm, clazz, name, "(JLjava/lang/String;)V", true);
    if (!mid) return;
    jstring ja = stdToJstr(env, a);
    env->CallStaticVoidMethod(clazz, mid, handleOf(s), ja);
    if (env->ExceptionCheck()) env->ExceptionClear();
    env->DeleteLocalRef(ja);
}

void callVoidTwoStrings(const char* name, WebViewState* s, const std::string& a, const std::string& b) {
    JavaVM* vm = vmOf(s);
    JNIEnv* env = getEnv(vm);
    if (!env) return;
    jclass clazz = findClass(vm, kBridge);
    if (!clazz) return;
    jmethodID mid = getMethodID(vm, clazz, name, "(JLjava/lang/String;Ljava/lang/String;)V", true);
    if (!mid) return;
    jstring ja = stdToJstr(env, a);
    jstring jb = stdToJstr(env, b);
    env->CallStaticVoidMethod(clazz, mid, handleOf(s), ja, jb);
    if (env->ExceptionCheck()) env->ExceptionClear();
    env->DeleteLocalRef(ja);
    env->DeleteLocalRef(jb);
}

bool callBool(const char* name, WebViewState* s) {
    JavaVM* vm = vmOf(s);
    JNIEnv* env = getEnv(vm);
    if (!env) return false;
    jclass clazz = findClass(vm, kBridge);
    if (!clazz) return false;
    jmethodID mid = getMethodID(vm, clazz, name, "(J)Z", true);
    if (!mid) return false;
    jboolean r = env->CallStaticBooleanMethod(clazz, mid, handleOf(s));
    if (env->ExceptionCheck()) env->ExceptionClear();
    return r == JNI_TRUE;
}

} // namespace

// ---- lifecycle ----

WebViewState* create(const std::string& url, const std::string& html, const std::string& baseUrl,
                     bool jsEnabled, const std::string& userAgent, int width, int height,
                     void* environment, void* appContext) {
    (void)appContext;
    JavaVM* vm = reinterpret_cast<JavaVM*>(environment);
    if (!vm) return nullptr;
    if (!bindBridge(vm)) return nullptr;

    JNIEnv* env = getEnv(vm);
    if (!env) return nullptr;

    auto* s = new WebViewState();
    s->w = width > 0 ? width : 800;
    s->h = height > 0 ? height : 600;
    s->x = 0;
    s->y = 0;
    s->url = url;

    jclass clazz = findClass(vm, kBridge);
    if (!clazz) { delete s; return nullptr; }
    jmethodID createMid = getMethodID(
        vm, clazz, "createWebView",
        "(JIIIILjava/lang/String;Ljava/lang/String;Ljava/lang/String;ZLjava/lang/String;)"
        "Lcom/arkui3/core/WebViewHost;",
        true);
    if (!createMid) { delete s; return nullptr; }

    jstring jurl = env->NewStringUTF(url.c_str());
    jstring jhtml = env->NewStringUTF(html.c_str());
    jstring jbase = env->NewStringUTF(baseUrl.c_str());
    jstring jua = env->NewStringUTF(userAgent.c_str());

    // Fire-and-forget: createWebView posts the WebView construction to the main
    // looper and returns immediately; the Kotlin holders map owns the host, so
    // we never take a global ref to it here.
    env->CallStaticObjectMethod(
        clazz, createMid, handleOf(s),
        static_cast<jint>(s->x), static_cast<jint>(s->y),
        static_cast<jint>(s->w), static_cast<jint>(s->h),
        jurl, jhtml, jbase,
        static_cast<jboolean>(jsEnabled ? JNI_TRUE : JNI_FALSE), jua);

    env->DeleteLocalRef(jurl);
    env->DeleteLocalRef(jhtml);
    env->DeleteLocalRef(jbase);
    env->DeleteLocalRef(jua);
    if (env->ExceptionCheck()) env->ExceptionClear();

    auto* platform = new AndroidPlatform();
    platform->vm = vm;
    s->platform = platform;
    return s;
}

void destroy(WebViewState* s) {
    if (!s) return;
    {
        std::lock_guard<std::mutex> lock(s->m);
        if (s->destroyed) return;
        s->destroyed = true;
    }

    // Block until the main thread has detached the WebView clients and removed
    // the view. After this returns no up-call can originate from this webview,
    // so the caller can safely free `s`.
    JavaVM* vm = vmOf(s);
    JNIEnv* env = getEnv(vm);
    if (env) {
        jclass clazz = findClass(vm, kBridge);
        if (clazz) {
            jmethodID mid = getMethodID(vm, clazz, "destroyWebView", "(J)V", true);
            if (mid) {
                env->CallStaticVoidMethod(clazz, mid, handleOf(s));
                if (env->ExceptionCheck()) env->ExceptionClear();
            }
        }
    }

    auto* platform = static_cast<AndroidPlatform*>(s->platform);
    if (platform) {
        delete platform;
        s->platform = nullptr;
    }
}

// ---- navigation ----

void loadUrl(WebViewState* s, const std::string& url) {
    if (s) callVoidString("loadUrl", s, url);
}

void loadHtml(WebViewState* s, const std::string& html, const std::string& baseUrl) {
    if (s) callVoidTwoStrings("loadHtml", s, html, baseUrl);
}

void goBack(WebViewState* s) {
    if (s) callVoidNoArg("goBack", s);
}

void goForward(WebViewState* s) {
    if (s) callVoidNoArg("goForward", s);
}

void reload(WebViewState* s) {
    if (s) callVoidNoArg("reload", s);
}

void stopLoading(WebViewState* s) {
    if (s) callVoidNoArg("stopLoading", s);
}

bool canGoBack(WebViewState* s) {
    return s && callBool("canGoBack", s);
}

bool canGoForward(WebViewState* s) {
    return s && callBool("canGoForward", s);
}

// ---- JavaScript evaluation + script messages ----

void evaluateJavaScript(WebViewState* s, const std::string& script) {
    if (s) callVoidString("evaluateJavaScript", s, script);
}

void registerScriptHandler(WebViewState* s, const std::string& name) {
    if (!s) return;
    {
        std::lock_guard<std::mutex> lock(s->m);
        s->scriptHandler = name;
    }
    // Unlock before the JNI call (never hold s->m across JNI).
    callVoidString("registerScriptHandler", s, name);
}

void unregisterScriptHandler(WebViewState* s, const std::string& name) {
    if (!s) return;
    {
        std::lock_guard<std::mutex> lock(s->m);
        if (s->scriptHandler == name) s->scriptHandler.clear();
    }
    if (s) callVoidString("unregisterScriptHandler", s, name);
}

// ---- compositing ----

int snapshot(WebViewState*, uint8_t*, int) {
    // Mobile overlay path: pixels never flow through the framework.
    return 0;
}

// ---- geometry + input ----

void setBounds(WebViewState* s, int x, int y, int w, int h) {
    if (!s) return;
    {
        std::lock_guard<std::mutex> lock(s->m);
        s->x = x;
        s->y = y;
        s->w = w;
        s->h = h;
    }
    JavaVM* vm = vmOf(s);
    JNIEnv* env = getEnv(vm);
    if (!env) return;
    jclass clazz = findClass(vm, kBridge);
    if (!clazz) return;
    jmethodID mid = getMethodID(vm, clazz, "setBounds", "(JIIII)V", true);
    if (!mid) return;
    env->CallStaticVoidMethod(clazz, mid, handleOf(s),
                              static_cast<jint>(x), static_cast<jint>(y),
                              static_cast<jint>(w), static_cast<jint>(h));
    if (env->ExceptionCheck()) env->ExceptionClear();
}

void forwardPointerEvent(WebViewState*, int, float, float, int, int) {
    // The real WebView receives touch natively (it is a first-class view).
}

void forwardKeyEvent(WebViewState*, int, int, int, int) {
    // See forwardPointerEvent.
}

void forwardTextInput(WebViewState*, const std::string&) {
    // See forwardPointerEvent.
}

void tick(WebViewState*) {
    // State is pushed eagerly from the WebViewClient/WebChromeClient callbacks
    // through the registered up-calls, so there is nothing to pump here.
}

} // namespace webview

#endif // KOALA_ANDROID
