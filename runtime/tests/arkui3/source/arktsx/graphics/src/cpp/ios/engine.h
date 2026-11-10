/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

#include <cmath>
#include <cstring>
#include <deque>
#include <mutex>

struct MetalData {
    id<MTLDevice> device;
    id<CAMetalDrawable> currentDrawable;
    CAMetalLayer* metalLayer;
    id<MTLCommandQueue> queue;
    void* pool;

    MetalData() : device(nullptr), currentDrawable(nullptr), metalLayer(nullptr), queue(nullptr), pool(nullptr) {}
};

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

    Engine()
        : peer(nullptr),
          width(0),
          height(0),
          top(0),
          bottom(0),
          scale(1.0) {}

    ~Engine() {}

    void setWindow(UIWindow* window);
    void setViewController(UIViewController* vc);
    void setMetalData(id<MTLDevice> device, CAMetalLayer* metalLayer, id<MTLCommandQueue> queue);

    void* getFrame(void* peerPtr, int width, int height);
    int32_t getFrameWidth() const;
    int32_t getFrameHeight() const;
    int32_t getPhysicalWidth() const;
    int32_t getPhysicalHeight() const;
    float getContentScale() const;
    void setContentScale(float contentScale);
    bool checkEvents();
    bool makeCurrent();
    void swapBuffers();

    void softKeyboard(bool show);

    void lockOrientation(bool locked);

    void pushEvent(Event&& event);

    static RedrawerPeerBase* peerFactory(void* context, void* redrawer, int initer);

private:

    UIViewController* viewController = nullptr;
    UIWindow* window = nullptr;
    MetalData* metalData = nullptr;

    int width;
    int height;
    int top;
    int bottom;
    float scale;

    RedrawerPeerBase* peer;
    std::deque<Event> pendingEvents;
};

Engine& getEngine();
