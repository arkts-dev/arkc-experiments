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

#include <stdio.h>
#include <cstddef>
#ifdef _WIN32
#include <windows.h>
#else
#include <unistd.h>
#include <stdlib.h>
#endif

#include <GLFW/glfw3.h>
#ifdef SK_BUILD_FOR_LINUX
    #include <X11/Xlib.h>
    #include <GL/glx.h>
    #include <GL/glxext.h>
    #define GLFW_EXPOSE_NATIVE_X11
    #ifdef KOALA_HAS_WAYLAND
        #include <wayland-client.h>
        #define GLFW_EXPOSE_NATIVE_WAYLAND
    #endif
    #include <GLFW/glfw3native.h>
#endif
// _WIN32, not SK_BUILD_FOR_WIN: skia headers that define the latter are not
// included yet at this point, and the native handle API is needed below.
#ifdef _WIN32
    #define GLFW_EXPOSE_NATIVE_WIN32
    #include <GLFW/glfw3native.h>
#endif

// TODO: use Metal instead.
#ifdef SK_BUILD_FOR_MACOS
#ifndef SK_USE_METAL
#include <OpenGL/gl.h>
#endif
#else
#include <GL/gl.h>
#endif

#include "graphics-interop.h"
#include <cmath>

#include <map>
#include <array>
#include <vector>
#include <cstdint>

#ifdef KOALA_NAPI
#include "node-interop.h"
#endif

#ifdef SK_BUILD_FOR_LINUX
#include <cstring>
#include <unistd.h>
#endif

#include "GraphicsCursor.h"

// On X11, glfwGetWindowContentScale uses Xft.dpi which may not match
// the actual desktop UI scale (e.g., GNOME "100%" setting can still have
// Xft.dpi=120 due to font rendering / monitor EDID). Derive the real
// scale from the ratio of framebuffer size to window size, which is the
// ground truth for how many pixels back one logical pixel.
static void getWindowContentScale(GLFWwindow* window, float* xscale, float* yscale)
{
    if (glfwGetPlatform() == GLFW_PLATFORM_X11) {
        int fbW = 0, fbH = 0, winW = 0, winH = 0;
        glfwGetFramebufferSize(window, &fbW, &fbH);
        glfwGetWindowSize(window, &winW, &winH);
        if (winW > 0 && winH > 0) {
            *xscale = (float)fbW / (float)winW;
            *yscale = (float)fbH / (float)winH;
        } else {
            glfwGetWindowContentScale(window, xscale, yscale);
        }
    } else {
        glfwGetWindowContentScale(window, xscale, yscale);
    }
}

// Headless window state for software rendering

#ifndef SK_BUILD_FOR_MAC
void globalPointer(int &x, int &y) {
#ifdef SK_BUILD_FOR_WIN
    POINT p;
    GetCursorPos(&p);
    x = p.x;
    y = p.y;
#endif
#ifdef SK_BUILD_FOR_LINUX
    Display *display = XOpenDisplay(nullptr);
    int screen = DefaultScreen(display);
    Window rootWin = RootWindow(display, screen);
    Window root;
    Window child;
    int childX;
    int childY;
    unsigned int mask;
    XQueryPointer(display, rootWin, &root, &child, &x, &y, &childX, &childY, &mask);
    XCloseDisplay(display);
#endif
}
#else
    extern void globalPointer(int &x, int &y);
#endif


#ifdef SK_BUILD_FOR_WIN

#ifndef SM_CXPADDEDBORDER
#define SM_CXPADDEDBORDER 92
#endif

static void setWindowsDefaultIcon(GLFWwindow* window) {
    HWND hwnd = glfwGetWin32Window(window);
    HICON hIcon = (HICON) LoadIcon(GetModuleHandle(NULL), MAKEINTRESOURCE(1));
    LRESULT res = 0;
    if (hIcon) {
        res = SendMessage(hwnd, WM_SETICON, ICON_BIG, (LPARAM) hIcon);
        res = SendMessage(hwnd, WM_SETICON, ICON_SMALL, (LPARAM) hIcon);
        // TODO error handling if needed
    }
}

static int getWindowTitlebarHeight() {
    int height = (GetSystemMetrics(SM_CYFRAME) + GetSystemMetrics(SM_CYCAPTION) + GetSystemMetrics(SM_CXPADDEDBORDER));
    return height;
}
#endif

#ifdef GLFW_EMULATE_MULTITOUCH
// Emulated multitouch state for modifier-based multitouch emulation
struct EmulatedTouchState {
    bool active = false;
    int modifier = 0; // GLFW_MOD_CONTROL, GLFW_MOD_SHIFT, GLFW_MOD_ALT
    double startX = 0.0;
    double startY = 0.0;
    double lastX = 0.0;
    double lastY = 0.0;
    // Two touch points: ID 0 and 1 (emulated)
    double touchX[2];
    double touchY[2];
};

static std::map<GLFWwindow*, EmulatedTouchState> g_emulatedTouch;

// Helper to check if any multitouch modifier is currently pressed
static bool isMultitouchModifierPressed(GLFWwindow* window) {
    return glfwGetKey(window, GLFW_KEY_LEFT_CONTROL) == GLFW_PRESS ||
           glfwGetKey(window, GLFW_KEY_RIGHT_CONTROL) == GLFW_PRESS ||
           glfwGetKey(window, GLFW_KEY_LEFT_SHIFT) == GLFW_PRESS ||
           glfwGetKey(window, GLFW_KEY_RIGHT_SHIFT) == GLFW_PRESS ||
           glfwGetKey(window, GLFW_KEY_LEFT_ALT) == GLFW_PRESS ||
           glfwGetKey(window, GLFW_KEY_RIGHT_ALT) == GLFW_PRESS;
}

// Helper to compute emulated touch positions based on modifier and mouse movement
static void updateEmulatedTouchPositions(EmulatedTouchState& state, double currentX, double currentY) {
    double deltaX = currentX - state.startX;
    double deltaY = currentY - state.startY;

    // Base offset for second finger (relative to start position)
    const double offset = 50.0; // pixels
    // Center at mouse start position (where user clicked)
    double centerX = state.startX;
    double centerY = state.startY;

    if (state.modifier & GLFW_MOD_CONTROL) {
        // Pinch: two fingers move apart/together symmetrically around center
        // Use vertical mouse movement (deltaY) to control pinch scale
        double scale = 1.0 + deltaY * 0.01; // arbitrary scaling factor
        double halfOffset = (offset * scale) / 2.0;
        state.touchX[0] = centerX - halfOffset;
        state.touchY[0] = centerY;
        state.touchX[1] = centerX + halfOffset;
        state.touchY[1] = centerY;
    } else if (state.modifier & GLFW_MOD_SHIFT) {
        // Swipe: both fingers move together with mouse movement (but we'll only send first finger)
        state.touchX[0] = state.startX + deltaX;
        state.touchY[0] = state.startY + deltaY;
        state.touchX[1] = state.startX + offset + deltaX;
        state.touchY[1] = state.startY + deltaY;
    } else if (state.modifier & GLFW_MOD_ALT) {
        // Rotate: both fingers rotate around start position (where user clicked)
        // Use horizontal mouse movement (deltaX) to control rotation angle
        double angle = deltaX * 0.01; // radians
#ifdef GLFW_EMULATE_MULTITOUCH
        printf("[GLFW] rotate: start=(%.1f,%.1f) center=(%.1f,%.1f) deltaX=%.1f angle=%.3f rad\n",
               state.startX, state.startY, centerX, centerY, deltaX, angle);
#endif
        double cosA = cos(angle);
        double sinA = sin(angle);
        // Rotate both points around center (start position)
        double dx0 = -offset / 2.0;
        double dy0 = 0.0;
        double dx1 = offset / 2.0;
        double dy1 = 0.0;
        // Rotate
        double rotatedX0 = dx0 * cosA - dy0 * sinA;
        double rotatedY0 = dx0 * sinA + dy0 * cosA;
        double rotatedX1 = dx1 * cosA - dy1 * sinA;
        double rotatedY1 = dx1 * sinA + dy1 * cosA;
        // Add center
        state.touchX[0] = centerX + rotatedX0;
        state.touchY[0] = centerY + rotatedY0;
        state.touchX[1] = centerX + rotatedX1;
        state.touchY[1] = centerY + rotatedY1;
    } else {
        // Fallback: simple two-finger drag (both move with mouse)
        // This shouldn't happen since we only activate for Ctrl, Shift, or Alt
        state.touchX[0] = state.startX + deltaX;
        state.touchY[0] = state.startY + deltaY;
        state.touchX[1] = state.startX + offset + deltaX;
        state.touchY[1] = state.startY + deltaY;
    }
}

// Send emulated touch events to peer
static void sendEmulatedTouchEvent(GLFWwindow* window, RedrawerPeerBase* peer, int tap) {
    auto it = g_emulatedTouch.find(window);
    if (it == g_emulatedTouch.end()) return;
    EmulatedTouchState& state = it->second;

    // Determine if we're emulating swipe (Shift alone) -> single touch point
    bool isSwipe = (state.modifier & GLFW_MOD_SHIFT) &&
                   !(state.modifier & GLFW_MOD_CONTROL) &&
                   !(state.modifier & GLFW_MOD_ALT);
    int count = isSwipe ? 1 : 2;

    int xs[2];
    int ys[2];
    xs[0] = (int)state.touchX[0];
    ys[0] = (int)state.touchY[0];
    if (count > 1) {
        xs[1] = (int)state.touchX[1];
        ys[1] = (int)state.touchY[1];
    }

    #ifdef GLFW_EMULATE_MULTITOUCH
    printf("[GLFW] sendEmulatedTouchEvent: modifier raw=0x%x, Shift=%d, Ctrl=%d, Alt=%d, isSwipe=%d\n",
           state.modifier,
           (state.modifier & GLFW_MOD_SHIFT) != 0,
           (state.modifier & GLFW_MOD_CONTROL) != 0,
           (state.modifier & GLFW_MOD_ALT) != 0,
           isSwipe);
    const char* modStr = "None";
    if (state.modifier & GLFW_MOD_CONTROL && state.modifier & GLFW_MOD_SHIFT) modStr = "Ctrl+Shift";
    else if (state.modifier & GLFW_MOD_CONTROL && state.modifier & GLFW_MOD_ALT) modStr = "Ctrl+Alt";
    else if (state.modifier & GLFW_MOD_SHIFT && state.modifier & GLFW_MOD_ALT) modStr = "Shift+Alt";
    else if (state.modifier & GLFW_MOD_CONTROL) modStr = "Ctrl";
    else if (state.modifier & GLFW_MOD_SHIFT) modStr = "Shift";
    else if (state.modifier & GLFW_MOD_ALT) modStr = "Alt";
    if (isSwipe) {
        printf("[GLFW] sendEmulatedTouchEvent tap=%d modifier=%s (swipe) xs=[%d] ys=[%d]\n", tap, modStr, xs[0], ys[0]);
    } else {
        printf("[GLFW] sendEmulatedTouchEvent tap=%d modifier=%s xs=[%d,%d] ys=[%d,%d]\n", tap, modStr, xs[0], xs[1], ys[0], ys[1]);
    }
    #endif

    if (tap >= 0) {
        // tap: 1 for down, 0 for up
        peer->callOnTap(count, xs, ys, tap, 0, 1, 0); // button = 1 (touch)
    } else {
        // movement
        peer->callOnMove(count, xs, ys);
    }
}
#endif

struct KeyEvent {
    int key;
    unsigned int character;
    int mods;
};

enum FramePlacement {
    FramePlacement_Default = 0,
    FramePlacement_Specified = 1,
    FramePlacement_StartTop = 17,
    FramePlacement_StartCenter = 18,
    FramePlacement_StartBottom = 19,
    FramePlacement_CenterTop = 33,
    FramePlacement_Center = 34,
    FramePlacement_CenterBottom = 35,
    FramePlacement_EndTop = 49,
    FramePlacement_EndCenter = 50,
    FramePlacement_EndBottom = 51,
};

enum FrameMode {
    FrameMode_Float = 0,
    FrameMode_Maximized = 64,
    FrameMode_Minimized = 128,
    FrameMode_Fullscreen = 256,
};

/**
 * Monitor selection carried by FrameRequests_Mode's second argument.
 *
 * Auto (negative) means "wherever the window already is" — the only sensible
 * default, since a windowed window has no queryable position on Wayland.
 * Primary (0) and Secondary (1) are roles, not indices: GLFW does not guarantee
 * the primary monitor is the first entry in glfwGetMonitors(), so they are
 * resolved against glfwGetPrimaryMonitor() at request time (see resolve_monitor).
 * Any larger value is a literal 0-based monitor index for 3+ monitor setups.
 */
enum FrameMonitor {
    FrameMonitor_Auto = -1,
    FrameMonitor_Primary = 0,
    FrameMonitor_Secondary = 1,
};

enum FrameRequests {
    FrameRequests_Focus = 1,
    FrameRequests_Move = 2,
    FrameRequests_Align = 3,
    FrameRequests_Resize = 4,
    FrameRequests_Mode = 5,
    FrameRequests_Visible = 6,
    FrameRequests_InteractiveMove = 7,
};

struct WindowState {
    int x = 0;
    int y = 0;
    int width = 0;
    int height = 0;
    int mode = 0;
};

static int mini(int x, int y) {
    return x < y ? x : y;
}

static int maxi(int x, int y) {
    return x > y ? x : y;
}

GLFWmonitor* get_current_monitor(GLFWwindow *window) {
    int numMonitors, i;
    int windowX, windowY, windowWidth, windowHeight;
    int monitorX, monitorY, monitorWidth, monitorHeight;
    int overlap, bestOverlap;
    GLFWmonitor *bestMonitor;
    GLFWmonitor **monitors;
    const GLFWvidmode *mode;

    bestOverlap = 0;
    bestMonitor = NULL;

    glfwGetWindowPos(window, &windowX, &windowY);
    glfwGetWindowSize(window, &windowWidth, &windowHeight);
    monitors = glfwGetMonitors(&numMonitors);

    for (i = 0; i < numMonitors; i++) {
        mode = glfwGetVideoMode(monitors[i]);
        glfwGetMonitorPos(monitors[i], &monitorX, &monitorY);
        monitorWidth = mode->width;
        monitorHeight = mode->height;

        overlap =
            maxi(0, mini(windowX + windowWidth, monitorX + monitorWidth) - maxi(windowX, monitorX)) *
            maxi(0, mini(windowY + windowHeight, monitorY + monitorHeight) - maxi(windowY, monitorY));

        if (bestOverlap < overlap) {
            bestOverlap = overlap;
            bestMonitor = monitors[i];
        }
    }

    // No overlap at all when the window sits entirely off-screen, and always
    // none under Wayland (glfwGetWindowPos reports 0,0 there — windows have no
    // global position). Falling back to the primary monitor keeps both this
    // helper's callers dereference-safe.
    return bestMonitor != NULL ? bestMonitor : glfwGetPrimaryMonitor();
}

static void window_mode_callback(GLFWwindow* window, int value)
{
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
    if (peer) {
        switch (value)
        {
            case FrameMode_Float: {
                peer->callOnFrameEvent(FrameEventType::Restore);
                return;
            }
            case FrameMode_Minimized: {
                peer->callOnFrameEvent(FrameEventType::Minimize);
                return;
            }
            case FrameMode_Maximized: {
                peer->callOnFrameEvent(FrameEventType::Maximize);
                return;
            }
            case FrameMode_Fullscreen: {
                peer->callOnFrameEvent(FrameEventType::Fullscreen);
                return;
            }
        }
    }
}

bool is_fullscreen(GLFWwindow *window) {
    return glfwGetWindowMonitor(window) != nullptr;
}

/**
 * Monitor for a FrameMonitor selector.
 *
 * Primary and Secondary are roles derived from position, not from
 * glfwGetPrimaryMonitor(): under native Wayland that API returns index 0 and
 * ignores the compositor's primary-monitor setting (on the dev box it reports
 * the LG TV as primary while the OS primary is the Samsung at the origin), so
 * a role built on it comes out inverted. The desktop origin is the one stable
 * signal: the compositor places the primary/desk display at (0,0) and extends
 * the projector/TV to a non-zero offset. Primary is the monitor whose top-left
 * is (0,0); Secondary is the first monitor whose top-left is not — the extended
 * display — degrading to Primary on a single-screen machine. A literal index
 * (>= 2, since 0 and 1 are the roles) addresses 3+ monitor setups directly.
 * Auto (negative) and a stale index — a monitor unplugged since the caller
 * picked it — resolve to the monitor the window already occupies rather than a
 * bogus pointer.
 */
GLFWmonitor* resolve_monitor(GLFWwindow *window, int selection) {
    int numMonitors = 0;
    GLFWmonitor **monitors = glfwGetMonitors(&numMonitors);
    if (monitors == NULL || numMonitors <= 0) {
        return NULL;
    }
    GLFWmonitor *atOrigin = NULL;
    GLFWmonitor *extended = NULL;
    for (int i = 0; i < numMonitors; i++) {
        int x = 0, y = 0;
        glfwGetMonitorPos(monitors[i], &x, &y);
        if (x == 0 && y == 0) {
            if (atOrigin == NULL) atOrigin = monitors[i];
        } else if (extended == NULL) {
            extended = monitors[i];
        }
    }
    GLFWmonitor *chosen = NULL;
    if (selection == FrameMonitor_Primary) {
        chosen = atOrigin != NULL ? atOrigin : monitors[0];
    } else if (selection == FrameMonitor_Secondary) {
        chosen = extended != NULL ? extended : (atOrigin != NULL ? atOrigin : monitors[0]);
    } else if (selection < 0 || selection >= numMonitors) {
        chosen = get_current_monitor(window);
    } else {
        chosen = monitors[selection];
    }
    return chosen;
}

/** Enter fullscreen on an already-resolved monitor. False when there is nothing to switch to. */
bool fullscreen_on(GLFWwindow *window, GLFWmonitor *monitor) {
    if (monitor == NULL) {
        return false;
    }
    const GLFWvidmode *mode = glfwGetVideoMode(monitor);
    if (mode == NULL) {
        return false;
    }
    // Strip the window decorations before entering fullscreen. On Wayland the
    // window is client-side decorated by default, and a decorated window asked
    // to go fullscreen can be configured short by its title-bar height — a
    // "window bar"-sized strip of desktop left visible at the bottom. Doing it
    // before the fullscreen request lets the compositor configure the surface
    // to the exact output size. (Windowed mode keeps its title bar, since the
    // matching glfwSetWindowAttrib(GLFW_DECORATED, GLFW_TRUE) restores it on the
    // way out in switch_fullscreen.)
    glfwSetWindowAttrib(window, GLFW_DECORATED, GLFW_FALSE);
    glfwSetWindowMonitor(window, monitor, 0, 0, mode->width, mode->height, 0);
    return true;
}

void switch_fullscreen(GLFWwindow *window, WindowState &rect, int selection) {
    bool isNotFullscreen = !is_fullscreen(window);
    if (isNotFullscreen) {
        GLFWmonitor* monitor = resolve_monitor(window, selection);
        if (monitor == NULL) {
            // No monitors to go fullscreen on (headless-ish setups) — leave the
            // window as it is rather than dereferencing a NULL video mode.
            return;
        }
        // The pre-fullscreen rect is what an un-fullscreen restores to, so it is
        // recorded before the window is resized out from under us.
        glfwGetWindowPos(window, &rect.x, &rect.y);
        glfwGetWindowSize(window, &rect.width, &rect.height);
        if (!fullscreen_on(window, monitor)) {
            return;
        }
        window_mode_callback(window, FrameMode_Fullscreen);
    } else {
        glfwSetWindowMonitor(window, NULL, rect.x, rect.y, rect.width, rect.height, 0);
        // Restore the title bar now that the window is back to windowed mode,
        // so it can be dragged by its decoration like any normal window.
        glfwSetWindowAttrib(window, GLFW_DECORATED, GLFW_TRUE);
        window_mode_callback(window, FrameMode_Float);
    }
}

static int toButtonType(int button) {
    switch (button)
    {
    case GLFW_MOUSE_BUTTON_LEFT:
        return 1;
    case GLFW_MOUSE_BUTTON_RIGHT:
        return 2;
    case GLFW_MOUSE_BUTTON_MIDDLE:
        return 4;
    default:
        return 0;
    }
}

static void window_minimize_callback(GLFWwindow* window, int value)
{
    window_mode_callback(window, value ? FrameMode_Minimized : FrameMode_Float);
}

static void window_maximize_callback(GLFWwindow* window, int value)
{
    window_mode_callback(window, value ? FrameMode_Maximized : FrameMode_Float);
}

static void window_close_callback(GLFWwindow* window)
{
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
    if (peer) {
        glfwSetWindowShouldClose(window, GLFW_FALSE);
        peer->callOnFrameEvent(FrameEventType::Close);
    }
}

void window_focus_callback(GLFWwindow* window, int focused)
{
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
    if (peer) {
        if (focused)
        {
            peer->callOnFrameEvent(FrameEventType::Focus);
        }
        else
        {
            peer->callOnFrameEvent(FrameEventType::Unfocus);
        }
    }
}

static void drop_callback(GLFWwindow* window, int count, const char** paths)
{
    double xpos, ypos;
    glfwGetCursorPos(window, &xpos, &ypos);

    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
    if (peer) {
        int xInt = (int)xpos;
        int yInt = (int)ypos;
        peer->callOnDrop(count, paths, xInt, yInt);
    }
}

static void framebuffer_size_callback(GLFWwindow* window, int physicalWidth, int physicalHeight)
{
    int frameWidth = 0, frameHeight = 0;
    glfwGetWindowSize(window, &frameWidth, &frameHeight);
#ifdef SKOALA_USE_METAL
    void resizeMetalWindow(GLFWwindow* window, int frameWidth, int frameHeight, int physicalWidth, int physicalHeight);
    resizeMetalWindow(window, frameWidth, frameHeight, physicalWidth, physicalHeight);
#endif
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
    if (peer) {
        float scale = (float) physicalWidth / (float) frameWidth;
        peer->callOnResize(frameWidth, frameHeight, scale);
    }
}

static void window_pos_callback(GLFWwindow* window, int x, int y)
{
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
    if (peer) peer->callOnFrameMove(x, y);
}

static void mouse_button_callback(GLFWwindow* window, int button, int action, int mods)
{
    double xpos, ypos;
    glfwGetCursorPos(window, &xpos, &ypos);

    int tap = (action == GLFW_PRESS) ? 1 : 0;
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
    if (peer) {
        int xInt = (int)xpos;
        int yInt = (int)ypos;

        // End window drag on mouse button release (for manual drag on X11/others)
        if (action == GLFW_RELEASE && peer->dragState.isActive) {
            peer->dragState.isActive = false;
            // Restore the previous cursor
            glfwSetCursor(window, reinterpret_cast<GLFWcursor*>(peer->dragState.previousCursor));
            peer->currentCursor = peer->dragState.previousCursor;
        }

#ifdef GLFW_EMULATE_MULTITOUCH
        // Check if left button with modifier for multitouch emulation
        if (button == GLFW_MOUSE_BUTTON_LEFT && (mods & (GLFW_MOD_CONTROL | GLFW_MOD_SHIFT | GLFW_MOD_ALT))) {
            printf("[GLFW] mouse_button_callback: button=%d action=%d mods=%d\n", button, action, mods);
            auto& state = g_emulatedTouch[window];
            if (action == GLFW_PRESS) {
                // Start emulation
                printf("[GLFW] Starting emulated multitouch, modifier=%d\n", mods & (GLFW_MOD_CONTROL | GLFW_MOD_SHIFT | GLFW_MOD_ALT));
                state.active = true;
                state.modifier = mods & (GLFW_MOD_CONTROL | GLFW_MOD_SHIFT | GLFW_MOD_ALT);
                state.startX = xpos;
                state.startY = ypos;
                state.lastX = xpos;
                state.lastY = ypos;
                // Initialize touch positions (both at start position initially, will be updated by updateEmulatedTouchPositions)
                updateEmulatedTouchPositions(state, xpos, ypos);
                // Send touch down for both fingers
                sendEmulatedTouchEvent(window, peer, 1);
                // Skip normal single-touch event
                return;
            } else if (action == GLFW_RELEASE) {
                // Check if we have an active state for this window
                auto it = g_emulatedTouch.find(window);
                if (it != g_emulatedTouch.end() && it->second.active) {
                    printf("[GLFW] Ending emulated multitouch\n");
                    // Send touch up for both fingers
                    sendEmulatedTouchEvent(window, peer, 0);
                    // Clear state
                    g_emulatedTouch.erase(window);
                    // Skip normal single-touch event
                    return;
                }
            }
        }
#endif
        // Normal single-touch event
        peer->callOnTap(1, &xInt, &yInt, tap, 0, toButtonType(button), mods);
    }
}

static void mouse_move_callback(GLFWwindow* window, double xpos, double ypos)
{
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
    if (!peer) return;

    // Handle manual window dragging (X11 and other non-Wayland platforms)
    if (peer->dragState.isActive) {
        // Get current window position
        int windowX, windowY;
        glfwGetWindowPos(window, &windowX, &windowY);

        // Convert cursor position from window-relative to screen coordinates
        double cursorScreenX = windowX + xpos;
        double cursorScreenY = windowY + ypos;

        // Calculate delta in screen coordinates
        double deltaX = cursorScreenX - peer->dragState.dragStartX;
        double deltaY = cursorScreenY - peer->dragState.dragStartY;

        // Update window position
        int newX = peer->dragState.windowStartX + (int)deltaX;
        int newY = peer->dragState.windowStartY + (int)deltaY;

        glfwSetWindowPos(window, newX, newY);
        // Don't send move events to the application while dragging
        return;
    }

#ifdef GLFW_EMULATE_MULTITOUCH
    // Check if emulated multitouch is active for this window
    auto it = g_emulatedTouch.find(window);
    if (it != g_emulatedTouch.end() && it->second.active) {
        EmulatedTouchState& state = it->second;
        // Safety check: modifier should be non-zero when active
        if (state.modifier == 0) {
            printf("[GLFW] ERROR: state.active=true but state.modifier=0, clearing state\n");
            g_emulatedTouch.erase(window);
            // Continue with normal single-touch move
        } else {
            // Check if modifier is still pressed
            if (!isMultitouchModifierPressed(window)) {
                printf("[GLFW] Modifier released during emulation, ending multitouch\n");
                // Send touch up for both fingers
                sendEmulatedTouchEvent(window, peer, 0);
                // Clear state
                g_emulatedTouch.erase(window);
                // Continue with normal single-touch move
            } else {
                printf("[GLFW] mouse_move_callback with active emulation, pos=(%f,%f)\n", xpos, ypos);
                // Update last position
                state.lastX = xpos;
                state.lastY = ypos;
                // Update emulated touch positions based on current mouse position
                updateEmulatedTouchPositions(state, xpos, ypos);
                // Send move event for both fingers
                sendEmulatedTouchEvent(window, peer, -1);
                // Skip normal single-touch move
                return;
            }
        }
    }
#endif
    // Normal single-touch move
    int xInt = (int)xpos;
    int yInt = (int)ypos;
    peer->callOnMove(1, &xInt, &yInt);
}

void key_callback(GLFWwindow* window, int key, int scancode, int action, int mods)
{
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
    if (peer) {
        int type = (action == GLFW_RELEASE) ? 0 : 1;
        peer->callOnKey(key, mods, type);
    }
}

const int CommitTextTypeFlag = 1;
const int CursorPositionIgnoredFlag = -1;
std::string UnicodeToUTF8(unsigned int codepoint)
{
    std::string out;

    if (codepoint <= 0x7f)
        out.append(1, static_cast<char>(codepoint));
    else if (codepoint <= 0x7ff)
    {
        out.append(1, static_cast<char>(0xc0 | ((codepoint >> 6) & 0x1f)));
        out.append(1, static_cast<char>(0x80 | (codepoint & 0x3f)));
    }
    else if (codepoint <= 0xffff)
    {
        out.append(1, static_cast<char>(0xe0 | ((codepoint >> 12) & 0x0f)));
        out.append(1, static_cast<char>(0x80 | ((codepoint >> 6) & 0x3f)));
        out.append(1, static_cast<char>(0x80 | (codepoint & 0x3f)));
    }
    else
    {
        out.append(1, static_cast<char>(0xf0 | ((codepoint >> 18) & 0x07)));
        out.append(1, static_cast<char>(0x80 | ((codepoint >> 12) & 0x3f)));
        out.append(1, static_cast<char>(0x80 | ((codepoint >> 6) & 0x3f)));
        out.append(1, static_cast<char>(0x80 | (codepoint & 0x3f)));
    }
    return out;
}

void character_callback(GLFWwindow* window, unsigned int codepoint)
{
    if (glfwGetWindowAttrib(window, GLFW_FOCUSED)) {
        RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
        if (peer) {
            peer->callOnTextInput(CommitTextTypeFlag, CursorPositionIgnoredFlag, UnicodeToUTF8(codepoint));
        }
    }
}

void mouse_scroll_callback(GLFWwindow* window, double xoffset, double yoffset)
{
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
    if (peer) {
        double xpos, ypos;
        glfwGetCursorPos(window, &xpos, &ypos);
        // We need to convert scroll offset to Px (like in Web)
        double deltaX = xoffset * 100;
        double deltaY = yoffset * 100;
        peer->callOnScroll((int)xpos, (int)ypos, (int)deltaX, (int)deltaY);
    }
}

// Touch event handling for multitouch support
struct TouchPoint {
    int id;
    float x;
    float y;
    bool active;
};

static std::map<GLFWwindow*, std::map<int, TouchPoint>> g_touchPoints;

static void touch_callback(GLFWwindow* window, int touchID, int action, float xpos, float ypos)
{
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
    if (!peer) return;

    // Scale coordinates
    float xscale = 1.0f;
    float yscale = 1.0f;
    getWindowContentScale(window, &xscale, &yscale);
    xpos /= xscale;
    ypos /= yscale;

    int xInt = (int)xpos;
    int yInt = (int)ypos;

    auto& windowTouches = g_touchPoints[window];

    if (action == GLFW_PRESS) {
        // Touch down
        windowTouches[touchID] = TouchPoint{touchID, xpos, ypos, true};
    } else if (action == GLFW_RELEASE) {
        // Touch up
        windowTouches.erase(touchID);
    } else if (action == GLFW_REPEAT) {
        // GLFW documentation says touch events don't repeat, but handle anyway
        auto it = windowTouches.find(touchID);
        if (it != windowTouches.end()) {
            it->second.x = xpos;
            it->second.y = ypos;
        }
    }

    // Prepare arrays of all active touch points
    int count = windowTouches.size();
    if (count == 0) return;

    int xs[10];
    int ys[10];
    int i = 0;
    for (const auto& pair : windowTouches) {
        xs[i] = (int)pair.second.x;
        ys[i] = (int)pair.second.y;
        i++;
        if (i >= 10) break; // Safety limit
    }

    // Determine event type: if action is PRESS or RELEASE, send tap event with isDown flag
    // For movement, send move event
    if (action == GLFW_PRESS || action == GLFW_RELEASE) {
        int tap = (action == GLFW_PRESS) ? 1 : 0;
        peer->callOnTap(count, xs, ys, tap, 0, 1, 0); // button = 1 (touch)
    } else {
        // Movement (GLFW doesn't seem to have touch move events separately, but we can still send move)
        peer->callOnMove(count, xs, ys);
    }
}

class GLFWCursorFactory {
public:
    static GLFWcursor* getCursor(GraphicsCursor cursor) {
        return _instance.getCursorPriv(cursor);
    }
private:
    static GLFWCursorFactory _instance;

    GLFWcursor* cache[static_cast<int>(GraphicsCursor::MaxValue)];

    GLFWcursor* createCursor(GraphicsCursor cursor) {
        switch (cursor) {
        case GraphicsCursor::Pointer: return glfwCreateStandardCursor(GLFW_HAND_CURSOR);
        case GraphicsCursor::Text: return glfwCreateStandardCursor(GLFW_IBEAM_CURSOR);
        case GraphicsCursor::ResizeX: return glfwCreateStandardCursor(GLFW_HRESIZE_CURSOR);
        case GraphicsCursor::ResizeY: return glfwCreateStandardCursor(GLFW_VRESIZE_CURSOR);
        case GraphicsCursor::ResizeXY: return glfwCreateStandardCursor(GLFW_CROSSHAIR_CURSOR);
        case GraphicsCursor::Move: return glfwCreateStandardCursor(GLFW_RESIZE_ALL_CURSOR);
        default: return nullptr;
        }
    }

    GLFWcursor* getCursorPriv(GraphicsCursor cursor) {
        if (cursor == GraphicsCursor::Default) {
            return nullptr;
        }

        int idx = static_cast<int>(cursor);
        if (!cache[idx]) {
            cache[idx] = createCursor(cursor);
        }
        return cache[idx];
    }
};

GLFWCursorFactory GLFWCursorFactory::_instance = {};

struct GLFWEngine {
    WindowState recordState;

    KNativePointer getFrame(KNativePointer peerPtr, int width, int height, int flags, int placement, int x, int y) {
        RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);

        GLFWwindow* window;
        // Check for headless mode first - no GLFW initialization needed
#if defined(KOALA_LINUX) && (GLFW_VERSION_MAJOR > 3 || (GLFW_VERSION_MAJOR == 3 && GLFW_VERSION_MINOR >= 4))
        // Use native platform by default (Wayland on Wayland systems).
        // Set KOALA_FORCE_X11=1 to force X11 (glfwSetWindowPos works on X11 but is no-op on Wayland).
        if (getenv("KOALA_FORCE_X11") && !strcmp(getenv("KOALA_FORCE_X11"), "1")) {
            glfwInitHint(GLFW_PLATFORM, GLFW_PLATFORM_X11);
        }
#endif
        // Try to initialize GLFW
        bool glfwInitialized = glfwInit();
        if (!glfwInitialized) {
            // GLFW initialization failed for non-headless mode
            return nullptr;
        }


        // GLFW initialized successfully, proceed with window creation
        glfwDefaultWindowHints();
        glfwWindowHint(GLFW_VISIBLE, GLFW_FALSE);
        glfwWindowHint(GLFW_SCALE_TO_MONITOR, GLFW_TRUE);
        // Keep a fullscreen window (a deck on a projector) on screen when it
        // loses input focus — the default GLFW_AUTO_ICONIFY behaviour hides it
        // the moment the operator clicks back on their own display. Ignored in
        // windowed mode, so this is safe to set unconditionally.
        glfwWindowHint(GLFW_AUTO_ICONIFY, GLFW_FALSE);
        if ((flags & FrameFlag_NoResize) != 0) {
            glfwWindowHint(GLFW_RESIZABLE, GLFW_FALSE);
        }
        if ((flags & FrameFlag_NoDecorations) != 0) {
            glfwWindowHint(GLFW_DECORATED, GLFW_FALSE);
        }
        if ((flags & FrameFlag_AlwaysOnTop) != 0) {
            glfwWindowHint(GLFW_FLOATING, GLFW_TRUE);
        }
        if ((flags & FrameFlag_NoFocused) != 0) {
            glfwWindowHint(GLFW_FOCUSED, GLFW_FALSE);
        }
        if ((flags & FrameFlag_Transparent) != 0) {
            glfwWindowHint(GLFW_TRANSPARENT_FRAMEBUFFER, GLFW_TRUE);
        }
        if ((flags & FrameMode_Maximized) != 0) {
            glfwWindowHint(GLFW_MAXIMIZED, GLFW_TRUE);
        }

        // Set Wayland AppID for desktop icon lookup (must be before glfwCreateWindow)
        if (!peer->appId.empty()) {
            glfwWindowHintString(GLFW_WAYLAND_APP_ID, peer->appId.c_str());
        }

#ifdef SKOALA_USE_METAL
        GLFWwindow* createMetalWindow(int width, int height, const char* title);
        window = createMetalWindow(width, height, peer->title.c_str());
#else
        glfwWindowHint(GLFW_CONTEXT_VERSION_MAJOR, 3);
        glfwWindowHint(GLFW_CONTEXT_VERSION_MINOR, 2);
        glfwWindowHint(GLFW_OPENGL_PROFILE, GLFW_OPENGL_CORE_PROFILE);
        glfwWindowHint(GLFW_CONTEXT_CREATION_API, GLFW_NATIVE_CONTEXT_API);
        window = glfwCreateWindow(width, height, peer->title.c_str(), nullptr, nullptr);
        if (!window) {
            if (glfwGetError(nullptr) == GLFW_VERSION_UNAVAILABLE) {
                // If we can not load OpenGL >= 3.2 with core profile, try to load something else
                // Core profile is useful for debugging, but it is not a hard constraint
                glfwWindowHint(GLFW_CONTEXT_VERSION_MAJOR, 1);
                glfwWindowHint(GLFW_CONTEXT_VERSION_MINOR, 0);
                glfwWindowHint(GLFW_OPENGL_PROFILE, GLFW_OPENGL_ANY_PROFILE);
                glfwWindowHint(GLFW_CONTEXT_CREATION_API, GLFW_NATIVE_CONTEXT_API);
                window = glfwCreateWindow(width, height, peer->title.c_str(), nullptr, nullptr);
            }
        }
#endif
        if (!window) {
            glfwTerminate();
            fprintf(stderr, "GLFWEngine::getFrame: Failed to create window\n");
            return nullptr;
        }
        fprintf(stderr, "GLFWEngine::getFrame: Window created successfully, window=%p\n", window);
        int api = glfwGetWindowAttrib(window, GLFW_CONTEXT_CREATION_API);
        const char* apiName = "Unknown";
        if (api == GLFW_NATIVE_CONTEXT_API) apiName = "GLFW_NATIVE_CONTEXT_API (GLX)";
        else if (api == GLFW_EGL_CONTEXT_API) apiName = "GLFW_EGL_CONTEXT_API (EGL)";
        fprintf(stderr, "GLFWEngine::getFrame: Context creation API: %d (%s)\n", api, apiName);

#ifdef SK_BUILD_FOR_WIN
        setWindowsDefaultIcon(window);
#endif

#ifndef SKOALA_USE_METAL
        fprintf(stderr, "GLFWEngine::getFrame: Making OpenGL context current\n");
        glfwMakeContextCurrent(window);
#ifdef SK_BUILD_FOR_LINUX
        {
            Display* display = glfwGetX11Display();
            // glfwGetX11Window returns the raw X11 Window, but on GLX 1.3+ the
            // GLX drawable is a separate GLXWindow (created via glXCreateWindow
            // with its own XID). Passing the raw Window to glXSwapIntervalEXT
            // raises BadWindow and aborts the process. After makeContextCurrent,
            // glXGetCurrentDrawable() is the correct drawable.
            GLXDrawable drawable = glXGetCurrentDrawable();
            // On X11/Xwayland glfwSwapInterval's SGI path does not gate
            // glXSwapBuffers on vblank; call glXSwapIntervalEXT directly (the
            // extension the compositor honors), falling back to glfwSwapInterval.
            // On Wayland this block is a no-op and vsync is handled by the event
            // loop pacing (see waitIdleIfNeeded) — eglSwapBuffers is asynchronous.
            PFNGLXSWAPINTERVALEXTPROC swapIntervalEXT =
                (PFNGLXSWAPINTERVALEXTPROC) glXGetProcAddressARB((const GLubyte*) "glXSwapIntervalEXT");
            if (swapIntervalEXT && display && drawable) {
                swapIntervalEXT(display, drawable, 1);
            } else {
                glfwSwapInterval(1);
            }
        }
#else
        glfwSwapInterval(1);
#endif
        fprintf(stderr, "GLFWEngine::getFrame: OpenGL context current, window=%p\n", glfwGetCurrentContext());
        // Query OpenGL version
        const GLubyte* glVersion = glGetString(GL_VERSION);
        const GLubyte* glRenderer = glGetString(GL_RENDERER);
        const GLubyte* glVendor = glGetString(GL_VENDOR);
        if (glVersion) {
            fprintf(stderr, "GLFWEngine::getFrame: OpenGL version: %s\n", glVersion);
            fprintf(stderr, "GLFWEngine::getFrame: OpenGL renderer: %s\n", glRenderer ? (const char*)glRenderer : "(null)");
            fprintf(stderr, "GLFWEngine::getFrame: OpenGL vendor: %s\n", glVendor ? (const char*)glVendor : "(null)");
        } else {
            fprintf(stderr, "GLFWEngine::getFrame: Failed to query OpenGL version (glGetString returned NULL)\n");
        }
#endif

        if (glfwGetPlatform() == GLFW_PLATFORM_WAYLAND) {
            // Draw a few empty frames to ensure that window properly mapped to monitor
            // and its geometry (width/height/scale factor) is set correctly
            // TODO find a better way to do the job
            if ((flags & FrameFlag_NoVisible) == 0 && glfwGetWindowAttrib(window, GLFW_VISIBLE) == GLFW_FALSE) {
                glfwShowWindow(window);
            }
            // Note: Don't set window user pointer yet, so callbacks during these polls won't fire.
            // vmContext is preserved if this is a secondary window (nested call from parent event loop).
            for (int i = 0; i < 3; i++) {
                // For transparent windows, clear with full transparency
                if ((flags & FrameFlag_Transparent) != 0) {
                    glClearColor(0, 0, 0, 0);  // Fully transparent
                } else {
                    glClearColor(0, 0, 0, 1);  // Opaque black
                }
                glClear(GL_COLOR_BUFFER_BIT);
                glfwSwapBuffers(window);
                // Don't set user pointer yet, so callbacks won't fire
                glfwPollEvents();
            }
        }

        // TODO: use glfwSetWindowRefreshCallback() to render window while moving!

        // Drain stale events (e.g. close from previous killed window) before setting callbacks
        glfwPollEvents();

        // Set window user pointer and callbacks
        peer->userData = glfwGetWindowUserPointer(window);
        glfwSetWindowUserPointer(window, peer);
        glfwSetWindowShouldClose(window, GLFW_FALSE);

        glfwSetWindowPosCallback(window, window_pos_callback);
        glfwSetWindowCloseCallback(window, window_close_callback);

        glfwSetWindowFocusCallback(window, window_focus_callback);
        glfwSetWindowIconifyCallback(window, window_minimize_callback);
        glfwSetWindowMaximizeCallback(window, window_maximize_callback);

        glfwSetFramebufferSizeCallback(window, framebuffer_size_callback);

        glfwSetMouseButtonCallback(window, mouse_button_callback);

        glfwSetDropCallback(window, drop_callback);

        glfwSetCursorPosCallback(window, mouse_move_callback);

        glfwSetKeyCallback(window, key_callback);

        glfwSetCharCallback(window, character_callback);

        glfwSetScrollCallback(window, mouse_scroll_callback);
#if GLFW_VERSION_MAJOR > 3 || (GLFW_VERSION_MAJOR == 3 && GLFW_VERSION_MINOR >= 5)
        glfwSetTouchCallback(window, touch_callback);
#endif

#if KOALA_NAPI
        if (peer) {
            RedrawerPeer* nodePeer = reinterpret_cast<RedrawerPeer*>(peer);
            nodePeer->node->startCallbacks();
        }
#endif

        // Position and configure window AFTER setting callbacks
        if (placement == FramePlacement_Specified) {
            moveFrame(window, x, y);
        } else {
            requestAlign(window, placement);
        }
        if ((flags & FrameMode_Minimized) != 0) {
            requestMode(window, FrameMode_Minimized, FrameMonitor_Auto);
        }
        if ((flags & FrameMode_Fullscreen) != 0) {
            // Creation-time fullscreen has no monitor selector to honour (the
            // frame options carry none); a later request on the same window can
            // still move it to the requested monitor.
            requestMode(window, FrameMode_Fullscreen, FrameMonitor_Auto);
        }
        if ((flags & FrameFlag_NoVisible) == 0 && glfwGetWindowAttrib(window, GLFW_VISIBLE) == GLFW_FALSE) {
            glfwShowWindow(window);
        }

        return reinterpret_cast<KNativePointer>(window);
    }

    KInt getFrameX(GLFWwindow* window) {
        int x = 0, y = 0;
        glfwGetWindowPos(window, &x, &y);
        return x;
    }

    KInt getFrameY(GLFWwindow* window) {
        int x = 0, y = 0;
        glfwGetWindowPos(window, &x, &y);
        return y;
    }

    KInt getFrameWidth(GLFWwindow* window) {
        int w = 0, h = 0;
        glfwGetWindowSize(window, &w, &h);
        return w;
    }

    KInt getFrameHeight(GLFWwindow* window) {
        int w = 0, h = 0;
        glfwGetWindowSize(window, &w, &h);
        return h;
    }

    // Calculate physical dimensions from logical size and content scale
    // instead of querying glfwGetFramebufferSize(), which may return stale
    // values during content scale changes (moving window between displays)
    KInt getPhysicalWidth(GLFWwindow* window) {
        int logicalWidth = 0;
        glfwGetWindowSize(window, &logicalWidth, nullptr);
        float xscale = 0.0f, yscale = 0.0f;
        getWindowContentScale(window, &xscale, &yscale);
        return (int)(logicalWidth * xscale);
    }

    KInt getPhysicalHeight(GLFWwindow* window) {
        int logicalHeight = 0;
        glfwGetWindowSize(window, nullptr, &logicalHeight);
        float xscale = 0.0f, yscale = 0.0f;
        getWindowContentScale(window, &xscale, &yscale);
        return (int)(logicalHeight * yscale);
    }

    KFloat getContentScale(GLFWwindow* window) {
        float xscale = 0.0f;
        float yscale = 0.0f;
        getWindowContentScale(window, &xscale, &yscale);
        return yscale;
    }

    bool makeCurrent(GLFWwindow* window) {
#ifdef SKOALA_USE_METAL
        void metalMakeCurrent(GLFWwindow*);
        metalMakeCurrent(window);
#else
        glfwMakeContextCurrent(window);
#endif
        return true;
    }

    void swapBuffers(GLFWwindow* window) {
#ifdef SKOALA_USE_METAL
        void metalSwapBuffers(GLFWwindow*);
        metalSwapBuffers(window);
#else
        glfwSwapBuffers(window);
#endif
    }

    // Windows pending destruction, deferred to avoid crashing on Wayland
    // when destroyed from within an event dispatch callback.
    std::vector<GLFWwindow*> pendingDestroy;

    void closeFrame(GLFWwindow* window) {
        if (!window) return;
        GLFWwindow* current = glfwGetCurrentContext();

        // Hide window immediately so it disappears from screen
        glfwHideWindow(window);

        // Clear user pointer to prevent any further callbacks
        glfwSetWindowUserPointer(window, nullptr);

        // Defer destruction: on Wayland, glfwDestroyWindow cannot be called
        // from within an event dispatch callback (e.g., window_close_callback)
        // because the Wayland dispatch loop still references the surface.
        pendingDestroy.push_back(window);

        // Restore previous context if it wasn't the destroyed window
        if (current != window) {
            glfwMakeContextCurrent(current);
        }
    }

    void destroyPending() {
        for (auto* w : pendingDestroy) {
            glfwDestroyWindow(w);
        }
        pendingDestroy.clear();
    }

    bool checkEvents(GLFWwindow* window, int timeoutUs) {
        if (timeoutUs > 0) {
            glfwWaitEventsTimeout(timeoutUs / 1000000.0);
        } else if (timeoutUs == 0) {
            glfwPollEvents();
        } else {
            glfwWaitEvents();
        }
#ifdef SK_BUILD_FOR_LINUX
        pumpClipboardEvents();
#endif
        // Destroy windows that were deferred during event dispatch callbacks.
        // Must happen after the Wayland event dispatch completes to avoid use-after-free.
        destroyPending();
        return window ? !glfwWindowShouldClose(window) : true;
    }

    void pokeEvents(GLFWwindow* window) {
        glfwPostEmptyEvent();
    }

    char* getClipboard(GLFWwindow* window) {
        auto str = glfwGetClipboardString(window);
        if (!str) return nullptr;
        size_t len = strlen(str);
        char* result = new char[len + 1];
        memcpy(result, str, len + 1);
        return result;
    }

    void setClipboard(GLFWwindow* window, const char* str) {
        glfwSetClipboardString(window, str);
    }

    void setClipboardData(GLFWwindow* window, const void* data, int32_t length, const char* mimeType) {
#ifdef SK_BUILD_FOR_LINUX
        // Store the data (copy it so the caller can free the original)
        clipboardBytes.assign(static_cast<const uint8_t*>(data),
                              static_cast<const uint8_t*>(data) + length);
        clipboardMimeType = mimeType;

        // Try X11 first (works natively or via XWayland bridge).
        // X11 doesn't require a serial. Wayland's wl_data_device_set_selection
        // needs a valid input-event serial which we can't obtain from GLFW,
        // so most compositors silently reject serial=0.
        if (setClipboardX11()) return;
#ifdef KOALA_HAS_WAYLAND
        if (setClipboardWayland()) return;
#endif
#endif
    }

#ifdef KOALA_HAS_WAYLAND
    // --- Wayland clipboard ---

    bool setClipboardWayland() {
        if (!wlDataDeviceManager) initWaylandClipboard();
        if (!wlDataDeviceManager || !wlSeat) return false;

        // Destroy previous source if any
        if (wlDataSource) {
            wl_data_source_destroy(wlDataSource);
            wlDataSource = nullptr;
        }

        wlDataSource = wl_data_device_manager_create_data_source(wlDataDeviceManager);
        if (!wlDataSource) return false;

        wl_data_source_offer(wlDataSource, clipboardMimeType.c_str());
        wl_data_source_add_listener(wlDataSource, &wlDataSourceListener, this);

        struct wl_data_device* device = wl_data_device_manager_get_data_device(wlDataDeviceManager, wlSeat);
        wl_data_device_set_selection(device, wlDataSource, 0);
        wl_display_flush(glfwGetWaylandDisplay());
        return true;
    }

    void initWaylandClipboard() {
        struct wl_display* display = glfwGetWaylandDisplay();
        if (!display) return;

        struct wl_registry* registry = wl_display_get_registry(display);
        wl_registry_add_listener(registry, &wlRegistryListener, this);
        // Roundtrip to receive global announcements
        wl_display_roundtrip(display);
        wl_registry_destroy(registry);
    }

    static void wlRegistryGlobal(void* data, struct wl_registry* registry,
                                  uint32_t name, const char* interface, uint32_t version) {
        GLFWEngine* engine = static_cast<GLFWEngine*>(data);
        if (strcmp(interface, "wl_data_device_manager") == 0) {
            engine->wlDataDeviceManager = static_cast<struct wl_data_device_manager*>(
                wl_registry_bind(registry, name, &wl_data_device_manager_interface, 3));
        } else if (strcmp(interface, "wl_seat") == 0) {
            engine->wlSeat = static_cast<struct wl_seat*>(
                wl_registry_bind(registry, name, &wl_seat_interface, 1));
        }
    }

    static void wlRegistryGlobalRemove(void* data, struct wl_registry* registry, uint32_t name) {}

    static void wlDataSourceTarget(void* data, struct wl_data_source* source,
                                    const char* mime_type) {
        // No action needed — just feedback on accepted mime type
    }

    static void wlDataSourceSend(void* data, struct wl_data_source* source,
                                  const char* mime_type, int32_t fd) {
        GLFWEngine* engine = static_cast<GLFWEngine*>(data);
        // Write the stored bytes to the fd
        const uint8_t* ptr = engine->clipboardBytes.data();
        size_t remaining = engine->clipboardBytes.size();
        while (remaining > 0) {
            ssize_t n = write(fd, ptr, remaining);
            if (n <= 0) break;
            ptr += n;
            remaining -= n;
        }
        close(fd);
    }

    static void wlDataSourceCancelled(void* data, struct wl_data_source* source) {
        GLFWEngine* engine = static_cast<GLFWEngine*>(data);
        engine->clipboardBytes.clear();
        engine->clipboardMimeType.clear();
        if (engine->wlDataSource) {
            wl_data_source_destroy(engine->wlDataSource);
            engine->wlDataSource = nullptr;
        }
    }
#endif // KOALA_HAS_WAYLAND

#ifdef SK_BUILD_FOR_LINUX
    // --- X11 clipboard ---

    bool setClipboardX11() {
        if (!clipboardDisplay) {
            clipboardDisplay = XOpenDisplay(nullptr);
            if (!clipboardDisplay) return false;
            int screen = DefaultScreen(clipboardDisplay);
            clipboardWindow = XCreateSimpleWindow(clipboardDisplay,
                RootWindow(clipboardDisplay, screen), 0, 0, 1, 1, 0, 0, 0);
        }
        Atom clipboard = XInternAtom(clipboardDisplay, "CLIPBOARD", False);
        XSetSelectionOwner(clipboardDisplay, clipboard, clipboardWindow, CurrentTime);
        XFlush(clipboardDisplay);
        return true;
    }

    void pumpClipboardEvents() {
        // Pump Wayland events (data source callbacks dispatched by GLFW's event loop)
        // No extra work needed — wl_data_source send is triggered by compositor via the display fd

        // Pump X11 events
        if (clipboardDisplay && !clipboardBytes.empty()) {
            XEvent event;
            while (XCheckTypedEvent(clipboardDisplay, SelectionRequest, &event)) {
                XSelectionRequestEvent& req = event.xselectionrequest;
                XEvent response = {};
                response.xselection.type = SelectionNotify;
                response.xselection.requestor = req.requestor;
                response.xselection.selection = req.selection;
                response.xselection.target = req.target;
                response.xselection.time = req.time;
                response.xselection.property = None;

                Atom targetsAtom = XInternAtom(clipboardDisplay, "TARGETS", False);
                Atom atomAtom = XInternAtom(clipboardDisplay, "ATOM", False);
                Atom mimeTypeAtom = XInternAtom(clipboardDisplay, clipboardMimeType.c_str(), False);

                if (req.target == targetsAtom) {
                    Atom targets[] = { targetsAtom, mimeTypeAtom };
                    XChangeProperty(clipboardDisplay, req.requestor, req.property,
                        atomAtom, 32, PropModeReplace,
                        reinterpret_cast<unsigned char*>(targets), 2);
                    response.xselection.property = req.property;
                } else if (req.target == mimeTypeAtom) {
                    XChangeProperty(clipboardDisplay, req.requestor, req.property,
                        req.target, 8, PropModeReplace,
                        clipboardBytes.data(), clipboardBytes.size());
                    response.xselection.property = req.property;
                }
                XSendEvent(clipboardDisplay, req.requestor, False, 0, &response);
            }
            while (XCheckTypedEvent(clipboardDisplay, SelectionClear, &event)) {
                clipboardBytes.clear();
                clipboardMimeType.clear();
            }
            XFlush(clipboardDisplay);
        }
    }
#endif

    void requestHaptic(int p1, int p2) {}

    void softKeyboard(bool show) {}

    void setFrameTitle(GLFWwindow* window, const char * title) {
        glfwSetWindowTitle(window, title);
    }

    void focusFrame(GLFWwindow* window) {
        int focused = glfwGetWindowAttrib(window, GLFW_FOCUSED);
        if (focused == GLFW_FALSE) {
            glfwFocusWindow(window);
        }
    }

    void setFrameVisibility(GLFWwindow* window, bool value) {
        if (value) {
            glfwShowWindow(window);
        } else {
            glfwHideWindow(window);
        }
    }

    void commitInput() {}

    void requestMove(GLFWwindow* window, int x, int y) {
        glfwSetWindowPos(window, x, y);
    }

    void startInteractiveMove(GLFWwindow* window) {
        // Platform-specific interactive window move implementation
        // This is called when user starts dragging the window by its title bar
        //
        // On Wayland: Uses koala_glfwStartWaylandWindowDrag which calls libdecor_frame_move
        // On X11 and other platforms: Manual drag tracking with glfwSetWindowPos

        int platform = glfwGetPlatform();

        if (platform == GLFW_PLATFORM_WAYLAND) {
            #ifdef KOALA_HAS_WAYLAND
            koala_glfwStartWaylandWindowDrag(window);
            #endif
        } else {
            // X11 and other platforms: enable manual drag tracking
            RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
            if (peer) {
                peer->dragState.isActive = true;

                // Save the current cursor and set move cursor for visual feedback
                peer->dragState.previousCursor = peer->currentCursor;
                GLFWcursor* moveCursor = GLFWCursorFactory::getCursor(GraphicsCursor::Move);
                glfwSetCursor(window, moveCursor);
                peer->currentCursor = static_cast<void*>(moveCursor);

                // Get cursor position in window-relative coordinates
                double cursorX, cursorY;
                glfwGetCursorPos(window, &cursorX, &cursorY);

                // Get window position in screen coordinates
                int windowX, windowY;
                glfwGetWindowPos(window, &windowX, &windowY);

                // Store cursor position in SCREEN coordinates (not window-relative)
                // This is critical for correct drag delta calculation
                peer->dragState.dragStartX = windowX + cursorX;
                peer->dragState.dragStartY = windowY + cursorY;
                peer->dragState.windowStartX = windowX;
                peer->dragState.windowStartY = windowY;
            }
        }
    }

    void requestAlign(GLFWwindow* window, int placement) {
        int width = 0, height = 0;
        glfwGetWindowSize(window, &width, &height);
        GLFWmonitor* monitor = get_current_monitor(window);
        int screenX;
        int screenY;
        int screenW;
        int screenH;
        glfwGetMonitorWorkarea(monitor, &screenX, &screenY, &screenW, &screenH);
        int titlebarHeight = 0;
#ifdef SK_BUILD_FOR_WIN
        if (glfwGetWindowAttrib(window, GLFW_DECORATED)) {
            titlebarHeight = getWindowTitlebarHeight();
        }
#endif
        switch (placement)
        {
            case FramePlacement_StartTop: {
                moveFrame(window, screenX, screenY + titlebarHeight);
                break;
            }
            case FramePlacement_StartCenter: {
                int centerY = (screenY + screenH - height) / 2 + screenY;
                moveFrame(window, screenX, centerY);
                break;
            }
            case FramePlacement_StartBottom: {
                int bottomY = screenY + screenH - height;
                moveFrame(window, screenX, bottomY);
                break;
            }
            case FramePlacement_CenterTop: {
                int centerX = (screenW - width) / 2 + screenX;
                moveFrame(window, centerX, screenY + titlebarHeight);
                break;
            }
            case FramePlacement_Center: {
                int centerX = (screenW - width) / 2 + screenX;
                int centerY = (screenH - height) / 2 + screenY;
                moveFrame(window, centerX, centerY);
                break;
            }
            case FramePlacement_CenterBottom: {
                int centerX = (screenW - width) / 2 + screenX;
                int bottomY = screenY + screenH - height;
                moveFrame(window, centerX, bottomY);
                break;
            }
            case FramePlacement_EndTop: {
                int endX = screenX + screenW - width;
                moveFrame(window, endX, screenY + titlebarHeight);
                break;
            }
            case FramePlacement_EndCenter: {
                int endX = screenX + screenW - width;
                int centerY = (screenH - height) / 2 + screenY;
                moveFrame(window, endX, centerY);
                break;
            }
            case FramePlacement_EndBottom: {
                int endX = screenX + screenW - width;
                int bottomY = screenY + screenH - height;
                moveFrame(window, endX, bottomY);
                break;
            }
            default:
                break;
        }
    }

    void moveFrame(GLFWwindow* window, int x, int y) {
        int currentX, currentY;
        glfwGetWindowPos(window, &currentX, &currentY);
        if (x == currentX && y == currentY) return;
        glfwSetWindowPos(window, x, y);
    }

    void requestResize(GLFWwindow* window, int width, int height) {
        glfwSetWindowSize(window, width, height);
    }

    void requestMode(GLFWwindow* window, int mode, int selection) {
        int x, y, width = 0, height = 0;
        glfwGetWindowPos(window, &x, &y);
        glfwGetWindowSize(window, &width, &height);
        switch (mode)
        {
            case FrameMode_Float: {
                if (is_fullscreen(window)) {
                    switch_fullscreen(window, recordState, FrameMonitor_Auto);
                } else if (recordState.mode != FrameMode_Float) {
                    glfwRestoreWindow(window);
                }
                break;
            }
            case FrameMode_Maximized: {
                if (is_fullscreen(window)) {
                    switch_fullscreen(window, recordState, FrameMonitor_Auto);
                }
                if (recordState.mode != FrameMode_Maximized) {
                    glfwMaximizeWindow(window);
                }
                break;
            }
            case FrameMode_Minimized: {
                if (is_fullscreen(window)) {
                    switch_fullscreen(window, recordState, FrameMonitor_Auto);
                }
                if (recordState.mode != FrameMode_Minimized) {
                    glfwIconifyWindow(window);
                }
                break;
            }
            case FrameMode_Fullscreen: {
                GLFWmonitor* current = glfwGetWindowMonitor(window);
                if (current == NULL) {
                    switch_fullscreen(window, recordState, selection);
                } else {
                    // Already fullscreen: a request naming another monitor moves
                    // the window between screens rather than being swallowed —
                    // that is how a deck already on screen one gets to screen
                    // two without leaving fullscreen first.
                    GLFWmonitor* target = resolve_monitor(window, selection);
                    if (target != NULL && target != current) {
                        fullscreen_on(window, target);
                    }
                }
                break;
            }

            default:
                break;
        }
        recordState.mode = mode;
    }

    void setCursor(GLFWwindow* window, GraphicsCursor cursor) {
        GLFWcursor* glfwCursor = GLFWCursorFactory::getCursor(cursor);
        glfwSetCursor(window, glfwCursor);
        RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
        if (peer) {
            peer->currentCursor = static_cast<void*>(glfwCursor);
        }
    }

#ifdef SK_BUILD_FOR_LINUX
    // Shared clipboard data
    std::vector<uint8_t> clipboardBytes;
    std::string clipboardMimeType;
    // X11 clipboard state (separate connection to avoid interfering with GLFW)
    Display* clipboardDisplay = nullptr;
    ::Window clipboardWindow = None;
#ifdef KOALA_HAS_WAYLAND
    // Wayland clipboard state
    struct wl_data_device_manager* wlDataDeviceManager = nullptr;
    struct wl_seat* wlSeat = nullptr;
    struct wl_data_source* wlDataSource = nullptr;
    // Wayland listeners (static — referenced by address, must outlive engine)
    static const struct wl_registry_listener wlRegistryListener;
    static const struct wl_data_source_listener wlDataSourceListener;
#endif
#endif
};


static GLFWEngine* theEngine = nullptr;

#ifdef KOALA_HAS_WAYLAND
const struct wl_registry_listener GLFWEngine::wlRegistryListener = {
    GLFWEngine::wlRegistryGlobal,
    GLFWEngine::wlRegistryGlobalRemove,
};

const struct wl_data_source_listener GLFWEngine::wlDataSourceListener = {
    GLFWEngine::wlDataSourceTarget,
    GLFWEngine::wlDataSourceSend,
    GLFWEngine::wlDataSourceCancelled,
};
#endif

static KNativePointer get_frame(void* enginePtr, RedrawerPeerBase* peerPtr, int width, int height, int flags, int placement, int x, int y) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    return engine->getFrame(peerPtr, width, height, flags, placement, x, y);
}

static int get_frame_x(void* enginePtr, void* context) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->getFrameX(window);
}

static int get_frame_y(void* enginePtr, void* context) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->getFrameY(window);
}

static int get_frame_width(void* enginePtr, void* context) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->getFrameWidth(window);
}

static int get_frame_height(void* enginePtr, void* context) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->getFrameHeight(window);
}

static int get_physical_width(void* enginePtr, void* context) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->getPhysicalWidth(window);
}

static int get_physical_height(void* enginePtr, void* context) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->getPhysicalHeight(window);
}

static float get_content_scale(void* enginePtr, void* context) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->getContentScale(window);
}

static bool make_current(void* enginePtr, void* context) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->makeCurrent(window);
}

static void swap_buffers(void* enginePtr, void* context) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    engine->swapBuffers(window);
}

static bool check_events(RedrawerPeerBase* peer, void* context, int timeoutUs) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(peer->engine);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->checkEvents(window, timeoutUs);
}

static void poke_events(RedrawerPeerBase* peer, void* context) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(peer->engine);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    engine->pokeEvents(window);
}

static void request_haptic(void* enginePtr, int p1, int p2) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    return engine->requestHaptic(p1, p2);
}

static void soft_keyboard(void* enginePtr, bool show) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    return engine->softKeyboard(show);
}

static void set_frame_title(void* enginePtr, void* context, const char *title) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->setFrameTitle(window, title);
}

static void commit_input(void* enginePtr) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    return engine->commitInput();
}

static void send_request(void* enginePtr, void* context, KInt type, KInt data1, KInt data2) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    switch (type)
    {
        case FrameRequests_Align: {
            engine->requestAlign(window, data1);
            break;
        }
        case FrameRequests_Move: {
            engine->requestMove(window, data1, data2);
            break;
        }
        case FrameRequests_Resize: {
            engine->requestResize(window, data1, data2);
            RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(glfwGetWindowUserPointer(window));
            if (peer) {
                // Query the actual current content scale for programmatic resize
                float xscale = 0.0f, yscale = 0.0f;
                getWindowContentScale(window, &xscale, &yscale);
                peer->callOnResize(data1, data2, xscale);
            }
            break;
        }
        case FrameRequests_Mode: {
            // data2 is the FrameMonitor selector — ignored by the non-fullscreen
            // modes, which always leave fullscreen onto the window's own monitor.
            engine->requestMode(window, data1, data2);
            break;
        }
        case FrameRequests_Focus: {
            engine->focusFrame(window);
            break;
        }
        case FrameRequests_Visible: {
            engine->setFrameVisibility(window, data1);
            break;
        }
        case FrameRequests_InteractiveMove: {
            engine->startInteractiveMove(window);
            break;
        }
        default:
            break;
        }
}

static void set_cursor(void* enginePtr, void* context, GraphicsCursor cursor) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->setCursor(window, cursor);
}

static void set_window_icon(void* enginePtr, void* context, void* pixelsPtr, int width, int height) {
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    if (!window || !pixelsPtr || width <= 0 || height <= 0) return;
    GLFWimage image;
    image.width = width;
    image.height = height;
    image.pixels = reinterpret_cast<unsigned char*>(pixelsPtr);
    glfwSetWindowIcon(window, 1, &image);
}

static char* get_clipboard(void* enginePtr, void* context) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->getClipboard(window);
}

static void set_clipboard(void* enginePtr, void* context, const char* str) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->setClipboard(window, str);
}

static void set_clipboard_data(void* enginePtr, void* context, const void* data, int32_t length, const char* mimeType) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->setClipboardData(window, data, length, mimeType);
}

static void close_frame(void* enginePtr, void* context) {
    GLFWEngine* engine = reinterpret_cast<GLFWEngine*>(enginePtr);
    GLFWwindow* window = reinterpret_cast<GLFWwindow*>(context);
    return engine->closeFrame(window);
}

static void get_global_pointer(void* enginePtr, KInt* pointer) {
    globalPointer(pointer[0], pointer[1]);
}

RedrawerPeerBase* glfwPeerFactory() {
    RedrawerPeerBase* peer = new RedrawerPeerBase();
    if (theEngine == nullptr) {
        theEngine = new GLFWEngine();
    }
    peer->initerCb = 0;
    peer->engine = theEngine;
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
    peer->setWindowIcon = set_window_icon;
    peer->closeFrame = close_frame;
    peer->getGlobalPointer = get_global_pointer;
    peer->readFromClipboard = get_clipboard;
    peer->writeToClipboard = set_clipboard;
    peer->writeClipboardData = set_clipboard_data;
    peer->isHeadless = nullptr;

    return peer;
}


peerFactory_t getSystemPeerFactory() {
    return glfwPeerFactory;
}
