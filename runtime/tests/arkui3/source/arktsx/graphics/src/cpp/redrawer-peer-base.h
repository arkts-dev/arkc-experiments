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

#pragma once

#include <string>
#include <cassert>

#include "koala-types.h"
#include "GraphicsCursor.h"
#include "common-interop.h"
#include "interop-logging.h"
#include "SerializerBase.h"

// Safer callback invocation: calls the ANI callback method, but if the managed
// side throws an exception (e.g. accessing @memo state outside scope), we log
// the error and clear it instead of crashing the process. The calling pattern
// mirrors CALLBACK_CALL_VOID but with a non-fatal error path.
#define CALLBACK_CALL_VOID(venv, id, length, args)                                               \
    do {                                                                                         \
        ani_class clazz = nullptr;                                                               \
        ani_static_method method = nullptr;                                                      \
        getKoalaANICallbackDispatcher(&clazz, &method);                                          \
        ani_env* env = reinterpret_cast<ani_env*>((venv));                                       \
        ani_int result = 0;                                                                      \
        long long args_casted = reinterpret_cast<long long>((args));                             \
        ani_status status = env->Class_CallStaticMethod_Int(clazz, method, &result,              \
            (id), args_casted, (length));                                                        \
        if (status != ANI_OK) {                                                                  \
            ani_boolean hasError = false;                                                        \
            env->ExistUnhandledError(&hasError);                                                 \
            if (hasError) {                                                                      \
                env->DescribeError();                                                            \
            }                                                                                    \
        }                                                                                        \
    } while (0)

[[ noreturn ]] void TODO(const char*);
void SKOALA_ASSERT(bool, const char*);

static inline KInt rawBits(KFloat f) {
    union { KFloat f; KInt i; } u;
    u.f = f;
    return u.i;
}

static inline KFloat fromBits(KInt i) {
    union { KFloat f; KInt i; } u;
    u.i = i;
    return u.f;
}

// Callback support
typedef void (*GraphicsDisposeCallback)(KNativePointer);
typedef void (*GraphicsCallVoidCallback)(KNativePointer);
typedef KBoolean (*GraphicsCallBooleanCallback)(KNativePointer);
typedef KInt (*GraphicsCallIntCallback)(KNativePointer);
typedef KNativePointer (*GraphicsCallNativePointerCallback)(KNativePointer);

void disposeCallback(KNativePointer cb);
void callVoidCallback(KNativePointer cb);
KBoolean callBooleanCallback(KNativePointer cb);
KInt callIntCallback(KNativePointer cb);
KNativePointer callNativePointerCallback(KNativePointer cb);

void initCallbacks(GraphicsCallBooleanCallback callBoolean, GraphicsCallIntCallback callInt,
    GraphicsCallNativePointerCallback callNativePointer, GraphicsCallVoidCallback callVoid,
    GraphicsDisposeCallback dispose);

template <typename T, T(*Apply)(KNativePointer)>
class KCallback {
public:
    using return_type = T;
    explicit KCallback(KNativePointer data) : data(data) {}
    virtual ~KCallback() { if (data) disposeCallback(data); }
    KCallback(const KCallback&) = delete;
    KCallback& operator=(const KCallback&) = delete;
    KCallback(KCallback&& other) noexcept { std::swap(data, other.data); }
    KCallback& operator=(KCallback&& other) noexcept { std::swap(data, other.data); return *this; }
    T operator()() const { return Apply(data); }
private:
    KNativePointer data;
};

typedef KCallback<KBoolean, callBooleanCallback> KBooleanCallback;
typedef KCallback<void, callVoidCallback> KVoidCallback;
typedef KCallback<KInt, callIntCallback> KIntCallback;
typedef KCallback<KNativePointer, callNativePointerCallback> KNativePointerCallback;

#define KOALA_CURRENT_VERSION 13

enum FrameFlags {
    FrameFlag_NoResize = 1 << 0,
    FrameFlag_NoDecorations = 1 << 1,
    FrameFlag_AlwaysOnTop = 1 << 2,
    FrameFlag_NoVisible = 1 << 3,
    FrameFlag_NoFocused = 1 << 4,
    FrameFlag_Transparent = 1 << 5,
    FrameFlag_Headless = 1 << 6,
};

enum FrameEventType {
    Restore = 0, Deinit = 1, Close = 2, Focus = 4, Unfocus = 8,
    // Host-reported system memory pressure. The host (OHOS ability, Android
    // activity, iOS app delegate) cannot call into the app's ArkTS runtime
    // directly, so it would report through the same peer event channel the window
    // state uses; ArkTS reacts by trimming caches (see framework MemoryPressure).
    // Nothing sends these yet — each host still needs its one-line sender, and
    // until then only the desktop RSS watchdog reaches MemoryPressure.
    LowMemory = 16, CriticalMemory = 32,
    Maximize = 64, Minimize = 128, Fullscreen = 256,
};

enum CallbackType {
    Init = 0,
    Click = 1,
    Scroll = 2,
    Resize = 3,
    Frame = 4,
    Key = 5,
    TextInput = 6,
    Move = 7,
    MoveFrame = 8,
    Drop = 9
};

struct WindowDragState {
    bool isActive = false;
    double dragStartX = 0, dragStartY = 0;
    int windowStartX = 0, windowStartY = 0;
    void* previousCursor = nullptr;
};

struct RedrawerPeerBase {
    void* engine;
    static thread_local InteropVMContext vmContext;
    int version;
    void* userData;
    std::string title;
    std::string appId;

    int initerCb = 0, clickCb = 0, scrollCb = 0, resizeCb = 0;
    int frameCb = 0, keyCb = 0, textInputCb = 0, moveCb = 0;
    int moveFrameCb = 0, dropCb = 0;

    WindowDragState dragState;
    void* currentCursor = nullptr;

    void (*closeFrame)(void* engine, void* context);
    bool (*makeCurrent)(void* engine, void* context);
    void (*swapBuffers)(void* engine, void* context);
    bool (*checkEvents)(RedrawerPeerBase* peer, void* context, int timeoutUs);
    void (*pokeEvents)(RedrawerPeerBase* peer, void* context);
    float (*getContentScale)(void* engine, void* context);
    KNativePointer (*getFrame)(void* engine, RedrawerPeerBase* peer, int w, int h, int flags, int placement, int x, int y);
    int32_t (*getFrameX)(void* engine, void* context);
    int32_t (*getFrameY)(void* engine, void* context);
    int32_t (*getFrameWidth)(void* engine, void* context);
    int32_t (*getFrameHeight)(void* engine, void* context);
    int32_t (*getPhysicalWidth)(void* engine, void* context);
    int32_t (*getPhysicalHeight)(void* engine, void* context);
    void (*requestHaptic)(void* engine, int32_t p1, int32_t p2);
    int32_t (*getOrientation)(void* engine);
    void (*softKeyboard)(void* engine, bool show);
    void (*setFrameTitle)(void* engine, void* context, const char* title);
    void (*commitInput)(void* engine);
    void (*askPermissions)(void* engine, KStringList perms);
    void (*sendRequest)(void* engine, void* context, KInt type, KInt data1, KInt data2);
    char* (*readFromClipboard)(void* engine, void* context);
    void (*writeToClipboard)(void* engine, void* context, const char*);
    void (*writeClipboardData)(void* engine, void* context, const void* data, int32_t length, const char* mimeType);
    void (*setCursor)(void* engine, void* context, GraphicsCursor cursor);
    void (*setWindowIcon)(void* engine, void* context, void* pixels, int width, int height);
    void* (*getNapiEnv)(void* engine);
    void (*getGlobalPointer)(void* engine, KInt* pointer);
    void (*exitApp)(void* engine, int code);
    bool (*isHeadless)(void* engine);
    void* (*getWindow)(void* engine);

    static void ExitApplicationFunction(void* engine, int code) { exit(0); }

    RedrawerPeerBase() :
        engine(nullptr), version(KOALA_CURRENT_VERSION), userData(nullptr),
        closeFrame(nullptr), makeCurrent(nullptr), swapBuffers(nullptr),
        checkEvents(nullptr), pokeEvents(nullptr), getContentScale(nullptr),
        getFrame(nullptr), getFrameX(nullptr), getFrameY(nullptr),
        getFrameWidth(nullptr), getFrameHeight(nullptr),
        getPhysicalWidth(nullptr), getPhysicalHeight(nullptr),
        requestHaptic(nullptr), getOrientation(nullptr),
        softKeyboard(nullptr), setFrameTitle(nullptr),
        commitInput(nullptr), askPermissions(nullptr), sendRequest(nullptr),
        readFromClipboard(nullptr), writeToClipboard(nullptr),
        writeClipboardData(nullptr), setCursor(nullptr), setWindowIcon(nullptr),
        getNapiEnv(nullptr), getGlobalPointer(nullptr),
        exitApp(ExitApplicationFunction), isHeadless(nullptr), getWindow(nullptr) {}

    virtual ~RedrawerPeerBase() {}

    void setCallbacks(KInt* callbacks) {
        this->initerCb = callbacks[CallbackType::Init];
        this->clickCb = callbacks[CallbackType::Click];
        this->scrollCb = callbacks[CallbackType::Scroll];
        this->resizeCb = callbacks[CallbackType::Resize];
        this->frameCb = callbacks[CallbackType::Frame];
        this->keyCb = callbacks[CallbackType::Key];
        this->textInputCb = callbacks[CallbackType::TextInput];
        this->moveCb = callbacks[CallbackType::Move];
        this->moveFrameCb = callbacks[CallbackType::MoveFrame];
        this->dropCb = callbacks[CallbackType::Drop];
    }

    bool checkEventsWithContext(InteropVMContext ctx, RedrawerPeerBase* peer, void* context, int timeoutUs) {
        vmContext = ctx;
        auto result = peer->checkEvents(peer, context, timeoutUs);
        vmContext = nullptr;
        return result;
    }

    void pokeEventsWithContext(InteropVMContext ctx, RedrawerPeerBase* peer, void* context) {
        peer->pokeEvents(peer, context);
    }

    virtual void callOnInit() {
        SerializerBase argsSerializer(nullptr);
        argsSerializer.writeInt32(0);
        KInteropReturnBuffer callData = argsSerializer.toReturnBuffer();
        if (!vmContext) INTEROP_FATAL("VM context is null");
        CALLBACK_CALL_VOID(vmContext, initerCb, callData.length, callData.data);
        callData.dispose(callData.data, callData.length);
    }

    virtual void callOnFrameEvent(FrameEventType type) {
        // Skip callback if vmContext is not set (e.g., during window creation on Wayland)
        if (!vmContext) return;
        SerializerBase argsSerializer(nullptr);
        argsSerializer.writeInt32((int32_t)type);
        KInteropReturnBuffer callData = argsSerializer.toReturnBuffer();
        CALLBACK_CALL_VOID(vmContext, frameCb, callData.length, callData.data);
        callData.dispose(callData.data, callData.length);
    }

    virtual void callOnDeinit() { assert(false); }

    virtual void callOnTap(int count, int const* xValues, int const* yValues, int tap, int target, int button, int modifiers) {
        SerializerBase argsSerializer(nullptr);
        argsSerializer.writeInt32(count);
        for (int i = 0; i < count; i++) argsSerializer.writeInt32(xValues[i]);
        for (int i = 0; i < count; i++) argsSerializer.writeInt32(yValues[i]);
        argsSerializer.writeInt32(tap);
        argsSerializer.writeInt32(target);
        argsSerializer.writeInt32(button);
        argsSerializer.writeInt32(modifiers);
        KInteropReturnBuffer callData = argsSerializer.toReturnBuffer();
        if (!vmContext) INTEROP_FATAL("VM context is null");
        CALLBACK_CALL_VOID(vmContext, clickCb, callData.length, callData.data);
        callData.dispose(callData.data, callData.length);
    }

    virtual void callOnMove(int count, int const* xValues, int const* yValues) {
        SerializerBase argsSerializer(nullptr);
        argsSerializer.writeInt32(count);
        for (int i = 0; i < count; i++) argsSerializer.writeInt32(xValues[i]);
        for (int i = 0; i < count; i++) argsSerializer.writeInt32(yValues[i]);
        KInteropReturnBuffer callData = argsSerializer.toReturnBuffer();
        if (!vmContext) INTEROP_FATAL("VM context is null");
        CALLBACK_CALL_VOID(vmContext, moveCb, callData.length, callData.data);
        callData.dispose(callData.data, callData.length);
    }

    virtual void callOnKey(int key, int modifiers, int isPressed) {
        SerializerBase argsSerializer(nullptr);
        argsSerializer.writeInt32(key);
        argsSerializer.writeInt32(modifiers);
        argsSerializer.writeInt32(isPressed);
        KInteropReturnBuffer callData = argsSerializer.toReturnBuffer();
        if (!vmContext) INTEROP_FATAL("VM context is null");
        CALLBACK_CALL_VOID(vmContext, keyCb, callData.length, callData.data);
        callData.dispose(callData.data, callData.length);
    }

    virtual void callOnTextInput(int type, int cursorPosition, std::string characters) {
        SerializerBase argsSerializer(nullptr);
        InteropString text;
        text.chars = characters.c_str();
        text.length = characters.length();
        argsSerializer.writeString(text);
        KInteropReturnBuffer callData = argsSerializer.toReturnBuffer();
        if (!vmContext) INTEROP_FATAL("VM context is null");
        CALLBACK_CALL_VOID(vmContext, textInputCb, callData.length, callData.data);
        callData.dispose(callData.data, callData.length);
    }

    virtual void callOnScroll(int xpos, int ypos, int xoffset, int yoffset) {
        SerializerBase argsSerializer(nullptr);
        argsSerializer.writeInt32(xpos);
        argsSerializer.writeInt32(ypos);
        argsSerializer.writeInt32(xoffset);
        argsSerializer.writeInt32(yoffset);
        KInteropReturnBuffer callData = argsSerializer.toReturnBuffer();
        if (!vmContext) INTEROP_FATAL("VM context is null");
        CALLBACK_CALL_VOID(vmContext, scrollCb, callData.length, callData.data);
        callData.dispose(callData.data, callData.length);
    }

    virtual void callOnResize(int width, int height, float scale = 1.0f) {
        // Skip callback if vmContext is not set (e.g., during window creation on Wayland)
        if (!vmContext) return;
        SerializerBase argsSerializer(nullptr);
        argsSerializer.writeInt32(width);
        argsSerializer.writeInt32(height);
        argsSerializer.writeFloat32(scale);
        KInteropReturnBuffer callData = argsSerializer.toReturnBuffer();
        CALLBACK_CALL_VOID(vmContext, resizeCb, callData.length, callData.data);
        callData.dispose(callData.data, callData.length);
    }

    virtual void callOnDrop(int count, const char** paths, int x, int y) {
        if (!dropCb) return;
        SerializerBase argsSerializer(nullptr);
        argsSerializer.writeInt32(count);
        for (int i = 0; i < count; i++) {
            InteropString path;
            path.chars = paths[i];
            path.length = strlen(paths[i]);
            argsSerializer.writeString(path);
        }
        argsSerializer.writeInt32(x);
        argsSerializer.writeInt32(y);
        KInteropReturnBuffer callData = argsSerializer.toReturnBuffer();
        if (!vmContext) INTEROP_FATAL("VM context is null");
        CALLBACK_CALL_VOID(vmContext, dropCb, callData.length, callData.data);
        callData.dispose(callData.data, callData.length);
    }

    virtual void callOnFrameMove(int x, int y) {
        SerializerBase argsSerializer(nullptr);
        argsSerializer.writeInt32(x);
        argsSerializer.writeInt32(y);
        KInteropReturnBuffer callData = argsSerializer.toReturnBuffer();
        if (!vmContext) INTEROP_FATAL("No context");
        CALLBACK_CALL_VOID(vmContext, moveFrameCb, callData.length, callData.data);
        callData.dispose(callData.data, callData.length);
    }
};

typedef RedrawerPeerBase* (*peerFactory_t)();
