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

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <mutex>

#include <ace/xcomponent/native_interface_xcomponent.h>

#include <deque>
#include <inttypes.h>
#include <string>
#include <variant>

#include "graphics-interop.h"
#include "interop-logging.h"

#ifdef KOALA_USE_ARK_VM_WITH_ETS_DEPRECATED
#include <napi.h>
#endif  // KOALA_USE_ARK_VM_WITH_ETS_DEPRECATED

class Engine {
public:
    enum Kind {
        TAP,
        RELEASE,
        MOVE,
        RESIZE,
        KEY,
        TEXT
    };

    struct ResizeEvent {
        int x;
        int y;
    };

    struct TapEvent {
        int count;
        int x[10];
        int y[10];
        int target;
        int button;
        bool isDown;
    };

    struct MoveEvent {
        int count;
        int x[10];
        int y[10];
        int target;
    };

    struct KeyEvent {
        int key;
        int scancode;
        int mods;
        bool isDown;
    };

    struct TextEvent {
        std::string text;
        int startSelection = -1;
        int endSelection = -1;
        bool isCommit = true;
    };

    using EventData = std::variant<std::monostate,
            ResizeEvent, TapEvent, MoveEvent, KeyEvent, TextEvent>;

    struct Event {
        Kind kind;
        int count;
        EventData data;

        Event(Kind kind) : kind(kind), count(1), data{} {}
        Event(ResizeEvent e) : kind(RESIZE), count(1), data{e} {}
        Event(TapEvent e) : kind(e.isDown ? TAP : RELEASE), count(e.count), data{e} {}
        Event(MoveEvent e) : kind(MOVE), count(e.count), data{e} {}
        Event(KeyEvent e) : kind(KEY), count(1), data{e} {}
        Event(TextEvent e) : kind(TEXT), count(1), data{e} {}
    };

    enum class RuntimeKind {
        JS = 0,
        ETS = 1,
    };

    Engine() : peer(nullptr), width(0), height(0), scale(1.0),
    keyboardBottomInset(0),
    eglWindow(0), eglDisplay(EGL_NO_DISPLAY), eglConfig(EGL_NO_CONFIG_KHR),
    eglSurface(EGL_NO_SURFACE), eglContext(EGL_NO_CONTEXT), window(nullptr) {}

    void initEGLContext(void* window, int w, int h);
    void resizeSurface(int w, int h);

    bool updateSize(int w, int h, bool zeroSizeAccepted = false) {
        if (!zeroSizeAccepted && (w <= 0 || h <= 0)) return false;
        if (width == w && height == h) return false;
        width = w;
        height = h;
        return true;
    }

    void resetEGL() {
        updateSize(0, 0);
        eglWindow = EGL_CAST(EGLNativeWindowType, 0);
        eglDisplay = EGL_NO_DISPLAY;
        eglConfig = EGL_NO_CONFIG_KHR;
        eglSurface = EGL_NO_SURFACE;
        eglContext = EGL_NO_CONTEXT;
    }

    bool makeCurrent(bool attach) const;
    void swapBuffers() const;

    void pushEvent(Event&& event) {
        std::lock_guard<std::mutex> lock(_eventsMutex);
        _pendingEvents.emplace_back(std::move(event));
    }

    bool checkEvents(int timeoutUs);

    RedrawerPeerBase* peer;

    int width;
    int height;
    float scale;

#ifdef KOALA_USE_ARK_VM_WITH_ETS_DEPRECATED
    napi_env napiEnv = nullptr;
#endif  // KOALA_USE_ARK_VM_WITH_ETS_DEPRECATED

    float getContentScale() const {
        return scale;
    }

    void setContentScale(float contentScale) {
        bool needResize = this->scale != contentScale;
        this->scale = contentScale;
        if (needResize) {
            pushEvent(ResizeEvent{getFrameWidth(), getFrameHeight()});
        }
    }

    static KNativePointer getFrame(KNativePointer peerPtr, int width, int height) {
        return peerPtr;
    }

    int32_t getFrameWidth() const {
        return ceil((float)width / getContentScale());
    }

    int32_t getFrameHeight() const {
        return ceil((float)(height - keyboardBottomInset) / getContentScale());
    }

    int32_t getPhysicalWidth() const {
        return width;
    }

    int32_t getPhysicalHeight() const {
        return height;
    }

    void* getWindow() const {
        return window;
    }

    void globalPointer(int32_t &x, int32_t &y);

    // Callbacks from XComponent.
    void onTouchEvent(OH_NativeXComponent_TouchEvent* event);

    // Deliver an ability-level foreground/background transition to the app as
    // a Focus/Unfocus frame event. Bypasses the pending-event queue on
    // purpose: the queue is drained by the render loop, which follows
    // displaySync and stops while the app is backgrounded — exactly when
    // Unfocus has to be delivered. The call arrives on the host main thread,
    // the same thread vsync() uses to enter the VM, so it introduces no new
    // cross-thread VM entry.
    void setFocus(bool focused);

    void setKeyboardBottomInset(int inset) {
        if (keyboardBottomInset == inset) return;
        keyboardBottomInset = inset;
        pushEvent(ResizeEvent{getFrameWidth(), getFrameHeight()});
    }

    int keyboardBottomInset;
    uint32_t clearColor = 0x00000000;

    EGLNativeWindowType eglWindow;
    EGLDisplay eglDisplay = EGL_NO_DISPLAY;
    EGLConfig eglConfig = EGL_NO_CONFIG_KHR;
    EGLSurface eglSurface = EGL_NO_SURFACE;
    EGLContext eglContext = EGL_NO_CONTEXT;

    void* window;

private:
    std::deque<Event> _pendingEvents;
    std::mutex _eventsMutex;
};
