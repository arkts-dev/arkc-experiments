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

#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <UIKit/UIKit.h>
#import <GrBackendSurface.h>
#import <GrDirectContext.h>
#import <mtl/GrMtlBackendContext.h>
#import <mtl/GrMtlTypes.h>
#import <ganesh/mtl/GrMtlDirectContext.h>
#import <ganesh/mtl/GrMtlBackendSurface.h>

#import "ios/engine.h"
#include "graphics-interop.h"
#include "PandaVMLoader.h"
#include <dispatch/dispatch.h>

sk_sp<GrDirectContext> makeMetalContext(RedrawerPeerBase* peer) {
    GrMtlBackendContext backendContext = {};
    MetalData* metal = reinterpret_cast<MetalData*>(peer->userData);
    backendContext.fDevice.retain((__bridge GrMTLHandle)metal->device);
    backendContext.fQueue.retain((__bridge GrMTLHandle)metal->queue);
    return GrDirectContexts::MakeMetal(backendContext);
}

GrBackendRenderTarget* makeMetalRenderTarget(RedrawerPeerBase* peer, int physicalWidth, int physicalHeight) {
    @autoreleasepool {
        MetalData* metal = reinterpret_cast<MetalData*>(peer->userData);
        GrMtlTextureInfo info;
        id<CAMetalDrawable> currentDrawable = [metal->metalLayer nextDrawable];
        if (!currentDrawable) {
            assert(false);
            return nullptr;
        }
        metal->currentDrawable = currentDrawable;
        info.fTexture.retain((__bridge GrMTLHandle)currentDrawable.texture);
        return new GrBackendRenderTarget(GrBackendRenderTargets::MakeMtl(physicalWidth, physicalHeight, info));
    }
}

// IosEngine method implementations
void Engine::setWindow(UIWindow* window) {
    this->window = window;
}
void Engine::setViewController(UIViewController* vc) {
    this->viewController = vc;
}

void Engine::setMetalData(id<MTLDevice> device, CAMetalLayer* metalLayer, id<MTLCommandQueue> queue) {
    MetalData* data = new MetalData();
    data->device = device;
    data->metalLayer = metalLayer;
    data->queue = queue;
    metalData = data;
}

void* Engine::getFrame(void* peerPtr, int width, int height) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    peer->userData = this->metalData;
    return (__bridge KNativePointer)this->window;
}

int32_t Engine::getFrameWidth() const {
    return ceil((float)window.windowScene.screen.bounds.size.width); 
}

int32_t Engine::getFrameHeight() const {
    return ceil((float)window.windowScene.screen.bounds.size.height);
}

int32_t Engine::getPhysicalWidth() const {
    return window.windowScene.screen.bounds.size.width * scale;
}

int32_t Engine::getPhysicalHeight() const {
    return window.windowScene.screen.bounds.size.height * scale;
}

float Engine::getContentScale() const {
    return scale;
}

void Engine::setContentScale(float contentScale) {
    bool needResize = this->scale != contentScale;
    this->scale = contentScale;
    if (needResize) {
        pendingEvents.emplace_back(ResizeEvent{getFrameWidth(), getFrameHeight()});
    }
}

extern "C" void* objc_autoreleasePoolPush(void);
extern "C" void objc_autoreleasePoolPop(void*);
bool Engine::makeCurrent() {
    if (window) {
        MetalData* metal = metalData;
        if (metal) {
            metal->pool = objc_autoreleasePoolPush();
        }
    }
    return true;
}

void Engine::swapBuffers() {
    void* pool = nullptr;
    @autoreleasepool {
        MetalData* metal = metalData;
        if (metal->currentDrawable) {
            id<MTLCommandBuffer> commandBuffer = [metal->queue commandBuffer];
            commandBuffer.label = @"Present";
            [commandBuffer presentDrawable:metal->currentDrawable];
            [commandBuffer commit];
            [commandBuffer waitUntilCompleted];
            metal->currentDrawable = nil;
        } else {
            NSLog(@"metalSwapBuffers: no current drawable");
        }
        pool = metal->pool;
    }
    if (pool) {
        objc_autoreleasePoolPop(pool);
    }
    return;
}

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

    while (!pendingEvents.empty()) {
        auto e = pendingEvents.front();
        pendingEvents.pop_front();

        //LOGI("Event: %d", (int) e.kind);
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
                        peer->callOnResize(e.x, e.y, this->scale);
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

void Engine::softKeyboard(bool show) {
    if (show) {
        if ([viewController respondsToSelector:@selector(showKeyboard)]) {
            [viewController performSelector:@selector(showKeyboard)];
        } else {
            if ([viewController canBecomeFirstResponder]) {
                [viewController becomeFirstResponder];
            }
        }
    } else {
        if ([viewController respondsToSelector:@selector(hideKeyboard)]) {
            [viewController performSelector:@selector(hideKeyboard)];
        } else {
            if ([viewController isFirstResponder]) {
                [viewController resignFirstResponder];
            }
        }
    }
}

void Engine::lockOrientation(bool locked) {
    UIViewController* vc = viewController;
    if (!vc) return;
    // UIKit orientation APIs must run on the main thread; send_request comes
    // from the ArkTS VM thread.
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([vc respondsToSelector:@selector(lockOrientation:)]) {
            [vc performSelector:@selector(lockOrientation:) withObject:@(locked)];
        }
    });
}

void Engine::pushEvent(Event&& event)
{
    pendingEvents.emplace_back(std::move(event));
}

// Static helper functions for RedrawerPeerBase callbacks
static KNativePointer get_frame(void* enginePtr, RedrawerPeerBase* peerPtr, int width, int height, int flags, int placement, int x, int y) {
    Engine* engine = reinterpret_cast<Engine*>(enginePtr);
    return engine->getFrame((KNativePointer)peerPtr, width, height);
}

static int32_t get_frame_x(void* enginePtr, void* context) {
    // iOS windows are fullscreen, no frame offset
    return 0;
}

static int32_t get_frame_y(void* enginePtr, void* context) {
    // iOS windows are fullscreen, no frame offset
    return 0;
}

static int32_t get_frame_width(void* enginePtr, void* context) {
    Engine* engine = reinterpret_cast<Engine*>(enginePtr);
    return engine->getFrameWidth();
}

static int32_t get_frame_height(void* enginePtr, void* context) {
    Engine* engine = reinterpret_cast<Engine*>(enginePtr);
    return engine->getFrameHeight();
}

static int32_t get_physical_width(void* enginePtr, void* context) {
    Engine* engine = reinterpret_cast<Engine*>(enginePtr);
    return engine->getPhysicalWidth();
}

static int32_t get_physical_height(void* enginePtr, void* context) {
    Engine* engine = reinterpret_cast<Engine*>(enginePtr);
    return engine->getPhysicalHeight();
}

static float get_content_scale(void* enginePtr, void* context) {
    Engine* engine = reinterpret_cast<Engine*>(enginePtr);
    return engine->getContentScale();
}

static bool make_current(void* enginePtr, void* context) {
    Engine* engine = reinterpret_cast<Engine*>(enginePtr);
    return engine->makeCurrent();
}

static void swap_buffers(void* enginePtr, void* context) {
    Engine* engine = reinterpret_cast<Engine*>(enginePtr);
    engine->swapBuffers();
}

static bool check_events(RedrawerPeerBase* peerPtr, void* context, int timeoutUs) {
    Engine* engine = reinterpret_cast<Engine*>(peerPtr->engine);
    return engine->checkEvents();
}

static void soft_keyboard(void* enginePtr, bool show) {
    Engine* engine = reinterpret_cast<Engine*>(enginePtr);
    engine->softKeyboard(show);
}

static void request_haptic(void* enginePtr, int32_t p1, int32_t p2) {
    LOGI("request_haptic not implemented");
    return;
}


static void set_frame_title(void* enginePtr, void* context, const char * title) {
    // iOS windows don't have titles
}

static void commit_input(void* enginePtr) {
    // On iOS, text input is committed automatically via UIKeyInput insertText:
    return;
}

enum {
    FrameRequests_LockOrientation = 8,
};

static void send_request(void* enginePtr, void* context, KInt type, KInt data1, KInt data2) {
    Engine* engine = reinterpret_cast<Engine*>(enginePtr);
    switch (type) {
        case FrameRequests_LockOrientation:
            engine->lockOrientation(data1 != 0);
            break;
        default:
            LOGI("send_request: unhandled type=%d", type);
            break;
    }
}

static void set_cursor(void* enginePtr, void* context, GraphicsCursor cursor) {
    LOGI("send_request not implemented");
}

static void set_clipboard(void* enginePtr, void* context, const char* str) {
    LOGI("set_clipboard not implemented");
}

static void set_clipboard_data(void* enginePtr, void* context, const void* data, int32_t length, const char* mimeType) {
    LOGI("set_clipboard_data not implemented");
}

static void get_global_pointer(void* enginePtr, KInt* pointer) {
    LOGI("get_global_pointer not implemented");
}

static void close_frame(void* enginePtr, void* context) {
    LOGI("close_frame not implemented");
}

static void* get_napi_env(void* enginePtr) {
    LOGI("get_napi_env not implemented");
    return nullptr;
}

static void exit_app(void* enginePtr, int code) {
    LOGI("exit_app was not implemented");
}

static bool is_headless(void* enginePtr) {
    LOGI("is_headless was not implemented");
    return false;
}

// Peer factory
struct RedrawerPeer : public RedrawerPeerBase {
    KVMObjectHandle redrawer;
    RedrawerPeer(InteropVMContext vmContext, KVMObjectHandle redrawer)
        : RedrawerPeerBase(), redrawer(redrawer) {}
};

RedrawerPeerBase* Engine::peerFactory(void* context, void* redrawer, int initer) {
    LOGI("Engine::peerFactory: ctx=%p, redrawer=%p, initer=%d", context,
         redrawer, initer);

    RedrawerPeerBase* peer = new RedrawerPeer(static_cast<InteropVMContext>(context), static_cast<KVMObjectHandle>(redrawer));

    // Use getEngine() which will create Engine if needed
    Engine& engine = getEngine();
    engine.peer = peer;

    peer->initerCb = initer;
    peer->engine = &engine;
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
    peer->requestHaptic = request_haptic;
    peer->softKeyboard = soft_keyboard;
    peer->setFrameTitle = set_frame_title;
    peer->commitInput = commit_input;
    peer->sendRequest = send_request;
    peer->setCursor = set_cursor;
    peer->writeToClipboard = set_clipboard;
    peer->writeClipboardData = set_clipboard_data;
    peer->getGlobalPointer = get_global_pointer;
    peer->closeFrame = close_frame;
    peer->getNapiEnv = get_napi_env;
    peer->exitApp = exit_app;
    peer->isHeadless = is_headless;

    return peer;
}

peerFactory_t getSystemPeerFactory() {
    return (peerFactory_t)&Engine::peerFactory;
}

Engine& getEngine() {
    static Engine theEngine;
    return theEngine;
}