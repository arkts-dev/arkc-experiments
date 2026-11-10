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

#include <atomic>
#include <cmath>
#include <cstring>
#include <deque>
#include <mutex>

struct RedrawerPeerBase;

class Engine {
   public:
    enum Kind {
        INIT,
        DEINIT,
        RESIZE,
        REDRAW,
        FOCUS,
        UNFOCUS,
        PAUSE,
        RESUME,
        TAP,
        MOVE,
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
        Event(TapEvent e) : kind(TAP), count(e.count), data{e} {}
        Event(MoveEvent e) : kind(MOVE), count(e.count), data{e} {}
        Event(KeyEvent e) : kind(KEY), count(1), data{e} {}
        Event(TextEvent e) : kind(TEXT), count(1), data{e} {}
    };

    enum class RuntimeKind {
        JS = 0,
        ETS = 1,
    };

    Engine()
        : peer(nullptr),
          width(0),
          height(0),
          top(0),
          bottom(0),
          scale(1.0),
          eglWindow(0),
          eglDisplay(EGL_NO_DISPLAY),
          eglConfig(EGL_NO_CONFIG_KHR),
          eglSurface(EGL_NO_SURFACE),
          eglContext(EGL_NO_CONTEXT) {}

    void initEGLContext(void* window, int w, int h, int t, int b);
    void resizeSurface(int w, int h);
    void deinit();
    void destroySurface();

    bool updateSize(int w, int h, bool zeroSizeAccepted = false) {
        if (!zeroSizeAccepted && (w <= 0 || h <= 0)) return false;
        width = w;
        height = h;
        return true;
    }

    void updateArea(int top, int bottom) {
        this->top = top;
        this->bottom = bottom;
    }

    void resetEGL() {
        updateSize(0, 0);
        updateArea(0, 0);
        eglWindow = EGL_CAST(EGLNativeWindowType, 0);
        eglDisplay = EGL_NO_DISPLAY;
        eglConfig = EGL_NO_CONFIG_KHR;
        eglSurface = EGL_NO_SURFACE;
        eglContext = EGL_NO_CONTEXT;
    }

    bool makeCurrent(bool attach) const;
    void swapBuffers() const;

    void pushEvent(Event&& event);
    bool checkEvents();

    RedrawerPeerBase* peer;
    std::atomic<bool> paused{false};

    int width;
    int height;
    int top;
    int bottom;
    int keyboardBottomInset = 0;
    float scale;

    float getContentScale() const { return scale; }

    void setContentScale(float contentScale) {
        bool needResize = this->scale != contentScale;
        this->scale = contentScale;
        if (needResize) {
            std::lock_guard<std::mutex> lock(_eventsMutex);
            _pendingEvents.emplace_back(ResizeEvent{getFrameWidth(), getFrameHeight()});
        }
    }

    int32_t getFrameWidth() const { return ceil((float)width / getContentScale()); }
    int32_t getFrameHeight() const { return ceil((float)(height - keyboardBottomInset) / getContentScale()); }
    int32_t getPhysicalWidth() const { return width; }
    int32_t getPhysicalHeight() const { return height; }

    int32_t getFrameY() const { return top; }

    void globalPointer(int32_t& x, int32_t& y);

    static void* getFrame(void* peerPtr, int width, int height) { return peerPtr; }

    static RedrawerPeerBase* peerFactory(void* context, void* redrawer, int initer);

    // Callbacks
    using SoftKeyboardCallback = void(*)(void* androidApp, bool show);
    using OrientationLockCallback = void(*)(void* androidApp, bool locked);

    void setSoftKeyboardCallback(SoftKeyboardCallback callback, void* androidApp) {
        softKeyboardCallback = callback;
        androidAppPtr = androidApp;
    }

    void* getAndroidApp() const { return androidAppPtr; }

    void softKeyboard(bool show) {
        if (softKeyboardCallback && androidAppPtr) {
            softKeyboardCallback(androidAppPtr, show);
        }
    }

    void setOrientationLockCallback(OrientationLockCallback callback, void* androidApp) {
        orientationLockCallback = callback;
        androidAppPtr = androidApp;
    }

    void lockOrientation(bool locked) {
        if (orientationLockCallback && androidAppPtr) {
            orientationLockCallback(androidAppPtr, locked);
        }
    }

    using CommitInputCallback = void(*)(void* androidApp);
    void setCommitInputCallback(CommitInputCallback callback, void* androidApp) {
        commitInputCallback = callback;
        androidAppPtr = androidApp;
    }

    void commitInput() {
        if (commitInputCallback && androidAppPtr) {
            commitInputCallback(androidAppPtr);
        }
    }

    using ReadClipboardCallback = char*(*)(void* androidApp);
    using WriteClipboardCallback = void(*)(void* androidApp, const char* text);

    void setClipboardCallbacks(ReadClipboardCallback readCb, WriteClipboardCallback writeCb) {
        readClipboardCallback = readCb;
        writeClipboardCallback = writeCb;
    }

    char* readClipboard() {
        if (readClipboardCallback && androidAppPtr) {
            return readClipboardCallback(androidAppPtr);
        }
        return nullptr;
    }

    void writeClipboard(const char* text) {
        if (writeClipboardCallback && androidAppPtr) {
            writeClipboardCallback(androidAppPtr, text);
        }
    }

    using ExitAppCallback = void(*)(void* androidApp, int code);
    void setExitAppCallback(ExitAppCallback callback, void* androidApp) {
        exitAppCallback = callback;
        androidAppPtr = androidApp;
    }

    void exitApp(int code) {
        if (exitAppCallback && androidAppPtr) {
            exitAppCallback(androidAppPtr, code);
        }
    }

    using AccessibilityEventCallback = void(*)(void* androidApp, int eventType);
    void setAccessibilityEventCallback(AccessibilityEventCallback callback, void* androidApp) {
        a11yEventCallback = callback;
        androidAppPtr = androidApp;
    }

    void sendAccessibilityEvent(int eventType) {
        if (a11yEventCallback && androidAppPtr) {
            a11yEventCallback(androidAppPtr, eventType);
        }
    }

   private:
    SoftKeyboardCallback softKeyboardCallback = nullptr;
    OrientationLockCallback orientationLockCallback = nullptr;
    CommitInputCallback commitInputCallback = nullptr;
    ReadClipboardCallback readClipboardCallback = nullptr;
    WriteClipboardCallback writeClipboardCallback = nullptr;
    ExitAppCallback exitAppCallback = nullptr;
    AccessibilityEventCallback a11yEventCallback = nullptr;
    void* androidAppPtr = nullptr;
    std::deque<Event> _pendingEvents;
    std::mutex _eventsMutex;
    int pointer[2] = {0, 0};

    EGLNativeWindowType eglWindow;
    EGLDisplay eglDisplay = EGL_NO_DISPLAY;
    EGLConfig eglConfig = EGL_NO_CONFIG_KHR;
    EGLSurface eglSurface = EGL_NO_SURFACE;
    EGLContext eglContext = EGL_NO_CONTEXT;
};

inline void Engine::pushEvent(Event&& event)
{
    std::lock_guard<std::mutex> lock(_eventsMutex);
    _pendingEvents.emplace_back(std::move(event));
}

Engine& getEngine();
