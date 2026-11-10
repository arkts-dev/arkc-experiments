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

#include <array>
#include <cstdlib>
#include <cstring>
#include <string>
#include <sys/stat.h>
#include <dlfcn.h>
#include <ace/xcomponent/native_interface_xcomponent.h>
#include <napi/native_api.h>
#include <arkui/native_node_napi.h>

#include "xlog.h"
#include "arktsxcomponent.h"
#include "arktsx-a11y.h"
#include "PandaVMLoader.h"

#define CALL_OH_FUNC(funcName, ...) \
    do { \
        auto res = funcName(__VA_ARGS__); \
        if (res != OH_NATIVEXCOMPONENT_RESULT_SUCCESS) { \
            XLOGE("call failed: fn=%{public}s, result=%{public}d", #funcName, res); \
            return; \
        } \
    } while (0)

#define DECLARE_CLASS(name) \
    inline const char* clsName = name; \
    inline ani_class cls {};

#define SET_CLASS_NAME(name) \
    clsName = name;

#define DECLARE_STATIC_METHOD(methodName) \
    inline const char* methodName##MethodName = #methodName; \
    inline ani_static_method methodName##Method {};

#define DECLARE_METHOD(methodName) \
    inline const char* methodName##MethodName = #methodName; \
    inline ani_method methodName##Method {};

#define FIND_CLASS() \
    do { \
        auto status = vm->GetEnv(ANI_VERSION_1, &env); \
        if (ANI_OK != status) { \
            XLOGE("unsupported ANI_VERSION_1, status=%{public}d", status); \
            return status; \
        } \
        status = env->FindClass(clsName, &cls); \
        if (ANI_OK != status) { \
            XLOGE("class not found: %{public}s", clsName); \
            return status; \
        } \
    } while (0)

#define FIND_STATIC_METHOD(methodName, methodSig) \
    do { \
        auto status = env->Class_FindStaticMethod(cls, methodName##MethodName, methodSig, &methodName##Method); \
        if (ANI_OK != status) { \
            XLOGE("static method not found: %{public}s::%{public}s (%{public}s), status=%{public}d", clsName, methodName##MethodName, methodSig, status); \
            return status; \
        } \
    } while (0)

#define FIND_METHOD(methodName, methodSig) \
    do { \
        auto status = env->Class_FindMethod(cls, methodName##MethodName, methodSig, &methodName##Method); \
        if (ANI_OK != status) { \
            XLOGE("method not found: %{public}s::%{public}s (%{public}s), status=%{public}d", clsName, methodName##MethodName, methodSig, status); \
            return status; \
        } \
    } while (0)

#define CALL_STATIC_METHOD_VOID_0(methodName) \
    do { \
        auto status = env->Class_CallStaticMethod_Void(cls, methodName##Method); \
        if (ANI_OK != status) { \
            XLOGE("static method call failed: %{public}s::%{public}s, status=%{public}d", clsName, methodName##MethodName, status); \
            return status; \
        } \
    } while (0)

#define CALL_METHOD_REF_0(obj, methodName, result) \
    do { \
        auto status = env->Object_CallMethod_Ref(obj, methodName##Method, result); \
        if (ANI_OK != status) { \
            XLOGE("method call failed: %{public}s::%{public}s, status=%{public}d", clsName, methodName##MethodName, status); \
            return status; \
        } \
    } while (0)

#define CALL_STATIC_METHOD_VOID(methodName, ...) \
    do { \
        auto status = env->Class_CallStaticMethod_Void(cls, methodName##Method, __VA_ARGS__); \
        if (ANI_OK != status) { \
            XLOGE("static method call failed: %{public}s::%{public}s, status=%{public}d", clsName, methodName##MethodName, status); \
            return status; \
        } \
    } while (0)

#define CALL_STATIC_METHOD_BOOLEAN_0(methodName, result) \
    do { \
        auto status = env->Class_CallStaticMethod_Boolean(cls, methodName##Method, result); \
        if (ANI_OK != status) { \
            XLOGE("static method call failed: %{public}s::%{public}s, status=%{public}d", clsName, methodName##MethodName, status); \
            return status; \
        } \
    } while (0)

namespace AppEntryClass {
    DECLARE_CLASS("");
    DECLARE_STATIC_METHOD(start);
    DECLARE_STATIC_METHOD(enter);
    DECLARE_STATIC_METHOD(stop);

    ani_status bind(ani_vm *vm, const char* className) {
        ani_env *env;

        XLOGI("AppEntryClass=%{public}s", className);

        SET_CLASS_NAME(className);
        FIND_CLASS();
        FIND_STATIC_METHOD(start, "llC{std.core.String}:");
        FIND_STATIC_METHOD(enter, ":z");
        FIND_STATIC_METHOD(stop, ":");

        return ANI_OK;
    }

    ani_status start(ani_env *env, ani_long width, ani_long height, ani_string userData) {
        CALL_STATIC_METHOD_VOID(start, width, height, userData);
        return ANI_OK;
    }

    ani_status enter(ani_env *env) {
        ani_boolean result;
        CALL_STATIC_METHOD_BOOLEAN_0(enter, &result);
        return ANI_OK;
    }

    ani_status stop(ani_env *env) {
        CALL_STATIC_METHOD_VOID_0(stop);
        return ANI_OK;
    }
}

namespace NativeModuleContext {
    ani_env* aniEnv = nullptr;
    napi_ref exportsRef = nullptr;

    bool surfaceReady = false;
    bool startRequested = false;
    std::string pendingAppEntryClass;
    std::string pendingAbcLibs;
    std::string pendingAnLibs;
    std::string pendingAssetsDir;
    std::string pendingUserData;

    std::string napiToString(napi_env env, napi_value val) {
        size_t len = 0;
        napi_get_value_string_utf8(env, val, nullptr, 0, &len);
        std::string str(len + 1, '\0');
        size_t written = 0;
        napi_get_value_string_utf8(env, val, str.data(), len + 1, &written);
        str.resize(written);
        return str;
    }

    void startApplication() {
        // Mirror the Android glue (framework/platforms/android main.cpp):
        // expose the extracted rawfile assets dir to the ArkTS runtime, so
        // ARKUI3_ASSETS_DIR consumers (DataLoader asset:// root, ncnn model
        // dirs) resolve inside the app sandbox instead of the unreachable CWD.
        if (!pendingAssetsDir.empty()) {
            setenv("ARKUI3_ASSETS_DIR", pendingAssetsDir.c_str(), 1);
            XLOGI("assets dir: %{public}s", pendingAssetsDir.c_str());
        }
        if (!pendingUserData.empty()) {
            XLOGI("user data: %{public}d bytes", (int)pendingUserData.size());
        }

        ani_vm* vm;
        if (ANI_OK != LoadVirtualMachine(pendingAbcLibs.c_str(), pendingAnLibs.c_str(), "", "/data/storage/el1/bundle/libs/arm64", &vm)) {
            XLOGE("failed to load Panda VM");
            return;
        }
        XLOGI("loaded Panda VM: %p", vm);

        if (ANI_OK != vm->GetEnv(ANI_VERSION_1, &aniEnv)) {
            XLOGE("failed to get Panda VM env");
            return;
        }

        AppEntryClass::bind(vm, pendingAppEntryClass.c_str());
        ani_string userData = nullptr;
        ani_status userDataStatus = aniEnv->String_NewUTF8(pendingUserData.c_str(), pendingUserData.size(), &userData);
        if (userDataStatus != ANI_OK) {
            XLOGE("String_NewUTF8 for user data failed: %{public}d", (int)userDataStatus);
        }
        AppEntryClass::start(aniEnv, XComponent::engine.getFrameWidth(), XComponent::engine.getFrameHeight(), userData);
    }

    napi_value initialize(napi_env env, napi_callback_info info) {
        size_t argc = 3;
        napi_value args[3];
        napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

        double scale = 0.0;
        napi_get_value_double(env, args[0], &scale);

        int32_t windowId = 0;
        napi_get_value_int32(env, args[2], &windowId);

        // Retrieve OH_NativeXComponent from the module exports (set by framework via libraryname)
        napi_value exports;
        napi_get_reference_value(env, exportsRef, &exports);
        napi_value xcomponentVal;
        napi_get_named_property(env, exports, OH_NATIVE_XCOMPONENT_OBJ, &xcomponentVal);
        napi_unwrap(env, xcomponentVal, reinterpret_cast<void**>(&XComponent::nativeXComponent));

        char id[OH_XCOMPONENT_ID_LEN_MAX];
        uint64_t size = OH_XCOMPONENT_ID_LEN_MAX;
        auto resId = OH_NativeXComponent_GetXComponentId(XComponent::nativeXComponent, id, &size);
        if (resId != OH_NATIVEXCOMPONENT_RESULT_SUCCESS) {
            XLOGE("call failed: fn=OH_NativeXComponent_GetXComponentId, result=%{public}d", resId);
            return nullptr;
        }
        XLOGI("id=%{public}s, windowId=%{public}d", id, windowId);

        // Use setContentScale instead of direct assignment: it pushes a ResizeEvent
        // with corrected dimensions. Without this, the ResizeEvent from OnSurfaceCreated
        // (which fired before scale was set, using default scale=1.0) would give the
        // Panda VM dimensions 3x too large.
        XComponent::engine.setContentScale(static_cast<float>(scale));

        auto resCb = OH_NativeXComponent_RegisterCallback(XComponent::nativeXComponent, &XComponent::nativeXComponentCallback);
        if (resCb != OH_NATIVEXCOMPONENT_RESULT_SUCCESS) {
            XLOGE("call failed: fn=OH_NativeXComponent_RegisterCallback, result=%{public}d", resCb);
            return nullptr;
        }

        ArkUI_ContextHandle handle = nullptr;
        int32_t ret = OH_ArkUI_GetContextFromNapiValue(env, args[1], &handle);
        if (ret == 0 && handle) {
            KeyboardProvider::setUIContext(handle);
        }
        KeyboardProvider::setWindowId(windowId);

        return nullptr;
    }

    napi_value start(napi_env env, napi_callback_info info) {
        size_t argc = 5;
        napi_value args[5];
        napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

        pendingAppEntryClass = napiToString(env, args[0]);
        pendingAbcLibs = napiToString(env, args[1]);
        pendingAnLibs = napiToString(env, args[2]);
        if (argc > 3) pendingAssetsDir = napiToString(env, args[3]);
        if (argc > 4) {
            napi_valuetype type;
            napi_typeof(env, args[4], &type);
            if (type == napi_string) {
                pendingUserData = napiToString(env, args[4]);
            }
        }
        XLOGI("abc libs: %{public}s", pendingAbcLibs.c_str());
        XLOGI("an libs: %{public}s", pendingAnLibs.c_str());

        startRequested = true;
        if (surfaceReady) {
            XLOGI("surface already ready, starting immediately");
            startApplication();
        } else {
            XLOGI("surface not ready, deferring start until OnSurfaceCreated");
        }

        return nullptr;
    }

    napi_value vsync(napi_env env, napi_callback_info info) {
        if (aniEnv) {
            AppEntryClass::enter(aniEnv);
        }
        return nullptr;
    }

    napi_value stop(napi_env env, napi_callback_info info) {
        KeyboardProvider::detach();
        if (aniEnv) {
            AppEntryClass::stop(aniEnv);
        }
        return nullptr;
    }
}

Engine XComponent::engine;
OH_NativeXComponent* XComponent::nativeXComponent;
OH_NativeXComponent_Callback XComponent::nativeXComponentCallback = {
    .OnSurfaceCreated = [](OH_NativeXComponent* component, void* window) {
        XLOGI("OnSurfaceCreated");
        uint64_t width;
        uint64_t height;
        CALL_OH_FUNC(OH_NativeXComponent_GetXComponentSize, component, window, &width, &height);
        XComponent::engine.initEGLContext(window, static_cast<int>(width), static_cast<int>(height));
        LOGI("arktsxcomponent_initEGLContext: %" PRIu64 "x%" PRIu64, width, height);
        NativeModuleContext::surfaceReady = true;
        if (NativeModuleContext::startRequested) {
            XLOGI("OnSurfaceCreated: executing deferred start");
            NativeModuleContext::startApplication();
        }
    },
    .OnSurfaceChanged = [](OH_NativeXComponent* component, void* window) {
        XLOGI("OnSurfaceChanged");
        uint64_t width;
        uint64_t height;
        CALL_OH_FUNC(OH_NativeXComponent_GetXComponentSize, component, window, &width, &height);
        XComponent::engine.resizeSurface(static_cast<int>(width), static_cast<int>(height));
        XLOGI("xcomponent_resizeSurface: %" PRIu64 "x%" PRIu64, width, height);
    },
    .OnSurfaceDestroyed = [](OH_NativeXComponent* component, void* window) {
        XLOGI("OnSurfaceDestroyed");
        KeyboardProvider::detach();
        XComponent::engine.resetEGL();
        NativeModuleContext::surfaceReady = false;
    },
    .DispatchTouchEvent = [](OH_NativeXComponent* component, void* window) {
        OH_NativeXComponent_TouchEvent event;
        CALL_OH_FUNC(OH_NativeXComponent_GetTouchEvent, component, window, &event);
        XLOGI("DispatchTouchEvent type=%{public}d x=%{public}f y=%{public}f points=%{public}u",
              event.type, event.x, event.y, event.numPoints);
        XComponent::engine.onTouchEvent(&event);
    }
};

EXTERN_C_START
static napi_value A11yInit(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    // Get instanceId string argument
    char instanceId[128] = {};
    if (argc > 0) {
        napi_get_value_string_utf8(env, args[0], instanceId, sizeof(instanceId), nullptr);
    } else {
        strncpy(instanceId, "arkui3-main", sizeof(instanceId) - 1);
    }

    int32_t ret = a11y_register_provider(XComponent::nativeXComponent, instanceId);
    if (ret != ARKUI_ACCESSIBILITY_NATIVE_RESULT_SUCCESSFUL) {
        XLOGI("A11yInit: registration failed, ret=%{public}d", ret);
    }

    napi_value result;
    napi_get_boolean(env, ret == ARKUI_ACCESSIBILITY_NATIVE_RESULT_SUCCESSFUL, &result);
    return result;
}

static napi_value A11ySendTreeUpdatedEvent(napi_env env, napi_callback_info info) {
    a11y_send_tree_updated_event();
    return nullptr;
}

// Forward an ability foreground/background transition to the koala app as a
// Focus/Unfocus frame event (WindowDrawer.onFrameEvent → onFocusGain/onFocusLost).
static napi_value SetFocused(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) {
        XLOGE("setFocused: missing focused argument");
        return nullptr;
    }
    bool focused = false;
    napi_get_value_bool(env, args[0], &focused);
    XComponent::engine.setFocus(focused);
    return nullptr;
}

// ---- Webview native -> host bridge ----
// The `arktsx.webview` native module (`libWebViewNativeModule.so`) is loaded by
// the Panda VM, not by NAPI, so it has no napi_env of its own. It reaches the
// host `WebviewHostBridge` by dlsym'ing `ohos_webview_send` and calling it; the
// host registers a JS callback here that forwards commands into the host ArkTS.
//
// ohos_webview_send runs inside the Panda VM's render loop, which the ArkUI JS
// runtime entered via the vsync NAPI call. A synchronous napi_call_function from
// there re-enters the JS engine mid-frame, so commands are buffered in a native
// queue instead and drained by the host's own setInterval (a pure ArkUI tick),
// via the drainWebviewCommands NAPI below — the JS call then happens in a normal
// ArkUI context, not re-entrantly.
static std::mutex g_webviewQueueMutex;
static std::deque<std::string> g_webviewCommandQueue;
static napi_ref g_webviewSendRef = nullptr;

static napi_value RegisterWebviewBridge(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value cb;
    napi_get_cb_info(env, info, &argc, &cb, nullptr, nullptr);
    if (argc < 1) return nullptr;
    napi_valuetype t;
    napi_typeof(env, cb, &t);
    if (t != napi_function) return nullptr;
    if (g_webviewSendRef) {
        napi_delete_reference(env, g_webviewSendRef);
        g_webviewSendRef = nullptr;
    }
    napi_create_reference(env, cb, 1, &g_webviewSendRef);
    return nullptr;
}

// Push a command from the native webview module (Panda VM thread) into the
// queue. Commands are '\x1f'-separated: command, arg1, arg2.
extern "C" void ohos_webview_send(const char* command, const char* arg1, const char* arg2) {
    std::string cmd = command != nullptr ? command : "";
    if (arg1 != nullptr) { cmd += '\x1f'; cmd += arg1; }
    if (arg2 != nullptr) { cmd += '\x1f'; cmd += arg2; }
    std::lock_guard<std::mutex> lock(g_webviewQueueMutex);
    g_webviewCommandQueue.push_back(std::move(cmd));
}

// Drain the queued commands and dispatch each to the registered JS callback.
// Called from the host ArkTS (WebviewHost.drainAndDispatch, on its setInterval),
// so the napi_call_function here is a normal ArkUI-context call.
static napi_value DrainWebviewCommands(napi_env env, napi_callback_info info) {
    std::deque<std::string> pending;
    {
        std::lock_guard<std::mutex> lock(g_webviewQueueMutex);
        pending.swap(g_webviewCommandQueue);
    }
    if (pending.empty() || g_webviewSendRef == nullptr) return nullptr;
    napi_value fn;
    if (napi_get_reference_value(env, g_webviewSendRef, &fn) != napi_ok) return nullptr;
    napi_handle_scope scope;
    if (napi_open_handle_scope(env, &scope) != napi_ok) return nullptr;
    for (const auto& cmd : pending) {
        // Split on '\x1f' into up to 3 parts.
        std::string parts[3];
        size_t start = 0;
        for (int i = 0; i < 3; i++) {
            size_t sep = cmd.find('\x1f', start);
            parts[i] = sep == std::string::npos ? cmd.substr(start) : cmd.substr(start, sep - start);
            if (sep == std::string::npos) break;
            start = sep + 1;
        }
        napi_value argv[3];
        napi_create_string_utf8(env, parts[0].c_str(), NAPI_AUTO_LENGTH, &argv[0]);
        napi_create_string_utf8(env, parts[1].c_str(), NAPI_AUTO_LENGTH, &argv[1]);
        napi_create_string_utf8(env, parts[2].c_str(), NAPI_AUTO_LENGTH, &argv[2]);
        napi_value result;
        napi_call_function(env, nullptr, fn, 3, argv, &result);
    }
    napi_close_handle_scope(env, scope);
    return nullptr;
}

// Host -> native state push. The host `Web` callbacks forward the page's live
// state through NativeModuleContext.pushWebviewState; we dlsym the webview
// module's exported ohos_webview_state_update (best-effort — if the module
// isn't loaded RTLD_GLOBAL the lookup returns null and state stays stale).
static napi_value PushWebviewState(napi_env env, napi_callback_info info) {
    size_t argc = 6;
    napi_value args[6];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 6) return nullptr;

    char url[2048] = {0};
    char title[1024] = {0};
    double progress = 0;
    bool loading = false;
    bool canGoBack = false;
    bool canGoForward = false;
    napi_get_value_string_utf8(env, args[0], url, sizeof(url), nullptr);
    napi_get_value_string_utf8(env, args[1], title, sizeof(title), nullptr);
    napi_get_value_double(env, args[2], &progress);
    napi_get_value_bool(env, args[3], &loading);
    napi_get_value_bool(env, args[4], &canGoBack);
    napi_get_value_bool(env, args[5], &canGoForward);

    using UpdateFn = void (*)(const char*, const char*, int, int, int, int);
    // libWebViewNativeModule.so is loaded RTLD_LOCAL by the Panda VM, so its
    // symbols are not in the default scope; resolve from an explicit handle
    // once and cache (this runs on every page progress/load callback).
    static UpdateFn update = nullptr;
    static bool resolved = false;
    if (!resolved) {
        resolved = true;
        void* lib = dlopen("libWebViewNativeModule.so", RTLD_NOW | RTLD_GLOBAL);
        if (lib != nullptr) {
            update = reinterpret_cast<UpdateFn>(dlsym(lib, "ohos_webview_state_update"));
        }
    }
    if (update) {
        update(url, title, static_cast<int>(progress),
               loading ? 1 : 0, canGoBack ? 1 : 0, canGoForward ? 1 : 0);
    }
    return nullptr;
}

static napi_value InitModule(napi_env env, napi_value exports) {
    napi_create_reference(env, exports, 1, &NativeModuleContext::exportsRef);

    napi_value xcomponentVal;
    if (napi_get_named_property(env, exports, OH_NATIVE_XCOMPONENT_OBJ, &xcomponentVal) == napi_ok) {
        napi_unwrap(env, xcomponentVal, reinterpret_cast<void**>(&XComponent::nativeXComponent));
        if (XComponent::nativeXComponent) {
            XLOGI("InitModule: registering callback early, nativeXComponent=%{public}p", XComponent::nativeXComponent);
            OH_NativeXComponent_RegisterCallback(XComponent::nativeXComponent, &XComponent::nativeXComponentCallback);
        } else {
            XLOGI("InitModule: OH_NATIVE_XCOMPONENT_OBJ not yet available");
        }
    }

    napi_property_descriptor desc[] = {
        {"initialize", nullptr, NativeModuleContext::initialize, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"start", nullptr, NativeModuleContext::start, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"vsync", nullptr, NativeModuleContext::vsync, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"stop", nullptr, NativeModuleContext::stop, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"a11yInit", nullptr, A11yInit, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"a11ySendTreeUpdatedEvent", nullptr, A11ySendTreeUpdatedEvent, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setFocused", nullptr, SetFocused, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"registerWebviewBridge", nullptr, RegisterWebviewBridge, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"drainWebviewCommands", nullptr, DrainWebviewCommands, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"pushWebviewState", nullptr, PushWebviewState, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END

static napi_module arktsxcomponent_module = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = InitModule,
    .nm_modname = "arktsxcomponent",
    .nm_priv = ((void*)0),
    .reserved = { 0 },
};

extern "C" __attribute__((constructor)) void RegisterModule(void) {
    XLOGI("RegisterModule constructor");
    napi_module_register(&arktsxcomponent_module);
}
