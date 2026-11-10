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

#include "android/engine.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <EGL/eglplatform.h>
#include <GLES3/gl3.h>

#ifdef USE_ANDROID_GRAPHICS
#include "android-interop.h"
#else
#include "graphics-interop.h"
#endif
#include "PandaVMLoader.h"

Engine& getEngine() {
    static Engine theEngine;
    return theEngine;
}

enum FrameRequests {
    FrameRequests_Focus = 1,
    FrameRequests_Move = 2,
    FrameRequests_Align = 3,
    FrameRequests_Resize = 4,
    FrameRequests_Mode = 5,
    FrameRequests_Visible = 6,
    FrameRequests_InteractiveMove = 7,
    FrameRequests_LockOrientation = 8,
};

void Engine::initEGLContext(void* window, int w, int h, int top, int bottom) {
#ifndef USE_ANDROID_GRAPHICS
    updateArea(top, bottom);
#endif
    if (!updateSize(w, h) || w == 0 || h == 0) return;
    LOGI("Engine::initEGLContext: window = %p, w = %d, h = %d", window, w, h);
    this->width = w;
    this->height = h;
    this->eglWindow = reinterpret_cast<EGLNativeWindowType>(window);

    // If we already have a display and context, just recreate the surface.
    // This preserves all GL state (shaders, textures, buffers) across screen off/on.
    if (eglDisplay != EGL_NO_DISPLAY && eglContext != EGL_NO_CONTEXT) {
        LOGI("Engine::initEGLContext: recreating surface with preserved context");
        EGLint winAttrsSRGB[] = {EGL_GL_COLORSPACE_KHR, EGL_GL_COLORSPACE_SRGB_KHR,
                                 EGL_NONE};
        EGLint winAttrsNone[] = {EGL_NONE};
        if (this->eglWindow) {
            this->eglSurface = eglCreateWindowSurface(
                this->eglDisplay, this->eglConfig, this->eglWindow, winAttrsSRGB);
            if (this->eglSurface == EGL_NO_SURFACE) {
                LOGI("Engine::initEGLContext: sRGB surface failed, trying without color space");
                this->eglSurface = eglCreateWindowSurface(
                    this->eglDisplay, this->eglConfig, this->eglWindow, winAttrsNone);
            }
        }
        if (this->eglSurface != nullptr &&
            this->eglSurface != EGL_NO_SURFACE &&
            eglMakeCurrent(this->eglDisplay, this->eglSurface, this->eglSurface,
                           this->eglContext)) {
            LOGI("Engine::initEGLContext: surface recreated, GL state preserved");
            _pendingEvents.emplace_back(ResizeEvent{getFrameWidth(), getFrameHeight()});
            return;
        }
        LOGE("Engine::initEGLContext: surface recreation failed (error %d), full reinit",
             eglGetError());
        // Context may be lost — clean up and fall through to full init
        if (eglSurface != EGL_NO_SURFACE) eglDestroySurface(eglDisplay, eglSurface);
        eglDestroyContext(eglDisplay, eglContext);
        eglTerminate(eglDisplay);
        eglDisplay = EGL_NO_DISPLAY;
        eglContext = EGL_NO_CONTEXT;
        eglSurface = EGL_NO_SURFACE;
    }

    // Full EGL initialization (first time or after context loss)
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

    EGLint attribList[] = {EGL_SURFACE_TYPE,
                           EGL_WINDOW_BIT,
                           EGL_RED_SIZE, 8,
                           EGL_GREEN_SIZE, 8,
                           EGL_BLUE_SIZE, 8,
                           EGL_ALPHA_SIZE, 8,
                           EGL_RENDERABLE_TYPE,
                           EGL_OPENGL_ES3_BIT,
                           EGL_CONFORMANT,
                           EGL_OPENGL_ES3_BIT,
                           EGL_NONE};

    const EGLint maxConfigs = 1;
    EGLint numConfigs;
    if (!eglChooseConfig(this->eglDisplay, attribList, &this->eglConfig,
                         maxConfigs, &numConfigs)) {
        LOGE("Engine::initEGLContext: unable to choose configs");
        return;
    }
    // TODO: rethink, looks like explicitly setting sRGB color space
    // via {GL_GL_COLORSPACE_KHR, EGL_GL_COLORSPACE_SRGB_KHR, EGL_NONE} may cause
    // washy rendering on some android devices
    EGLint winAttrsSRGB[] = {EGL_NONE};
    EGLint winAttrsNone[] = {EGL_NONE};
    if (this->eglWindow) {
        this->eglSurface = eglCreateWindowSurface(
            this->eglDisplay, this->eglConfig, this->eglWindow, winAttrsSRGB);
        if (this->eglSurface == EGL_NO_SURFACE) {
            LOGI("Engine::initEGLContext: sRGB surface failed, trying without color space");
            this->eglSurface = eglCreateWindowSurface(
                this->eglDisplay, this->eglConfig, this->eglWindow, winAttrsNone);
        }
        if (this->eglSurface == EGL_NO_SURFACE) {
            LOGE("Engine::initEGLContext: unable to create surface (error %d)", eglGetError());
            return;
        }
    }

    EGLint verList[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
    this->eglContext = eglCreateContext(this->eglDisplay, this->eglConfig,
                                        EGL_NO_CONTEXT, verList);

    if (!eglMakeCurrent(this->eglDisplay, this->eglSurface, this->eglSurface,
                        this->eglContext)) {
        LOGE("### Engine::initEGLContext: error = %d", eglGetError());
        auto opengl_info = {GL_VENDOR, GL_RENDERER, GL_VERSION, GL_EXTENSIONS};
        for (auto name : opengl_info) {
            auto info = glGetString(name);
            LOGI("OpenGL Info: %s", info);
        }
    }
    // TS side must see logical size.
    _pendingEvents.emplace_back(ResizeEvent{getFrameWidth(), getFrameHeight()});
}

void Engine::deinit() {
    if (eglDisplay != EGL_NO_DISPLAY) {
        eglMakeCurrent(eglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (eglContext != EGL_NO_CONTEXT) {
            eglDestroyContext(eglDisplay, eglContext);
        }
        if (eglSurface != EGL_NO_SURFACE) {
            eglDestroySurface(eglDisplay, eglSurface);
        }
        eglTerminate(eglDisplay);
    }
    eglDisplay = EGL_NO_DISPLAY;
    eglContext = EGL_NO_CONTEXT;
    eglSurface = EGL_NO_SURFACE;
}

void Engine::destroySurface() {
    if (eglDisplay != EGL_NO_DISPLAY) {
        eglMakeCurrent(eglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (eglSurface != EGL_NO_SURFACE) {
            eglDestroySurface(eglDisplay, eglSurface);
        }
    }
    eglSurface = EGL_NO_SURFACE;
}

void Engine::resizeSurface(int w, int h) {
    if (!updateSize(w, h) || w == 0 || h == 0) return;
    this->width = w;
    this->height = h;
    _pendingEvents.emplace_back(ResizeEvent{getFrameWidth(), getFrameHeight()});
}

bool Engine::makeCurrent(bool attach) const {
    if (attach) {
        if (eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext) ==
            EGL_FALSE) {
            return false;
        }
    } else {
        eglMakeCurrent(eglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE,
                       EGL_NO_CONTEXT);
    }
    return true;
}

void Engine::swapBuffers() const {
    if (eglDisplay && eglSurface != EGL_NO_SURFACE) {
        eglSwapBuffers(eglDisplay, eglSurface);
    }
}

void Engine::globalPointer(int32_t& x, int32_t& y) {
    x = 0;
    y = 0;
}

template <class T>
static auto CastPeer(RedrawerPeerBase* peer);

template <Engine::RuntimeKind kind>
static RedrawerPeerBase* CreatePeer(void* info, void* platformApi, void* redrawer);

template<typename... Ts>
struct Overloads :  Ts... {
    using Ts::operator()...;
};

template<typename... Ts>
Overloads(Ts...) -> Overloads<Ts...>;

bool Engine::checkEvents() {
    if (!peer) {
        return true;
    }

    std::deque<Event> events;
    {
        std::lock_guard<std::mutex> lock(_eventsMutex);
        events.swap(_pendingEvents);
    }

    if (!events.empty()) {
        LOGI("checkEvents: %zu event(s)", events.size());
    }

    while (!events.empty()) {
        auto e = events.front();
        events.pop_front();

        LOGI("Event: %d", (int) e.kind);
        switch (e.kind) {
            case Kind::INIT:
                peer->callOnInit();
                break;
            case Kind::DEINIT:
                peer->callOnDeinit();
                break;
            case Kind::FOCUS:
                peer->callOnFrameEvent(FrameEventType::Focus);
                break;
            case Kind::UNFOCUS:
                peer->callOnFrameEvent(FrameEventType::Unfocus);
                break;
            case Kind::PAUSE:
                paused = true;
                break;
            case Kind::RESUME:
                paused = false;
                break;
            case Kind::REDRAW:
                //peer->callRequestRedraw();
                break;
            case Kind::RESIZE:
            case Kind::TAP:
            case Kind::MOVE:
            case Kind::KEY:
            case Kind::TEXT:
            default: {
                auto const fn = Overloads {
                    [this, count = e.count](TapEvent const& e) {
                        peer->callOnTap(e.count, e.x, e.y, e.isDown, e.target, e.button, 0);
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

                    // XXX: more safe approach but produces a scary template error.
                    //[this](std::monostate const&) {  }
                };
                std::visit(fn, e.data);
            } break;
        }
    }

    return true;
}

static bool make_current(void* enginePtr, void* context) {
    auto engine = (Engine*)enginePtr;
    return engine->makeCurrent(context != nullptr);
}

static void swap_buffers(void* enginePtr, void* context) {
    auto engine = (Engine*)enginePtr;
    engine->swapBuffers();
}

static float get_content_scale(void* enginePtr, void* window) {
    auto engine = (Engine*)enginePtr;
    return engine->getContentScale();
}

static KNativePointer get_frame(void* enginePtr, RedrawerPeerBase* peerPtr, int width,
                                int height, int flags, int placement, int x,
                                int y) {
    auto engine = reinterpret_cast<Engine*>(enginePtr);
    return engine->getFrame(peerPtr, width, height);
}

static int32_t get_frame_width(void* enginePtr, void* window) {
    auto engine = (Engine*)enginePtr;
    return engine->getFrameWidth();
}

static int32_t get_frame_height(void* enginePtr, void* window) {
    auto engine = (Engine*)enginePtr;
    return engine->getFrameHeight();
}

static int32_t get_physical_width(void* enginePtr, void* window) {
    auto engine = (Engine*)enginePtr;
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
    auto engine = (Engine*)peer->engine;
    return engine->checkEvents();
}

static void poke_events(RedrawerPeerBase* peer, void* context) {
    // No-op for Android
}

static void stub_requestHaptic(void* engine, int32_t p1, int32_t p2) {
    LOGI("STUB: %s", __FUNCTION__);
}

static int32_t stub_getOrientation(void* engine) {
    LOGI("STUB: %s", __FUNCTION__);
    return 1;
}

static void soft_keyboard(void* enginePtr, bool show) {
    auto* engine = reinterpret_cast<Engine*>(enginePtr);
    engine->softKeyboard(show);
}

static void commit_input(void* enginePtr) {
    auto* engine = reinterpret_cast<Engine*>(enginePtr);
    engine->commitInput();
}

static int32_t stub_getFrameX(void* engine, void* context) {
    LOGI("STUB: %s", __FUNCTION__);
    return 0;
}

static int32_t stub_getFrameY(void* enginePtr, void* context) {
    auto engine = (Engine*)enginePtr;
    return engine->getFrameY();
}

static void stub_setFrameTitle(void* engine, void* context, const char* title) {
    LOGI("STUB: %s", __FUNCTION__);
}

static void stub_askPermissions(void* engine, KStringList perms) {
    LOGI("STUB: %s", __FUNCTION__);
}

static void impl_sendRequest(void* enginePtr, void* context, KInt type, KInt data1,
                      KInt data2) {
    auto* engine = reinterpret_cast<Engine*>(enginePtr);
    switch (type) {
        case FrameRequests_LockOrientation:
            engine->lockOrientation(data1 != 0);
            break;
        default:
            LOGI("STUB: sendRequest type=%d", type);
            break;
    }
}

static char* impl_readFromClipboard(void* enginePtr, void* context) {
    auto* engine = reinterpret_cast<Engine*>(enginePtr);
    return engine->readClipboard();
}

static void impl_writeToClipboard(void* enginePtr, void* context, const char* text) {
    auto* engine = reinterpret_cast<Engine*>(enginePtr);
    engine->writeClipboard(text);
}

static void stub_writeClipboardData(void* engine, void* context, const void* data, int32_t length, const char* mimeType) {
    LOGI("STUB: %s", __FUNCTION__);
}

static void stub_setCursor(void* engine, void* context, GraphicsCursor cursor) {
    LOGI("STUB: %s", __FUNCTION__);
}

static void* stub_getNapiEnv(void* engine) {
    LOGI("STUB: %s", __FUNCTION__);
    return {};
}

static void exit_app(void* enginePtr, int code) {
    auto* engine = reinterpret_cast<Engine*>(enginePtr);
    engine->exitApp(code);
}

static void close_frame(void* engine, void* context) {
    LOGI("STUB: %s", __FUNCTION__);
}

struct RedrawerPeer : public RedrawerPeerBase {
    KVMObjectHandle redrawer;
    RedrawerPeer(InteropVMContext vmContext, KVMObjectHandle redrawer)
        : RedrawerPeerBase(), redrawer(redrawer) {}
};

RedrawerPeerBase* Engine::peerFactory(void* context, void* redrawer, int initer) {
    LOGI("Engine::peerFactory: ctx=%p, redrawer=%p, initer=%d", context,
         redrawer, initer);

    RedrawerPeerBase* peer = new RedrawerPeer(static_cast<InteropVMContext>(context), static_cast<KVMObjectHandle>(redrawer));
    getEngine().peer = peer;

    peer->initerCb = initer;
    peer->engine = &getEngine();
    peer->makeCurrent = ::make_current;
    peer->swapBuffers = ::swap_buffers;
    peer->getContentScale = ::get_content_scale;
    peer->getFrame = ::get_frame;
    peer->getFrameWidth = ::get_frame_width;
    peer->getFrameHeight = ::get_frame_height;
    peer->getPhysicalWidth = ::get_physical_width;
    peer->getPhysicalHeight = ::get_physical_height;
    peer->getGlobalPointer = ::get_global_pointer;
    peer->requestHaptic = stub_requestHaptic;
    peer->getOrientation = stub_getOrientation;
    peer->softKeyboard = ::soft_keyboard;
    peer->commitInput = ::commit_input;

    peer->getFrameX = stub_getFrameX;
    peer->getFrameY = stub_getFrameY;
    peer->checkEvents = check_events;
    peer->pokeEvents = poke_events;
    peer->setFrameTitle = stub_setFrameTitle;
    peer->sendRequest = impl_sendRequest;
    peer->setCursor = stub_setCursor;
    peer->readFromClipboard = impl_readFromClipboard;
    peer->writeToClipboard = impl_writeToClipboard;
    peer->closeFrame = close_frame;
    peer->exitApp = exit_app;
    peer->writeClipboardData = stub_writeClipboardData;

    return peer;
}

KNativePointer impl_getEngine() {
    LOGI("getEngine");
    return &getEngine();
}
KOALA_INTEROP_0(getEngine, KNativePointer)

KNativePointer impl_getPeerFactory() {
    LOGI("getPeerFactory");
    return reinterpret_cast<KNativePointer>(&Engine::peerFactory);
}
KOALA_INTEROP_0(getPeerFactory, KNativePointer)

void impl_setContentScale(KFloat scale) {
    LOGI("setContentScale: %.2f", scale);
}
KOALA_INTEROP_V1(setContentScale, KFloat)

peerFactory_t getSystemPeerFactory() {
    LOGI("getSystemPeerFactory");
    return (peerFactory_t)&Engine::peerFactory;
}

void impl_Graphics_A11ySendEvent(KInt eventType) {
    LOGI("impl_Graphics_A11ySendEvent: eventType=%d (0x%x)", (int)eventType, (int)eventType);
    getEngine().sendAccessibilityEvent(eventType);
}
KOALA_INTEROP_DIRECT_V1(Graphics_A11ySendEvent, KInt)

