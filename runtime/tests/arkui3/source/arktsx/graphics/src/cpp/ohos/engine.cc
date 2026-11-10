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

#include "engine.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <EGL/eglplatform.h>
#include <GLES3/gl3.h>

#include "interop-logging.h"
#include "arktsxcomponent.h"

template<typename... Ts>
struct Overloads : Ts... {
    using Ts::operator()...;
};

template<typename... Ts>
Overloads(Ts...) -> Overloads<Ts...>;

void Engine::initEGLContext(void* window, int w, int h) {
    if (!updateSize(w, h) || w == 0 || h == 0) return;
    LOGI("Engine::initEGLContext: window = %p, w = %d, h = %d", window, w, h);
    this->width = w;
    this->height = h;
    this->eglWindow = reinterpret_cast<EGLNativeWindowType>(window);
    this->window = window;

#ifndef USE_ROSEN
    EGLint majorVersion = 0;
    EGLint minorVersion = 0;
    this->eglDisplay = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    if (this->eglDisplay == EGL_NO_DISPLAY) {
        LOGE("Engine::initEGLContext: unable to get EGL display");
        return;
    }
    if (!eglInitialize(this->eglDisplay, &majorVersion, &minorVersion)) {
        LOGE("Engine::initEGLContext: unable to get initialize EGL display");
        return;
    }
    LOGI("EGL version %d.%d", majorVersion, minorVersion);

    EGLint attribList[] = {
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_RED_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_BLUE_SIZE, 8,
        EGL_ALPHA_SIZE, 8,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
        EGL_NONE
    };

    const EGLint maxConfigs = 1;
    EGLint numConfigs;
    if (!eglChooseConfig(this->eglDisplay, attribList, &this->eglConfig, maxConfigs, &numConfigs)) {
        LOGE("Engine::initEGLContext: unable to choose configs");
        return;
    }

    EGLint verList[] = {
        EGL_CONTEXT_CLIENT_VERSION, 2,
        EGL_NONE
    };
    this->eglContext = eglCreateContext(this->eglDisplay, this->eglConfig, EGL_NO_CONTEXT, verList);

    EGLint winAttrs[] = { EGL_NONE };
    if (this->eglWindow) {
        this->eglSurface = eglCreateWindowSurface(this->eglDisplay, this->eglConfig, this->eglWindow, winAttrs);
        if (this->eglSurface == nullptr) {
            LOGE("Engine::initEGLContext: unable to create surface");
            return;
        }
    }

    if (!eglMakeCurrent(this->eglDisplay, this->eglSurface, this->eglSurface, this->eglContext)) {
        LOGE("Engine::initEGLContext: error = %d", eglGetError());
        auto opengl_info = { GL_VENDOR, GL_RENDERER, GL_VERSION, GL_EXTENSIONS };
        for (auto name : opengl_info) {
            auto info = glGetString(name);
            LOGI("OpenGL Info: %s", info);
        }
    }
#endif
    pushEvent(ResizeEvent{getFrameWidth(), getFrameHeight()});
}

void Engine::resizeSurface(int w, int h) {
    if (!updateSize(w, h) || w == 0 || h == 0) return;
    this->width = w;
    this->height = h;
    pushEvent(ResizeEvent{getFrameWidth(), getFrameHeight()});
}

bool Engine::makeCurrent(bool attach) const {
#ifndef USE_ROSEN
    if (attach) {
        if (eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext) == EGL_FALSE) {
            return false;
        }
    } else {
        eglMakeCurrent(eglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    }
#endif
    return true;
}

void Engine::swapBuffers() const {
#ifndef USE_ROSEN
    if (eglDisplay && eglSurface != EGL_NO_SURFACE) {
        eglSwapBuffers(eglDisplay, eglSurface);
    }
#endif
}

void Engine::globalPointer(int32_t &x, int32_t &y) {
    x = 0;
    y = 0;
}

bool Engine::checkEvents(int timeoutUs) {
    if (!peer) {
        return true;
    }

    std::deque<Event> events;
    {
        std::lock_guard<std::mutex> lock(_eventsMutex);
        events.swap(_pendingEvents);
    }

    while (!events.empty()) {
        auto e = events.front();
        events.pop_front();

        switch (e.kind) {
            case TAP:
            case RELEASE:
            case MOVE:
            case RESIZE:
            case KEY:
            case TEXT:
            default: {
                auto const fn = Overloads {
                    [this, count = e.count](TapEvent const& e) {
                        peer->callOnTap(e.count, e.x, e.y, e.isDown ? 1 : 0, e.target, e.button, 0);
                    },
                    [this, count = e.count](MoveEvent const& e) {
                        peer->callOnMove(e.count, e.x, e.y);
                    },
                    [this](ResizeEvent const& e) {
                        peer->callOnResize(e.x, e.y, scale);
                    },
                    [this](KeyEvent const& e) {
                        peer->callOnKey(e.key, e.mods, e.isDown);
                    },
                    [this](TextEvent const& e) {
                        peer->callOnTextInput(e.isCommit, e.startSelection, e.text);
                    },
                    [this](auto const& e) {
                        LOGE("Unhandled event!");
                    }
                };
                std::visit(fn, e.data);
            } break;
        }
    }

    return true;
}

void Engine::setFocus(bool focused) {
    if (peer) {
        peer->callOnFrameEvent(focused ? FrameEventType::Focus : FrameEventType::Unfocus);
    }
}

void Engine::onTouchEvent(OH_NativeXComponent_TouchEvent* event) {
    float contentScale = getContentScale();

    int count = event->numPoints > 10 ? 10 : event->numPoints;

    if (event->type == OH_NATIVEXCOMPONENT_MOVE) {
        MoveEvent me{};
        me.count = count;
        me.target = 0;
        if (event->numPoints == 1) {
            me.x[0] = (int)(event->x / contentScale);
            me.y[0] = (int)(event->y / contentScale);
        } else {
            for (int i = 0; i < count; i++) {
                me.x[i] = (int)(event->touchPoints[i].x / contentScale);
                me.y[i] = (int)(event->touchPoints[i].y / contentScale);
            }
        }
        pushEvent(std::move(me));
        return;
    }

    TapEvent te{};
    te.count = count;
    te.target = 0;
    te.button = 1;
    te.isDown = (event->type == OH_NATIVEXCOMPONENT_DOWN);
    if (event->numPoints == 1) {
        te.x[0] = (int)(event->x / contentScale);
        te.y[0] = (int)(event->y / contentScale);
    } else {
        for (int i = 0; i < count; i++) {
            te.x[i] = (int)(event->touchPoints[i].x / contentScale);
            te.y[i] = (int)(event->touchPoints[i].y / contentScale);
        }
    }
    pushEvent(std::move(te));
}

static bool make_current(void* enginePtr, void* context) {
    auto engine = (Engine*)enginePtr;
    return engine->makeCurrent(context != nullptr);
}

static void swap_buffers(void* enginePtr, void* context) {
    auto engine = (Engine *)enginePtr;
    engine->swapBuffers();
}

static float get_content_scale(void* enginePtr, void* window) {
    auto engine = (Engine *)enginePtr;
    return engine->getContentScale();
}

static KNativePointer get_frame(void* enginePtr, RedrawerPeerBase* peerPtr, int width, int height, int flags, int placement, int x, int y) {
    auto engine = reinterpret_cast<Engine*>(enginePtr);
    return engine->getFrame(peerPtr, width, height);
}

static int32_t get_frame_width(void* enginePtr, void* window) {
    auto engine = (Engine *)enginePtr;
    return engine->getFrameWidth();
}

static int32_t get_frame_height(void* enginePtr, void* window) {
    auto engine = (Engine*)enginePtr;
    return engine->getFrameHeight();
}

static int32_t get_physical_width(void* enginePtr, void* window) {
    auto engine = (Engine *)enginePtr;
    return engine->getPhysicalWidth();
}

static int32_t get_physical_height(void* enginePtr, void* window) {
    auto engine = (Engine*)enginePtr;
    return engine->getPhysicalHeight();
}

static void get_global_pointer(void* enginePtr, KInt* pointer) {
    auto engine = (Engine*)enginePtr;
    return engine->globalPointer(pointer[0], pointer[1]);
}
static bool check_events(RedrawerPeerBase* peer, void* context, int timeoutUs) {
    Engine* engine = reinterpret_cast<Engine*>(peer->engine);
    return engine->checkEvents(timeoutUs);
}

static void poke_events(RedrawerPeerBase* peer, void* context) {
    // No-op for OHOS
}

static int get_frame_x(void* enginePtr, void* context) {
    return 0;
}
static int get_frame_y(void* enginePtr, void* context) {
    return 0;
}
static void request_haptic(void* enginePtr, int p1, int p2) {}

static void soft_keyboard(void* enginePtr, bool show) {
    KeyboardProvider::setKeyboardVisible(show);
}
static void set_frame_title(void* enginePtr, void* context, const char *title) {}
static void commit_input(void* enginePtr) {}
static void send_request(void* enginePtr, void* context, KInt type, KInt data1, KInt data2) {}

static void set_cursor(void* enginePtr, void* context, GraphicsCursor cursor) {}
static char* get_clipboard(void* enginePtr, void* context) { return PasteboardProvider::read(); }
static void set_clipboard(void* enginePtr, void* context, const char* str) { PasteboardProvider::write(str); }
static void set_clipboard_data(void* enginePtr, void* context, const void* data, int32_t length, const char* mimeType) {}
static int32_t get_orientation(void* engine) { return 0; }
static void close_frame(void* enginePtr, void* context) {}
static void* get_window(void* enginePtr) {
    auto engine = (Engine*)enginePtr;
    return engine->getWindow();
}

RedrawerPeerBase* peerFactory() {
    LOGE("Engine::peerFactory");

    RedrawerPeerBase* peer = new RedrawerPeerBase();

    XComponent::engine.peer = peer;
    peer->initerCb = 0;
    peer->engine = &XComponent::engine;
    peer->getFrame = get_frame;
    peer->getFrameX = get_frame_x;
    peer->getFrameY = get_frame_y;
    peer->getFrameWidth = get_frame_width;
    peer->getFrameHeight = get_frame_height;
    peer->getPhysicalWidth = get_physical_width;
    peer->getPhysicalHeight = get_physical_height;
    peer->getContentScale = get_content_scale;
    peer->makeCurrent = make_current;
    peer->swapBuffers = swap_buffers;
    peer->checkEvents = check_events;
    peer->pokeEvents = poke_events;
    peer->requestHaptic = request_haptic;
    peer->softKeyboard = soft_keyboard;
    peer->setFrameTitle = set_frame_title;
    peer->commitInput = commit_input;
    peer->sendRequest = send_request;
    peer->setCursor = set_cursor;
    peer->closeFrame = close_frame;
    peer->getGlobalPointer = get_global_pointer;
    peer->readFromClipboard = get_clipboard;
    peer->writeToClipboard = set_clipboard;
    peer->writeClipboardData = set_clipboard_data;
    peer->getOrientation = get_orientation;
    peer->getWindow = get_window;
    return peer;
}

KNativePointer impl_getEngine() {
    LOGI("getEngine");
    return &XComponent::engine;
}
KOALA_INTEROP_0(getEngine, KNativePointer)

peerFactory_t getSystemPeerFactory() {
    return peerFactory;
}

void impl_setContentScale(KFloat scale) {
    LOGI("setContentScale: %.2f", scale);
    XComponent::engine.setContentScale(static_cast<float>(scale));
}
KOALA_INTEROP_V1(setContentScale, KFloat)
