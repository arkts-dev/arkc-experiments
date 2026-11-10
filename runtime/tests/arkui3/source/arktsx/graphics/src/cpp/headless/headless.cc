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

#include <stdio.h>
#include <unistd.h>

#include "graphics-interop.h"
#include "GraphicsCursor.h"

// Headless window for software rendering (no display)
struct HeadlessWindow {
    int width;
    int height;
    float scale;
    int x;
    int y;

    HeadlessWindow(int w, int h, float s) : width(w), height(h), scale(s), x(0), y(0) {}
};

// Headless engine for software rendering (no display)
struct HeadlessEngine {
    // Default window dimensions for new windows
    int defaultWidth;
    int defaultHeight;
    float defaultScale;

    HeadlessEngine() : defaultWidth(800), defaultHeight(600), defaultScale(1.0f) {}

    // Methods matching RedrawerPeerBase interface
    KNativePointer getFrame(KNativePointer peerPtr, int width, int height, int flags, int placement, int x, int y) {
        // Headless mode - create a window instance
        if (width <= 0) width = defaultWidth;
        if (height <= 0) height = defaultHeight;
        HeadlessWindow* window = new HeadlessWindow(width, height, defaultScale);
        printf("[Headless] Created window %p (width=%d, height=%d)\n", window, width, height);
        return reinterpret_cast<KNativePointer>(window);
    }

    KInt getFrameX(KNativePointer window) {
        auto w = reinterpret_cast<HeadlessWindow*>(window);
        return w ? w->x : 0;
    }
    KInt getFrameY(KNativePointer window) {
        auto w = reinterpret_cast<HeadlessWindow*>(window);
        return w ? w->y : 0;
    }
    KInt getFrameWidth(KNativePointer window) {
        auto w = reinterpret_cast<HeadlessWindow*>(window);
        return w ? w->width : defaultWidth;
    }
    KInt getFrameHeight(KNativePointer window) {
        auto w = reinterpret_cast<HeadlessWindow*>(window);
        return w ? w->height : defaultHeight;
    }
    KInt getPhysicalWidth(KNativePointer window) {
        auto w = reinterpret_cast<HeadlessWindow*>(window);
        return w ? w->width : defaultWidth;
    }
    KInt getPhysicalHeight(KNativePointer window) {
        auto w = reinterpret_cast<HeadlessWindow*>(window);
        return w ? w->height : defaultHeight;
    }
    KFloat getContentScale(KNativePointer window) {
        auto w = reinterpret_cast<HeadlessWindow*>(window);
        return w ? w->scale : defaultScale;
    }
    bool makeCurrent(KNativePointer window) { return true; }
    void swapBuffers(KNativePointer window) { }
    bool checkEvents(KNativePointer window, int timeoutUs) {
        if (timeoutUs > 0) {
            usleep(timeoutUs);
        }
        return true; // Never close
    }
    void closeFrame(KNativePointer window) {
        auto w = reinterpret_cast<HeadlessWindow*>(window);
        if (w) {
            printf("[Headless] Deleting window %p\n", w);
            delete w;
        }
    }
    char* getClipboard(KNativePointer window) { return nullptr; }
    void setClipboard(KNativePointer window, const char*) { }
    void setClipboardData(KNativePointer window, const void*, int32_t, const char*) { }
    void setFrameTitle(KNativePointer window, const char*) { }
    void focusFrame(KNativePointer window) { }
    void setFrameVisibility(KNativePointer window, bool) { }
    void requestMove(KNativePointer window, int, int) { }
    void requestAlign(KNativePointer window, int) { }
    void moveFrame(KNativePointer window, int x, int y) {
        auto win = reinterpret_cast<HeadlessWindow*>(window);
        if (win) {
            win->x = x;
            win->y = y;
        }
    }
    void requestResize(KNativePointer window, int w, int h) {
        auto win = reinterpret_cast<HeadlessWindow*>(window);
        if (win) {
            win->width = w;
            win->height = h;
        }
    }
    void requestMode(KNativePointer window, int) { }
    void setCursor(KNativePointer window, GraphicsCursor) { }
    void requestHaptic(int, int) { }
    void softKeyboard(bool) { }
    void commitInput() { }
    void sendRequest(KNativePointer window, KInt type, KInt data1, KInt data2) {
        if (type == 4) {  // Resize request
            auto win = reinterpret_cast<HeadlessWindow*>(window);
            if (win) {
                win->width = data1;
                win->height = data2;
            }
        }
    }
    void* getNapiEnv() { return nullptr; }
    void getGlobalPointer(KInt* pointer) { pointer[0] = 0; pointer[1] = 0; }
    void exitApp(int) { }
    void askPermissions(KStringList) { }
};

static HeadlessEngine* theHeadlessEngine = nullptr;

// Static function implementations for RedrawerPeerBase
static KNativePointer get_frame(void* enginePtr, RedrawerPeerBase* peerPtr, int width, int height, int flags, int placement, int x, int y) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    auto result = engine->getFrame(reinterpret_cast<KNativePointer>(peerPtr), width, height, flags, placement, x, y);
    return result;
}

static int get_frame_x(void* enginePtr, void* context) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    return engine->getFrameX(context);
}

static int get_frame_y(void* enginePtr, void* context) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    return engine->getFrameY(context);
}

static int get_frame_width(void* enginePtr, void* context) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    return engine->getFrameWidth(context);
}

static int get_frame_height(void* enginePtr, void* context) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    return engine->getFrameHeight(context);
}

static int get_physical_width(void* enginePtr, void* context) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    int result = engine->getPhysicalWidth(context);
    return result;
}

static int get_physical_height(void* enginePtr, void* context) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    return engine->getPhysicalHeight(context);
}

static float get_content_scale(void* enginePtr, void* context) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    return engine->getContentScale(context);
}

static bool make_current(void* enginePtr, void* context) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    return engine->makeCurrent(context);
}

static void swap_buffers(void* enginePtr, void* context) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    engine->swapBuffers(context);
}

static bool check_events(RedrawerPeerBase* peer, void* context, int timeoutUs) {
    auto engine = reinterpret_cast<HeadlessEngine*>(peer->engine);
    return engine->checkEvents(context, timeoutUs);
}

static void poke_events(RedrawerPeerBase* peer, void* context) {
    // No-op for headless
}

static void close_frame(void* enginePtr, void* context) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    engine->closeFrame(context);
}

static char* get_clipboard(void* enginePtr, void* context) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    return engine->getClipboard(context);
}

static void set_clipboard(void* enginePtr, void* context, const char* str) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    engine->setClipboard(context, str);
}

static void set_clipboard_data(void* enginePtr, void* context, const void* data, int32_t length, const char* mimeType) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    engine->setClipboardData(context, data, length, mimeType);
}

static void set_frame_title(void* enginePtr, void* context, const char* title) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    engine->setFrameTitle(context, title);
}

static void get_global_pointer(void* enginePtr, KInt* pointer) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    engine->getGlobalPointer(pointer);
}

static void request_haptic(void* enginePtr, int32_t p1, int32_t p2) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    engine->requestHaptic(p1, p2);
}

static void soft_keyboard(void* enginePtr, bool show) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    engine->softKeyboard(show);
}

static void commit_input(void* enginePtr) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    engine->commitInput();
}

static void send_request(void* enginePtr, void* context, KInt type, KInt data1, KInt data2) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    engine->sendRequest(context, type, data1, data2);
}

static void* get_napi_env(void* enginePtr) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    return engine->getNapiEnv();
}

static void exit_app(void* enginePtr, int code) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    engine->exitApp(code);
}

static void ask_permissions(void* enginePtr, KStringList perms) {
    auto engine = reinterpret_cast<HeadlessEngine*>(enginePtr);
    engine->askPermissions(perms);
}

static bool is_headless(void* enginePtr) {
    return true;
}

// Headless peer factory
RedrawerPeerBase* headlessPeerFactory() {
    RedrawerPeerBase* peer = new RedrawerPeerBase();
    if (theHeadlessEngine == nullptr) {
        theHeadlessEngine = new HeadlessEngine();
    }
    peer->engine = theHeadlessEngine;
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
    peer->closeFrame = close_frame;
    peer->getGlobalPointer = get_global_pointer;
    peer->readFromClipboard = get_clipboard;
    peer->writeToClipboard = set_clipboard;
    peer->writeClipboardData = set_clipboard_data;
    peer->setFrameTitle = set_frame_title;
    peer->requestHaptic = request_haptic;
    peer->softKeyboard = soft_keyboard;
    peer->commitInput = commit_input;
    peer->sendRequest = send_request;
    peer->getNapiEnv = get_napi_env;
    peer->exitApp = exit_app;
    peer->askPermissions = ask_permissions;
    peer->isHeadless = is_headless;

    // Initialize other function pointers to nullptr or defaults
    peer->getOrientation = nullptr;
    peer->setCursor = nullptr; // Headless doesn't need cursor

    return peer;
}

// Function to get headless peer factory (for platform-api.cc)
peerFactory_t getHeadlessPeerFactory() {
    return headlessPeerFactory;
}