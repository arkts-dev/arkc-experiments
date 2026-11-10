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

#include "graphics/android/engine.h"
#include "graphics/android/AccessibilityTreeHost.h"

#include "AndroidOut.h"
#include "AssetLoader.h"

#include <game-activity/native_app_glue/android_native_app_glue.h>
#include <game-activity/GameActivity.h>
#include <android/keycodes.h>
#include <android/log.h>

#include <EGL/egl.h>
#include <jni.h>

#include <dlfcn.h>
#include <fcntl.h>
#include <unistd.h>
#include <algorithm>
#include <cstdlib>
#include <cstring>

// Platform context passed to StartApplication and forwarded to ArkTS.
struct ForeignContext {
    void* environment;   // JavaVM* on Android, nullptr on other platforms
    void* appContext;    // jobject Activity on Android, nullptr on other platforms
};

static char sAppEntry[256] = {0};

static const char* getAppEntry(struct android_app* pApp) {
    if (sAppEntry[0] != 0)
        return sAppEntry;

    JNIEnv* env;
    pApp->activity->vm->AttachCurrentThread(&env, NULL);

    jobject activity = pApp->activity->javaGameActivity;
    jclass activityClass = env->GetObjectClass(activity);

    // getPackageManager
    jmethodID getPM = env->GetMethodID(activityClass, "getPackageManager",
                                       "()Landroid/content/pm/PackageManager;");
    jobject pm = env->CallObjectMethod(activity, getPM);

    // getComponentName
    jmethodID getCN = env->GetMethodID(activityClass, "getComponentName",
                                       "()Landroid/content/ComponentName;");
    jobject cn = env->CallObjectMethod(activity, getCN);

    // PackageManager.getActivityInfo(ComponentName, GET_META_DATA)
    jclass pmClass = env->GetObjectClass(pm);
    jmethodID getAI = env->GetMethodID(pmClass, "getActivityInfo",
                                       "(Landroid/content/ComponentName;I)Landroid/content/pm/ActivityInfo;");
    jobject ai = env->CallObjectMethod(pm, getAI, cn, 128);  // GET_META_DATA

    if (ai) {
        jclass aiClass = env->GetObjectClass(ai);
        jfieldID mdField = env->GetFieldID(aiClass, "metaData", "Landroid/os/Bundle;");
        jobject metaData = env->GetObjectField(ai, mdField);

        if (metaData) {
            jclass bundleClass = env->GetObjectClass(metaData);
            jmethodID getStr = env->GetMethodID(bundleClass, "getString",
                                                "(Ljava/lang/String;)Ljava/lang/String;");
            jstring entryStr = (jstring)env->CallObjectMethod(
                metaData, getStr, env->NewStringUTF("arkui3.app.entry"));
            if (entryStr) {
                const char* utf = env->GetStringUTFChars(entryStr, NULL);
                if (utf) {
                    strncpy(sAppEntry, utf, sizeof(sAppEntry) - 1);
                    sAppEntry[sizeof(sAppEntry) - 1] = '\0';
                    env->ReleaseStringUTFChars(entryStr, utf);
                }
                env->DeleteLocalRef(entryStr);
            }
            env->DeleteLocalRef(metaData);
        }
        env->DeleteLocalRef(ai);
    }

    env->DeleteLocalRef(cn);
    env->DeleteLocalRef(pm);
    pApp->activity->vm->DetachCurrentThread();

    // Fallback if meta-data not set
    if (sAppEntry[0] == '\0') {
        strncpy(sAppEntry, "arktsx.ui.demo.main.DemoLauncher", sizeof(sAppEntry) - 1);
        sAppEntry[sizeof(sAppEntry) - 1] = '\0';
    }

    return sAppEntry;
}

using KInt = int;

extern "C" {
KInt LoadVirtualMachine(const char* bootFiles, const char* anFiles, const char* userFilesDir, const char* appLibPath, void** vmInstanceOut);
KInt StartApplication(const char* className, const char* funcName, int width, int height, ForeignContext* foreignContext);
KInt EnterApplication(const char* className, const char* funcName);
KInt StopApplication(const char* className, const char* funcName);
void SetDebugLogPath(const char* path) {
    // Redirect native stderr (fprintf from the interop runtime, e.g.
    // InteropLogFatal) into the debug log file: app stderr goes to
    // /dev/null otherwise, losing fatal diagnostics. O_APPEND keeps the
    // writes from main.cpp's own FILE* on the same file coherent.
    int fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd >= 0) {
        dup2(fd, 1);
        dup2(fd, 2);
        if (fd != 1 && fd != 2) close(fd);
        dprintf(2, "=== stdio redirected to this file ===\n");
    }
}

float getDensity(android_app* pApp) {
    float density = AConfiguration_getDensity(pApp->config) * (1.0f / (float)ACONFIGURATION_DENSITY_MEDIUM);
    if (!density) {
        density = 1.0f / (float)ACONFIGURATION_DENSITY_MEDIUM;
    }
    return density;
}

std::pair<int, int> getScaledCoords(float x, float y) {
    float scale = getEngine().getContentScale();
    if (scale <= 0.0f || std::isinf(scale) || std::isnan(scale)) {
        scale = 1.0f;
    }
    int scaledX = static_cast<int>(x / scale);
    int scaledY = static_cast<int>(y / scale);

    return { scaledX, scaledY };
}

static void callJavaVoidMethod(android_app* app, const char* methodName, const char* signature, jboolean arg = JNI_FALSE, bool hasArg = false) {
    JNIEnv* env;
    app->activity->vm->AttachCurrentThread(&env, NULL);
    jobject activity = app->activity->javaGameActivity;
    jclass activityClass = env->GetObjectClass(activity);

    // Clear any pending exception from previous JNI calls on this thread
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
    }

    jmethodID method = env->GetMethodID(activityClass, methodName, signature);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        method = nullptr;
    }
    if (method) {
        if (hasArg) {
            env->CallVoidMethod(activity, method, arg);
        } else {
            env->CallVoidMethod(activity, method);
        }
        if (env->ExceptionCheck()) {
            env->ExceptionClear();
        }
    } else {
        aout << "callJavaVoidMethod: FAILED to find method " << methodName << " with signature " << signature << std::endl;
    }
    app->activity->vm->DetachCurrentThread();
}

/** Variant for int arguments (e.g. sendAccessibilityEvent). */
static void callJavaVoidMethodInt(android_app* app, const char* methodName, const char* signature, jint arg) {
    JNIEnv* env;
    app->activity->vm->AttachCurrentThread(&env, NULL);
    jobject activity = app->activity->javaGameActivity;
    jclass activityClass = env->GetObjectClass(activity);
    if (env->ExceptionCheck()) env->ExceptionClear();

    jmethodID method = env->GetMethodID(activityClass, methodName, signature);
    if (env->ExceptionCheck()) { env->ExceptionClear(); method = nullptr; }
    if (method) {
        env->CallVoidMethod(activity, method, arg);
        if (env->ExceptionCheck()) env->ExceptionClear();
    } else {
        aout << "callJavaVoidMethodInt: FAILED to find method " << methodName << " with signature " << signature << std::endl;
    }
    app->activity->vm->DetachCurrentThread();
}

static void softKeyboardCallback(void* androidApp, bool show) {
    aout << "softKeyboardCallback: show=" << show << std::endl;
    android_app* app = static_cast<android_app*>(androidApp);
    callJavaVoidMethod(app, "keyboard", "(Z)V", show ? JNI_TRUE : JNI_FALSE, true);
}

static void lockOrientationCallback(void* androidApp, bool locked) {
    android_app* app = static_cast<android_app*>(androidApp);
    callJavaVoidMethod(app, "lockOrientation", "(Z)V", locked ? JNI_TRUE : JNI_FALSE, true);
}

/**
 * Verify the a11y delegate is set up on canvasView.
 *
 * The Arkui3Activity's onCreate() already sets up the accessibility delegate
 * on the SurfaceView. This function is a deferred verification gate — it's
 * called on the first accessibility event. If the delegate is already set
 * (normal case), this is a quick no-op check.
 */
static void ensureAccessibilityProvider(android_app* app) {
    static bool initialized = false;
    if (initialized) return;

    JNIEnv* env;
    app->activity->vm->AttachCurrentThread(&env, NULL);

    jobject activity = app->activity->javaGameActivity;
    jclass activityClass = env->GetObjectClass(activity);

    // Access private canvasView field
    jfieldID cvField = env->GetFieldID(activityClass, "canvasView",
                                       "Landroid/view/SurfaceView;");
    if (!cvField) {
        __android_log_print(ANDROID_LOG_WARN, "KOALA",
            "a11y: canvasView field not found (delegate set in onCreate?)");
        app->activity->vm->DetachCurrentThread();
        initialized = true;
        return;
    }
    jobject canvasView = env->GetObjectField(activity, cvField);
    if (!canvasView) {
        __android_log_print(ANDROID_LOG_WARN, "KOALA", "a11y: canvasView is null");
        app->activity->vm->DetachCurrentThread();
        initialized = true;
        return;
    }

    // Verify delegate is already set by onCreate
    jclass viewClass = env->FindClass("android/view/View");
    jmethodID getDel = env->GetMethodID(viewClass, "getAccessibilityDelegate",
        "()Landroid/view/View$AccessibilityDelegate;");
    jobject existingDelegate = env->CallObjectMethod(canvasView, getDel);

    if (existingDelegate) {
        __android_log_print(ANDROID_LOG_INFO, "KOALA",
            "a11y: delegate already present on canvasView ✓");
        env->DeleteLocalRef(existingDelegate);
    } else {
        // Late setup fallback (shouldn't normally happen)
        __android_log_print(ANDROID_LOG_WARN, "KOALA",
            "a11y: delegate not set — applying fallback on canvasView");

        jmethodID getClassLoader = env->GetMethodID(activityClass, "getClassLoader",
            "()Ljava/lang/ClassLoader;");
        jobject classLoader = env->CallObjectMethod(activity, getClassLoader);
        jclass classLoaderClass = env->FindClass("java/lang/ClassLoader");
        jmethodID loadClass = env->GetMethodID(classLoaderClass, "loadClass",
            "(Ljava/lang/String;)Ljava/lang/Class;");

        jstring delegateClassName = env->NewStringUTF("com.arkui3.core.A11yDelegate");
        jclass delegateClass = (jclass)env->CallObjectMethod(classLoader, loadClass, delegateClassName);
        env->DeleteLocalRef(delegateClassName);

        if (delegateClass && !env->ExceptionCheck()) {
            jmethodID delegateCtor = env->GetMethodID(delegateClass, "<init>",
                "(Landroid/view/View;)V");
            jobject delegate = env->NewObject(delegateClass, delegateCtor, canvasView);

            jmethodID setDel = env->GetMethodID(viewClass, "setAccessibilityDelegate",
                "(Landroid/view/View$AccessibilityDelegate;)V");
            if (setDel) {
                env->CallVoidMethod(canvasView, setDel, delegate);
                __android_log_print(ANDROID_LOG_INFO, "KOALA",
                    "a11y: fallback delegate applied on canvasView ✓");
            }
            env->DeleteLocalRef(delegate);
        } else {
            env->ExceptionClear();
        }
    }

    env->DeleteLocalRef(canvasView);

    if (env->ExceptionCheck()) {
        env->ExceptionDescribe();
        env->ExceptionClear();
    }

    app->activity->vm->DetachCurrentThread();
    initialized = true;
}

static void accessibilityEventCallback(void* androidApp, int eventType) {
    aout << "accessibilityEventCallback: eventType=" << eventType << " app=" << androidApp << std::endl;
    android_app* app = static_cast<android_app*>(androidApp);
    ensureAccessibilityProvider(app);
    callJavaVoidMethodInt(app, "sendAccessibilityEvent", "(I)V", eventType);
}

static void exitAppCallback(void* androidApp, int code) {
    android_app* app = static_cast<android_app*>(androidApp);
    StopApplication(getAppEntry(app), "stop");
    getEngine().deinit();
    GameActivity_finish(app->activity);
}

static void commitInputCallback(void* androidApp) {
    android_app* app = static_cast<android_app*>(androidApp);
    callJavaVoidMethod(app, "commitInput", "()V");
}

static char* readClipboardCallback(void* androidApp) {
    android_app* app = static_cast<android_app*>(androidApp);
    JNIEnv* env;
    app->activity->vm->AttachCurrentThread(&env, NULL);

    jobject activity = app->activity->javaGameActivity;
    jclass activityClass = env->GetObjectClass(activity);
    jmethodID method = env->GetMethodID(activityClass, "readClipboard", "()Ljava/lang/String;");
    char* result = nullptr;
    if (method) {
        jstring jstr = (jstring)env->CallObjectMethod(activity, method);
        if (jstr) {
            const char* utf = env->GetStringUTFChars(jstr, nullptr);
            if (utf) {
                size_t len = strlen(utf);
                result = new char[len + 1];
                memcpy(result, utf, len + 1);
                env->ReleaseStringUTFChars(jstr, utf);
            }
            env->DeleteLocalRef(jstr);
        }
    }
    app->activity->vm->DetachCurrentThread();
    return result;
}

static void writeClipboardCallback(void* androidApp, const char* text) {
    android_app* app = static_cast<android_app*>(androidApp);
    JNIEnv* env;
    app->activity->vm->AttachCurrentThread(&env, NULL);

    jobject activity = app->activity->javaGameActivity;
    jclass activityClass = env->GetObjectClass(activity);
    jmethodID method = env->GetMethodID(activityClass, "writeClipboard", "(Ljava/lang/String;)V");
    if (method) {
        jstring jstr = env->NewStringUTF(text ? text : "");
        env->CallVoidMethod(activity, method, jstr);
        env->DeleteLocalRef(jstr);
    }
    app->activity->vm->DetachCurrentThread();
}

void handle_cmd(android_app *pApp, int32_t cmd) {
    switch (cmd) {
        case APP_CMD_INIT_WINDOW: {
            int32_t width = ANativeWindow_getWidth(pApp->window);
            int32_t height = ANativeWindow_getHeight(pApp->window);
            getEngine().initEGLContext(pApp->window, width, height, 0, 0);
            getEngine().setContentScale(getDensity(pApp));
            getEngine().setSoftKeyboardCallback(softKeyboardCallback, pApp);
            getEngine().setCommitInputCallback(commitInputCallback, pApp);
            getEngine().setClipboardCallbacks(readClipboardCallback, writeClipboardCallback);
            getEngine().setExitAppCallback(exitAppCallback, pApp);
            getEngine().setOrientationLockCallback(lockOrientationCallback, pApp);
            getEngine().setAccessibilityEventCallback(accessibilityEventCallback, pApp);
            pApp->userData = pApp->window;
            break;
        }
        case APP_CMD_TERM_WINDOW:
            getEngine().destroySurface();
            break;
        case APP_CMD_PAUSE:
            getEngine().pushEvent(Engine::Event(Engine::Kind::PAUSE));
            break;
        case APP_CMD_RESUME:
            getEngine().pushEvent(Engine::Event(Engine::Kind::RESUME));
            break;
        // Window focus transitions — delivered as Focus/Unfocus frame events
        // (onFocusGain/onFocusLost on the koala side). LOST_FOCUS arrives
        // before PAUSE on backgrounding and the android_main loop drains the
        // queue right after each command, so Unfocus reaches the app before
        // the loop parks on the paused poll.
        case APP_CMD_GAINED_FOCUS:
            getEngine().pushEvent(Engine::Event(Engine::Kind::FOCUS));
            break;
        case APP_CMD_LOST_FOCUS:
            getEngine().pushEvent(Engine::Event(Engine::Kind::UNFOCUS));
            break;
        case APP_CMD_TOUCH_EVENT:
            aout << "Touch event!";
            break;
        case APP_CMD_CONTENT_RECT_CHANGED:
        case APP_CMD_CONFIG_CHANGED:
        case APP_CMD_WINDOW_RESIZED:
            if (pApp->window) {
                getEngine().resizeSurface(ANativeWindow_getWidth(pApp->window), ANativeWindow_getHeight(pApp->window));
            }
            break;
        default:
            break;
    }
}

static void fill_scaled_coordinates(GameActivityMotionEvent* event, int* xOut, int* yOut, int maxCount) {
    int count = std::min(static_cast<int>(event->pointerCount), maxCount);
    for (int i = 0; i < count; ++i) {
        auto pointer = &event->pointers[i];
        float x = GameActivityPointerAxes_getX(pointer);
        float y = GameActivityPointerAxes_getY(pointer);
        auto [scaledX, scaledY] = getScaledCoords(x, y);
        xOut[i] = scaledX;
        yOut[i] = scaledY;
    }
}

void handle_event(GameActivityMotionEvent* event) {
    int32_t action = event->action;
    int32_t action_masked = action & AMOTION_EVENT_ACTION_MASK;

    // Maximum pointers supported by Engine structures
    const int MAX_POINTERS = 10;
    int x[MAX_POINTERS];
    int y[MAX_POINTERS];
    int count = std::min(static_cast<int>(event->pointerCount), MAX_POINTERS);

    fill_scaled_coordinates(event, x, y, MAX_POINTERS);

    switch (action_masked) {
        case AMOTION_EVENT_ACTION_DOWN:
        case AMOTION_EVENT_ACTION_POINTER_DOWN:
        case AMOTION_EVENT_ACTION_HOVER_ENTER: {  // API 36 emulator sends hover events as tap
            Engine::TapEvent tapEvent;
            tapEvent.count = count;
            for (int i = 0; i < count; ++i) {
                tapEvent.x[i] = x[i];
                tapEvent.y[i] = y[i];
            }
            tapEvent.target = 0;
            tapEvent.button = 0;
            tapEvent.isDown = true;
            getEngine().pushEvent(std::move(tapEvent));
        } break;

        case AMOTION_EVENT_ACTION_UP:
        case AMOTION_EVENT_ACTION_POINTER_UP:
        case AMOTION_EVENT_ACTION_HOVER_EXIT: {  // API 36 emulator sends hover events as tap
            Engine::TapEvent tapEvent;
            tapEvent.count = count;
            for (int i = 0; i < count; ++i) {
                tapEvent.x[i] = x[i];
                tapEvent.y[i] = y[i];
            }
            tapEvent.target = 0;
            tapEvent.button = 0;
            tapEvent.isDown = false;
            getEngine().pushEvent(std::move(tapEvent));
        } break;

        case AMOTION_EVENT_ACTION_MOVE:
        case AMOTION_EVENT_ACTION_CANCEL: {
            Engine::MoveEvent moveEvent;
            moveEvent.count = count;
            for (int i = 0; i < count; ++i) {
                moveEvent.x[i] = x[i];
                moveEvent.y[i] = y[i];
            }
            moveEvent.target = 0;
            getEngine().pushEvent(std::move(moveEvent));
        } break;

        default:
            break;
    }
}

void handle_key_event(GameActivityKeyEvent* event) {
    int32_t action = event->action;
    int32_t keyCode = event->keyCode;
    int32_t metaState = event->metaState;

    switch (action) {
        case AKEY_EVENT_ACTION_DOWN:
            getEngine().pushEvent(Engine::KeyEvent{keyCode, 0, metaState, true});
            break;
        case AKEY_EVENT_ACTION_UP:
            getEngine().pushEvent(Engine::KeyEvent{keyCode, 0, metaState, false});
            break;
        default:
            break;
    }
}

bool motion_event_filter_func(const GameActivityMotionEvent *motionEvent) {
    auto sourceClass = motionEvent->source & AINPUT_SOURCE_CLASS_MASK;
    return (sourceClass == AINPUT_SOURCE_CLASS_POINTER ||
            sourceClass == AINPUT_SOURCE_CLASS_JOYSTICK);
}

bool key_event_filter_func(const GameActivityKeyEvent* keyEvent) {
    return true;
}

void text_input_func(void *context, const struct GameTextInputState *state)
{
    // No longer used — text input is handled via InputProxy/NativeInputConnection.
}

bool onEditorAction(GameActivity* activity, int action) {
    // Enter key from IME editor action — forward as key event.
    getEngine().pushEvent(Engine::KeyEvent{AKEYCODE_ENTER, 0, 0, 1 });
    getEngine().pushEvent(Engine::KeyEvent{AKEYCODE_ENTER, 0, 0, 0 });
    return true;
}

void onWindowInsetsChanged(GameActivity* activity) {
    ARect insets;
    GameActivity_getWindowInsets(activity, GameCommonInsetsType::GAMECOMMON_INSETS_TYPE_IME, &insets);
    int kbInset = insets.bottom;
    auto& engine = getEngine();
    aout << "onWindowInsetsChanged: IME bottom=" << kbInset
         << " current keyboardBottomInset=" << engine.keyboardBottomInset << std::endl;
    if (engine.keyboardBottomInset != kbInset) {
        engine.keyboardBottomInset = kbInset;
        // Resize triggers RedrawerData recreation with updated canvas translate
        engine.pushEvent(Engine::ResizeEvent{engine.getFrameWidth(), engine.getFrameHeight()});
    }
}

// --- InputProxy JNI bridge ---

static std::string toStdString(JNIEnv *env, jstring jStr) {
    if (!jStr)
        return "";

    const jclass stringClass = env->GetObjectClass(jStr);
    const jmethodID getBytes = env->GetMethodID(stringClass, "getBytes", "(Ljava/lang/String;)[B");
    const jbyteArray bytes = (jbyteArray) env->CallObjectMethod(jStr, getBytes, env->NewStringUTF("UTF-8"));

    size_t length = (size_t) env->GetArrayLength(bytes);
    jbyte* pBytes = env->GetByteArrayElements(bytes, NULL);

    std::string ret = std::string((char *)pBytes, length);
    env->ReleaseByteArrayElements(bytes, pBytes, JNI_ABORT);

    env->DeleteLocalRef(bytes);
    env->DeleteLocalRef(stringClass);
    return ret;
}

// InputProxy.sendType: called from NativeInputConnection for composing/commit text.
// type: 0 = Composing, 1 = Commit
extern "C" JNIEXPORT void JNICALL Java_com_arkui3_core_InputProxy_sendType(
        JNIEnv* env, jobject obj, jint type, jint cursor_start, jstring characters) {
    auto& engine = getEngine();
    Engine::TextEvent e;
    e.text = toStdString(env, characters);
    e.startSelection = cursor_start;
    e.endSelection = -1;
    e.isCommit = (type == 1);  // 0 = Composing, 1 = Commit
    engine.pushEvent(std::move(e));
}

// InputProxy.sendKey: called from NativeInputConnection for key events.
// action: KeyEvent.ACTION_DOWN = 0, KeyEvent.ACTION_UP = 1
extern "C" JNIEXPORT void JNICALL Java_com_arkui3_core_InputProxy_sendKey(
        JNIEnv* env, jobject obj, jint key, jint modifiers, jint action) {
    auto& engine = getEngine();
    bool isDown = (action != AKEY_EVENT_ACTION_UP);  // ACTION_UP = 1
    engine.pushEvent(Engine::KeyEvent{static_cast<int>(key), 0, static_cast<int>(modifiers), isDown});
}

void android_main(struct android_app *pApp) {
    const char* appEntry = getAppEntry(pApp);
    aout << "Welcome to android_main, arkts entry: " << appEntry << std::endl;
    pApp->onAppCmd = handle_cmd;
    pApp->activity->callbacks->onEditorAction = onEditorAction;
    pApp->activity->callbacks->onWindowInsetsChanged = onWindowInsetsChanged;

    android_app_set_motion_event_filter(pApp, motion_event_filter_func);
    android_app_set_key_event_filter(pApp, key_event_filter_func);

    auto am = pApp->activity->assetManager;
    std::string const filesDir = pApp->activity->internalDataPath;

    auto const abcFiles = copyFilesFromAssetsDirectory(am, "abc", filesDir);
    auto const resFiles = copyFilesFromAssetsDirectory(am, "res", filesDir);
    auto const assetsOk = copyAssetsFromManifest(am, filesDir);
    aout << "copyAssetsFromManifest result: " << (assetsOk ? "true" : "false") << std::endl;
    (void) resFiles;
    (void) assetsOk;

    // Set asset root so the ArkTS DataLoader can resolve asset:// URLs
    setenv("ARKUI3_ASSETS_DIR", filesDir.c_str(), 1);

    do {
        bool done = false;
        bool firstPoll = true;
        while (!done) {
            // Only block on the first poll when paused. After waking, use
            // timeout=0 to drain remaining events so EnterApplication runs.
            int timeout = (getEngine().paused && firstPoll) ? -1 : 0;
            firstPoll = false;
            int events;
            android_poll_source *pSource;

            int const result = ALooper_pollOnce(timeout, nullptr, &events, reinterpret_cast<void**>(&pSource));
            switch (result) {
                case ALOOPER_POLL_TIMEOUT:
                    [[clang::fallthrough]];
                case ALOOPER_POLL_WAKE:
                    // No events occurred before the timeout or explicit wake. Stop checking for events.
                    done = true;
                    break;
                case ALOOPER_EVENT_ERROR:
                    aout << "ALooper_pollOnce returned an error" << std::endl;
                    break;
                case ALOOPER_POLL_CALLBACK:
                    break;
                default:
                    if (pSource) {
                        pSource->process(pApp, pSource);
                    }
            }
        }

        android_input_buffer* buffer = android_app_swap_input_buffers(pApp);
        if (buffer) {
            for (int i = 0; i < buffer->motionEventsCount; ++i) {
                handle_event(&buffer->motionEvents[i]);
            }

            for (int i = 0; i < buffer->keyEventsCount; ++i) {
                handle_key_event(&buffer->keyEvents[i]);
            }

            android_app_clear_motion_events(buffer);
            android_app_clear_key_events(buffer);
        }

        if (pApp->textInputState) {
            pApp->textInputState = 0;
        }

        static bool init = false;
        int const result = init && EnterApplication(appEntry, "enter");

        if (pApp->userData && !init) {
             std::string bootPaths;
             for (auto abc: abcFiles) {
                 if (abc.size() >= 4 && abc.substr(abc.size() - 4) == ".abc") {
                     bootPaths += abc + ":";
                 }
             }
             if (!bootPaths.empty()) bootPaths.pop_back();

             // Debug logging to file (logcat is encrypted on HarmonyOS)
             std::string dbgPath = std::string(pApp->activity->internalDataPath) + "/arkui3_debug.log";
             FILE* dbg = fopen(dbgPath.c_str(), "w");
             if (dbg) {
                 fprintf(dbg, "=== arkui3 launch ===\n");
                 fprintf(dbg, "BOOT PATH: %s\n", bootPaths.c_str());
                 fprintf(dbg, "abcFiles count: %zu (filtered to .abc)\n", abcFiles.size());
                 fflush(dbg);
             }

             // Native modules (.so) are in internal storage alongside .abc files,
             // not in the APK's nativeLibDir (which only has libarkruntime.so).
             std::string const filesDir = pApp->activity->internalDataPath;
             if (dbg) {
                 fprintf(dbg, "NATIVE LIB DIR: %s\n", filesDir.c_str());
                 fflush(dbg);
             }

             SetDebugLogPath(dbgPath.c_str());
             int const loaded = LoadVirtualMachine(bootPaths.c_str(), "", "", filesDir.c_str(), nullptr);
             if (dbg) {
                 fprintf(dbg, "VM LOAD: %d\n", loaded);
                 fflush(dbg);
             }

             JNIEnv* env;
             pApp->activity->vm->AttachCurrentThread(&env, NULL);

            // NewGlobalRef: keeps the Activity reference alive after
             // DetachCurrentThread invalidates local JNI references.
             jobject activityGlobal = env->NewGlobalRef(pApp->activity->javaGameActivity);
             ForeignContext foreignContext = {
                 pApp->activity->vm,
                 activityGlobal
             };
             pApp->activity->vm->DetachCurrentThread();

             int const started = loaded == 0 && StartApplication(
                 appEntry, "start", ANativeWindow_getWidth(pApp->window), ANativeWindow_getHeight(pApp->window),
                 &foreignContext
             );
             if (dbg) {
                 fprintf(dbg, "APP START: %d (w=%d h=%d)\n", started,
                     ANativeWindow_getWidth(pApp->window), ANativeWindow_getHeight(pApp->window));
                 fclose(dbg);
             }
             if (loaded == 0) {
                 init = true;
             }
        }
    } while (!pApp->destroyRequested);
}

// ─── AccessibilityNodeProvider JNI ─────────────────────────────────────────
//
// These bridge the Kotlin Arkui3AccessibilityProvider to the native
// AccessibilityTreeHost cache. The host is queried via a11y_get_host()
// which is thread-safe (mutex-protected node map).

static AccessibilityTreeHost* a11yProviderHost() {
    return a11y_get_host("arkui3-main");
}

extern "C" JNIEXPORT jint JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yGetNodeCount(
    JNIEnv*, jobject) {
    auto* host = a11yProviderHost();
    return host ? host->getNodeCount() : 0;
}

extern "C" JNIEXPORT jlong JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yGetRootId(
    JNIEnv*, jobject) {
    auto* host = a11yProviderHost();
    if (!host) return -1;
    auto ids = host->getAllNodeIds();
    for (int64_t id : ids) {
        if (host->getNodeParentId(id) == -1) return (jlong)id;
    }
    return -1;
}

extern "C" JNIEXPORT jlong JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yGetNodeParentId(
    JNIEnv*, jobject, jlong nodeId) {
    auto* host = a11yProviderHost();
    return host ? host->getNodeParentId(nodeId) : -1;
}

extern "C" JNIEXPORT jint JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yGetNodeChildCount(
    JNIEnv*, jobject, jlong nodeId) {
    auto* host = a11yProviderHost();
    return host ? host->getNodeChildCount(nodeId) : 0;
}

extern "C" JNIEXPORT jlong JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yGetNodeChildId(
    JNIEnv*, jobject, jlong nodeId, jint index) {
    auto* host = a11yProviderHost();
    return host ? host->getNodeChildId(nodeId, index) : -1;
}

// String getters: return jstring (nullptr if not found, or empty string if field is empty)
#define A11Y_STRING_GETTER(JavaName, CppMethod) \
extern "C" JNIEXPORT jstring JNICALL \
Java_com_arkui3_core_Arkui3AccessibilityProvider_##JavaName( \
    JNIEnv* env, jobject, jlong nodeId) { \
    auto* host = a11yProviderHost(); \
    std::string s = host ? host->CppMethod(nodeId) : AccessibilityTreeHost::kEmptyString; \
    return env->NewStringUTF(s.c_str()); \
}

A11Y_STRING_GETTER(nA11yGetNodeLabel, getNodeLabel)
A11Y_STRING_GETTER(nA11yGetNodeRole, getNodeRole)
A11Y_STRING_GETTER(nA11yGetNodeValue, getNodeValue)
A11Y_STRING_GETTER(nA11yGetNodeHint, getNodeHint)

#undef A11Y_STRING_GETTER

// Boolean getters
#define A11Y_BOOL_GETTER(JavaName, CppMethod) \
extern "C" JNIEXPORT jboolean JNICALL \
Java_com_arkui3_core_Arkui3AccessibilityProvider_##JavaName( \
    JNIEnv*, jobject, jlong nodeId) { \
    auto* host = a11yProviderHost(); \
    return host ? (jboolean)host->CppMethod(nodeId) : JNI_FALSE; \
}

A11Y_BOOL_GETTER(nA11yIsNodeClickable, getNodeClickable)
A11Y_BOOL_GETTER(nA11yIsNodeCheckable, getNodeCheckable)
A11Y_BOOL_GETTER(nA11yIsNodeChecked, getNodeChecked)
A11Y_BOOL_GETTER(nA11yIsNodeEnabled, getNodeEnabled)
A11Y_BOOL_GETTER(nA11yIsNodeEditable, getNodeEditable)
A11Y_BOOL_GETTER(nA11yIsNodeScrollable, getNodeScrollable)
A11Y_BOOL_GETTER(nA11yIsNodeFocused, getNodeFocused)

#undef A11Y_BOOL_GETTER

extern "C" JNIEXPORT jint JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yGetNodeHeadingLevel(
    JNIEnv*, jobject, jlong nodeId) {
    auto* host = a11yProviderHost();
    return host ? host->getNodeHeadingLevel(nodeId) : 0;
}

extern "C" JNIEXPORT jobject JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yGetNodeBounds(
    JNIEnv* env, jobject, jlong nodeId) {
    auto* host = a11yProviderHost();
    if (!host) return nullptr;

    float l = host->getNodeBoundsLeft(nodeId);
    float t = host->getNodeBoundsTop(nodeId);
    float r = host->getNodeBoundsRight(nodeId);
    float b = host->getNodeBoundsBottom(nodeId);

    if (l == 0.0f && t == 0.0f && r == 0.0f && b == 0.0f) return nullptr;

    jclass rectClass = env->FindClass("android/graphics/Rect");
    jmethodID ctor = env->GetMethodID(rectClass, "<init>", "(IIII)V");
    return env->NewObject(rectClass, ctor,
        (jint)l, (jint)t, (jint)r, (jint)b);
}

extern "C" JNIEXPORT jboolean JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yEnqueueAction(
    JNIEnv*, jobject, jlong nodeId, jint actionType) {
    auto* host = a11yProviderHost();
    return host ? (jboolean)host->enqueueAction(nodeId, actionType) : JNI_FALSE;
}

extern "C" JNIEXPORT jboolean JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yEnqueueSetTextAction(
    JNIEnv* env, jobject, jlong nodeId, jstring text) {
    auto* host = a11yProviderHost();
    if (!host) return JNI_FALSE;
    const char* textStr = env->GetStringUTFChars(text, nullptr);
    if (!textStr) return JNI_FALSE;
    bool ok = host->enqueueSetTextAction(nodeId, textStr);
    env->ReleaseStringUTFChars(text, textStr);
    return ok ? JNI_TRUE : JNI_FALSE;
}

extern "C" JNIEXPORT void JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11ySetFocusedNode(
    JNIEnv*, jobject, jlong nodeId) {
    auto* host = a11yProviderHost();
    if (host) host->setFocusedNode(nodeId);
}

extern "C" JNIEXPORT void JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yClearFocusedNode(
    JNIEnv*, jobject) {
    auto* host = a11yProviderHost();
    if (host) host->setFocusedNode(-1);
}

extern "C" JNIEXPORT jlong JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yGetFocusedNode(
    JNIEnv*, jobject) {
    auto* host = a11yProviderHost();
    return host ? host->getFocusedNode() : -1;
}

extern "C" JNIEXPORT jlongArray JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yGetAllNodeIds(
    JNIEnv* env, jobject) {
    auto* host = a11yProviderHost();
    if (!host) return nullptr;
    auto ids = host->getAllNodeIds();
    jlongArray result = env->NewLongArray(static_cast<jsize>(ids.size()));
    if (!ids.empty()) {
        env->SetLongArrayRegion(result, 0, static_cast<jsize>(ids.size()), ids.data());
    }
    return result;
}

extern "C" JNIEXPORT jlongArray JNICALL
Java_com_arkui3_core_Arkui3AccessibilityProvider_nA11yFindNodesByText(
    JNIEnv* env, jobject, jstring query) {
    auto* host = a11yProviderHost();
    if (!host || !query) return nullptr;
    const char* queryStr = env->GetStringUTFChars(query, nullptr);
    if (!queryStr) return nullptr;
    auto ids = host->findNodesByText(queryStr);
    env->ReleaseStringUTFChars(query, queryStr);
    jlongArray result = env->NewLongArray(static_cast<jsize>(ids.size()));
    if (!ids.empty()) {
        env->SetLongArrayRegion(result, 0, static_cast<jsize>(ids.size()), ids.data());
    }
    return result;
}

} // extern "C"

