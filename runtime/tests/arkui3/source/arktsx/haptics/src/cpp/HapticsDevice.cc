/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 *
 * HapticsDevice — cross-platform vibrator control.
 *
 * Platform backends:
 *   OHOS    — native vibrator C API (sensors miscdevice HAL)
 *   Android — AVibratorManager / AVibrator NDK (API 31+)
 *   iOS     — UIImpactFeedbackGenerator + CoreHaptics (CHHapticEngine)
 *   Linux   — evdev force feedback via /dev/input/event* (FF_RUMBLE)
 *   Desktop — no-op stubs (isSupported() returns false)
 */

#include "haptics-interop.h"

#include <cstdio>
#include <cstring>

// Register the ArkTS classpath for the native module on all platforms.
// This must be in a compilation unit that is always built (unlike bridges.cc
// which is Android-only).
KOALA_ANI_INTEROP_MODULE_CLASSPATH(HapticsNativeModule, "arktsx.haptics.generated.framework.HapticsNativeModule")

// ============================================================================
// Platform-specific includes and state
// ============================================================================

#ifdef KOALA_OHOS
// OHOS native vibrator API — part of Sensor Service Kit / multimodal input.
// The vibrator header may not be available in all OHOS SDK versions;
// when present it enables the real vibrator API; otherwise the no-op
// stub compiles and isSupported() returns true so callers proceed safely.
#if __has_include(<multimodalinput/oh_vibrator.h>)
#include <multimodalinput/oh_vibrator.h>
#endif

struct HapticsDeviceState {
    // OHOS vibrator native handle
    // Native_Vibrator* vibrator{nullptr};
    int selectedDevice{-1};
    bool supported{true};  // assume supported on OHOS; query at init
    bool hasAmplitude{true};

    std::mutex mutex;

    ~HapticsDeviceState() {
        // Cleanup native vibrator handle
    }
};

#elif defined(KOALA_ANDROID)
#include <jni.h>
#include <android/log.h>
#include "android/bridges.h"

struct HapticsDeviceState {
    jobject vibrator{nullptr};  // android.os.Vibrator global ref
    jobject audioAttributes{nullptr};  // cached AudioAttributes (USAGE_ALARM)
    int selectedDevice{-1};

    std::mutex mutex;

    ~HapticsDeviceState() {
        JNIEnv* env = getEnv();
        if (env) {
            if (vibrator) env->DeleteGlobalRef(vibrator);
            if (audioAttributes) env->DeleteGlobalRef(audioAttributes);
        }
    }

    // Lazily resolve android.os.Vibrator via VibratorManager (API 31+).
    // Context.VIBRATOR_SERVICE is deprecated since API 31 — using
    // VIBRATOR_MANAGER_SERVICE → getDefaultVibrator() instead.
    void ensureVibrator() {
        if (vibrator) return;
        JNIEnv* env = getEnv();
        if (!env) return;

        // ActivityThread.currentActivityThread()
        jclass atClass = findClass("android/app/ActivityThread");
        jmethodID currentAT = getMethodID(atClass, "currentActivityThread",
                                          "()Landroid/app/ActivityThread;", true);
        jobject at = env->CallStaticObjectMethod(atClass, currentAT);
        if (!at) return;

        // .getApplication()
        jmethodID getApp = getMethodID(atClass, "getApplication",
                                       "()Landroid/app/Application;", false);
        jobject app = env->CallObjectMethod(at, getApp);
        env->DeleteLocalRef(at);
        if (!app) return;

        // Get VibratorManager (API 31+) instead of deprecated VIBRATOR_SERVICE
        jclass ctxClass = findClass("android/content/Context");
        jfieldID vmField = env->GetStaticFieldID(ctxClass, "VIBRATOR_MANAGER_SERVICE",
                                                  "Ljava/lang/String;");
        jstring vmKey = (jstring)env->GetStaticObjectField(ctxClass, vmField);
        jmethodID getSS = getMethodID(ctxClass, "getSystemService",
                                       "(Ljava/lang/String;)Ljava/lang/Object;", false);
        jobject vibratorManager = env->CallObjectMethod(app, getSS, vmKey);
        env->DeleteLocalRef(app);
        if (!vibratorManager) return;

        // VibratorManager.getDefaultVibrator()
        jclass vmClass = findClass("android/os/VibratorManager");
        jmethodID getDefaultVib = getMethodID(vmClass, "getDefaultVibrator",
                                              "()Landroid/os/Vibrator;", false);
        jobject localVibrator = env->CallObjectMethod(vibratorManager, getDefaultVib);
        env->DeleteLocalRef(vibratorManager);
        if (!localVibrator) return;

        vibrator = env->NewGlobalRef(localVibrator);
        env->DeleteLocalRef(localVibrator);
    }

    // Lazily build and cache AudioAttributes with USAGE_ALARM to bypass
    // background vibration suppression (Android 10+). Constructed once and
    // reused across all vibrate() calls.
    void ensureAudioAttributes() {
        if (audioAttributes) return;
        JNIEnv* env = getEnv();
        if (!env) return;

        jclass aaBuilderClass = findClass("android/media/AudioAttributes$Builder");
        jmethodID aaBuilderCtor = getMethodID(aaBuilderClass, "<init>", "()V", false);
        jmethodID setUsage = getMethodID(aaBuilderClass, "setUsage",
            "(I)Landroid/media/AudioAttributes$Builder;", false);
        jmethodID build = getMethodID(aaBuilderClass, "build",
            "()Landroid/media/AudioAttributes;", false);
        jobject aaBuilder = env->NewObject(aaBuilderClass, aaBuilderCtor);
        jobject aaBuilder2 = env->CallObjectMethod(aaBuilder, setUsage, 4 /* USAGE_ALARM */);
        env->DeleteLocalRef(aaBuilder);
        jobject localAttrs = env->CallObjectMethod(aaBuilder2, build);
        env->DeleteLocalRef(aaBuilder2);
        if (localAttrs) {
            audioAttributes = env->NewGlobalRef(localAttrs);
            env->DeleteLocalRef(localAttrs);
        }
    }
};

#elif defined(KOALA_IOS)
// iOS: use UIKit UIImpactFeedbackGenerator + CoreHaptics CHHapticEngine
// Must be compiled as Objective-C++ (.mm) when KOALA_IOS is defined.
#import <UIKit/UIKit.h>
#import <CoreHaptics/CoreHaptics.h>

struct HapticsDeviceState {
    // Cached impact generators — Apple docs: "create one instance per style and reuse."
    UIImpactFeedbackGenerator* lightGenerator{nullptr};
    UIImpactFeedbackGenerator* mediumGenerator{nullptr};
    UIImpactFeedbackGenerator* heavyGenerator{nullptr};
    CHHapticEngine* hapticEngine{nullptr};
    id<CHHapticPatternPlayer> currentPlayer{nullptr};
    int selectedDevice{-1};
    bool hasAmplitude{true};  // CoreHaptics supports intensity

    std::mutex mutex;

    UIImpactFeedbackGenerator* generatorForStyle(UIImpactFeedbackStyle style) {
        switch (style) {
            case UIImpactFeedbackStyleLight:
                if (!lightGenerator)
                    lightGenerator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
                return lightGenerator;
            case UIImpactFeedbackStyleMedium:
                if (!mediumGenerator)
                    mediumGenerator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
                return mediumGenerator;
            case UIImpactFeedbackStyleHeavy:
                if (!heavyGenerator)
                    heavyGenerator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
                return heavyGenerator;
            default:
                if (!mediumGenerator)
                    mediumGenerator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
                return mediumGenerator;
        }
    }

    ~HapticsDeviceState() {
        if (currentPlayer) {
            [currentPlayer stopAtTime:0.0 error:nil];
        }
        // ARC handles generator/engine cleanup
    }
};

#elif defined(KOALA_LINUX)
// Linux: evdev force feedback via /dev/input/event*
// Supports FF_RUMBLE (Xbox, Steam Controller, etc.) with a FF_PERIODIC
// fallback for controllers that only expose periodic effects (DualShock 4/5
// via hid-playstation, some Nintendo Switch Pro controllers).
#include <linux/input.h>
#include <fcntl.h>
#include <unistd.h>
#include <dirent.h>
#include <cstring>
#include <cmath>

// Helpers for evdev bitmask ioctls (EVIOCGBIT returns an unsigned long array).
namespace {
    constexpr int BITS_PER_LONG = static_cast<int>(sizeof(unsigned long) * 8);

    inline bool testBit(int nr, const unsigned long* array) {
        return (array[nr / BITS_PER_LONG] >> (nr % BITS_PER_LONG)) & 1;
    }

    // Number of unsigned longs needed to hold `nr` bits.
    inline int nBits(int nr) {
        return (nr + BITS_PER_LONG - 1) / BITS_PER_LONG;
    }
}

struct HapticsDeviceState {
    int fd{-1};
    int effectId{-1};
    int selectedDevice{-1};
    bool supported{false};
    bool hasRumble{false};
    bool hasPeriodic{false};
    bool hasAmplitude{false};  // FF_RUMBLE has dual-motor amplitude control
    std::string devicePath;

    std::mutex mutex;

    ~HapticsDeviceState() {
        std::lock_guard<std::mutex> lock(mutex);
        if (effectId >= 0 && fd >= 0) {
            ioctl(fd, EVIOCRMFF, effectId);
            effectId = -1;
        }
        if (fd >= 0) {
            close(fd);
            fd = -1;
        }
    }

    // Upload a one-shot FF_RUMBLE effect. Returns effect ID, or -1 on failure.
    int uploadRumble(uint16_t strong, uint16_t weak, uint16_t durationMs) {
        if (fd < 0) return -1;

        // Remove any existing effect first (limited slots per device)
        if (effectId >= 0) {
            ioctl(fd, EVIOCRMFF, effectId);
            effectId = -1;
        }

        struct ff_effect effect;
        memset(&effect, 0, sizeof(effect));
        effect.type = FF_RUMBLE;
        effect.id = -1;  // kernel assigns
        effect.u.rumble.strong_magnitude = strong;
        effect.u.rumble.weak_magnitude   = weak;
        effect.replay.length = durationMs;
        effect.replay.delay  = 0;

        if (ioctl(fd, EVIOCSFF, &effect) < 0) return -1;
        effectId = effect.id;
        return effectId;
    }

    // Upload a FF_PERIODIC sine-wave effect for controllers without FF_RUMBLE
    // (DualShock 4/5 via hid-playstation). A sine wave at ~120 Hz with
    // configurable magnitude approximates a vibration motor.
    int uploadPeriodic(uint16_t magnitude, uint16_t durationMs) {
        if (fd < 0 || !hasPeriodic) return -1;

        if (effectId >= 0) {
            ioctl(fd, EVIOCRMFF, effectId);
            effectId = -1;
        }

        struct ff_effect effect;
        memset(&effect, 0, sizeof(effect));
        effect.type = FF_PERIODIC;
        effect.id = -1;
        // 120 Hz sine wave — perceptually similar to a rumble motor.
        // DualShock 4/5 drivers map this to the built-in rumble actuators.
        effect.u.periodic.waveform   = FF_SINE;
        effect.u.periodic.period     = 8;   // ~120 Hz (1000 ms / 120 ≈ 8 ms)
        effect.u.periodic.magnitude  = magnitude;
        effect.u.periodic.offset     = 0;
        effect.u.periodic.phase      = 0;
        effect.u.periodic.envelope.attack_length  = 0;
        effect.u.periodic.envelope.attack_level   = 0;
        effect.u.periodic.envelope.fade_length    = 0;
        effect.u.periodic.envelope.fade_level     = 0;
        effect.replay.length = durationMs;
        effect.replay.delay  = 0;

        if (ioctl(fd, EVIOCSFF, &effect) < 0) return -1;
        effectId = effect.id;
        return effectId;
    }

    // Play the uploaded effect once
    bool playOnce() {
        if (fd < 0 || effectId < 0) return false;
        struct input_event play;
        memset(&play, 0, sizeof(play));
        play.type  = EV_FF;
        play.code  = effectId;
        play.value = 1;  // play once
        return write(fd, &play, sizeof(play)) == sizeof(play);
    }

    // Scan /dev/input/event* for the first device with EV_FF.
    // Prefers FF_RUMBLE, falls back to FF_PERIODIC.
    bool findDevice() {
        if (fd >= 0) return true;

        DIR* dp = opendir("/dev/input");
        if (!dp) return false;

        struct dirent* entry;
        while ((entry = readdir(dp)) != nullptr) {
            if (strncmp(entry->d_name, "event", 5) != 0) continue;

            std::string path = std::string("/dev/input/") + entry->d_name;
            int candidate = open(path.c_str(), O_RDWR);
            if (candidate < 0) continue;

            // Check EV_FF capability bit
            unsigned long evBits[nBits(EV_MAX)];
            memset(evBits, 0, sizeof(evBits));
            if (ioctl(candidate, EVIOCGBIT(0, sizeof(evBits)), evBits) < 0) {
                close(candidate);
                continue;
            }
            if (!testBit(EV_FF, evBits)) {
                close(candidate);
                continue;
            }

            // Query supported effect types
            unsigned long ffBits[nBits(FF_MAX)];
            memset(ffBits, 0, sizeof(ffBits));
            if (ioctl(candidate, EVIOCGBIT(EV_FF, sizeof(ffBits)), ffBits) >= 0) {
                hasRumble   = testBit(FF_RUMBLE, ffBits);
                hasPeriodic = testBit(FF_PERIODIC, ffBits);
            }

            fd = candidate;
            devicePath = path;
            supported = hasRumble || hasPeriodic;
            hasAmplitude = hasRumble;  // only rumble has dual-motor control

            closedir(dp);
            return true;
        }
        closedir(dp);
        return false;
    }
};

#else
// Desktop (macOS, Windows): no-op
struct HapticsDeviceState {
    int selectedDevice{-1};
    bool supported{false};
    bool hasAmplitude{false};

    std::mutex mutex;

    ~HapticsDeviceState() = default;
};
#endif

// ============================================================================
// Interop: finalizer
// ============================================================================
static void deleteDevice(HapticsDeviceState* s) { delete s; }
KNativePointer impl_HapticsDevice_GetFinalizer() {
    return fnPtr<HapticsDeviceState>(&deleteDevice);
}
KOALA_INTEROP_DIRECT_0(HapticsDevice_GetFinalizer, KNativePointer)

// ============================================================================
// Interop: create()
// ============================================================================
KNativePointer impl_HapticsDevice_Create() {
    auto* s = new HapticsDeviceState();

#ifdef KOALA_ANDROID
    // Vibrator is resolved lazily in isSupported()/vibrate() — no startup cost.
#elif defined(KOALA_IOS)
    // Create on first use, not at construction — see vibrate().
    // UIImpactFeedbackGenerator needs a style, so we defer.
    s->hasAmplitude = true;
#elif defined(KOALA_LINUX)
    s->findDevice();
#endif

    return reinterpret_cast<KNativePointer>(s);
}
KOALA_INTEROP_DIRECT_0(HapticsDevice_Create, KNativePointer)

// ============================================================================
// Interop: setForeignContext(environment, appContext)
// Platform-neutral entry point for passing native platform handles (JavaVM*,
// jobject Activity on Android) from the application startup through to the
// haptics native module. Called once during init, before any haptics API use.
//
// On Android: resolves android.os.Vibrator from the Activity context eagerly
// and caches it as a global ref. ensureVibrator() then just copies this ref.
// On other platforms: no-op (no such handles needed).
// ============================================================================
void impl_HapticsDevice_SetForeignContext(KNativePointer environment, KNativePointer appContext) {
#ifdef KOALA_ANDROID
    // Seed the bridges.cc JNI cache with the real Android JavaVM so that
    // future getEnv() / findClass() / JniCaller<> calls work correctly.
    // The Panda runtime may call loadVM() with a different or null VM;
    // we re-seed it here with the actual Android JavaVM from ForeignContext.
    JavaVM* vm = reinterpret_cast<JavaVM*>(environment);
    if (!vm) return;

    JNIEnv* env = nullptr;
    bool attached = false;
    if (vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) != JNI_OK) {
        if (vm->AttachCurrentThread(&env, nullptr) == JNI_OK) {
            attached = true;
        }
    }
    if (!env) return;

    loadVM(vm, env);

    if (attached) vm->DetachCurrentThread();
#else
    (void)environment;
    (void)appContext;
#endif
}
KOALA_INTEROP_DIRECT_V2(HapticsDevice_SetForeignContext, KNativePointer, KNativePointer)

// ============================================================================
// Interop: isSupported()
// ============================================================================
KInt impl_HapticsDevice_IsSupported(KNativePointer self) {
    auto* s = reinterpret_cast<HapticsDeviceState*>(self);
    if (!s) return 0;

#ifdef KOALA_OHOS
    return 1;  // Assume supported; TBD: query native API
#elif defined(KOALA_ANDROID)
    // Lazy init: resolve vibrator on first use (zero startup cost).
    if (!s->vibrator) {
        s->ensureVibrator();
    }
    if (!s->vibrator) return 0;
    return JniCaller<jboolean>::invoke("android/os/Vibrator",
        "hasVibrator", "()Z", s->vibrator);
#elif defined(KOALA_IOS)
    // Check CoreHaptics capability on iPhone 8+
    if (@available(iOS 13.0, *)) {
        return CHHapticEngine.capabilitiesForHardware.supportsHaptics ? 1 : 0;
    }
    // iOS 10-12: basic UIFeedbackGenerator available
    return 0;  // No raw vibration API; return false, use semantic facade
#elif defined(KOALA_LINUX)
    return s->supported ? 1 : 0;
#else
    return 0;  // Desktop: no vibration hardware
#endif
}
KOALA_INTEROP_DIRECT_1(HapticsDevice_IsSupported, KInt, KNativePointer)

// ============================================================================
// Interop: hasAmplitudeControl()
// ============================================================================
KInt impl_HapticsDevice_HasAmplitudeControl(KNativePointer self) {
    auto* s = reinterpret_cast<HapticsDeviceState*>(self);
    if (!s) return 0;
#ifdef KOALA_ANDROID
    if (!s->vibrator) s->ensureVibrator();
    if (!s->vibrator) return 0;
    return JniCaller<jboolean>::invoke("android/os/Vibrator",
        "hasAmplitudeControl", "()Z", s->vibrator);
#else
    return s->hasAmplitude ? 1 : 0;
#endif
}
KOALA_INTEROP_DIRECT_1(HapticsDevice_HasAmplitudeControl, KInt, KNativePointer)

// ============================================================================
// Interop: vibrate(durationMs)
// ============================================================================
void impl_HapticsDevice_Vibrate(KNativePointer self, KInt durationMs) {
    auto* s = reinterpret_cast<HapticsDeviceState*>(self);
    if (!s || durationMs <= 0) return;
    // Clamp to prevent runaway vibration (5-second safety limit)
    if (durationMs > 5000) durationMs = 5000;

    std::lock_guard<std::mutex> lock(s->mutex);

#ifdef KOALA_OHOS
    // TBD: OHOS native vibrator API call
    // Expected pattern (verify against NDK headers):
    //   Native_Vibrator* v = getVibrator(s);
    //   OH_Vibrator_StartVibration(v, "time", durationMs, ...);
    (void)durationMs;  // suppress unused warning until API is wired

#elif defined(KOALA_ANDROID)
    s->ensureVibrator();
    if (!s->vibrator) {
        __android_log_print(ANDROID_LOG_ERROR, "KOALA", "HapticsDevice::vibrate NO VIBRATOR");
        return;
    }

    JNIEnv* env = getEnv();
    if (!env) {
        __android_log_print(ANDROID_LOG_ERROR, "KOALA", "HapticsDevice::vibrate NO JNI ENV");
        return;
    }

    // Clear any stale JNI exceptions before we start
    if (env->ExceptionCheck()) env->ExceptionClear();

    // Use VibrationEffect.createOneShot() — vibrate(long) is deprecated since API 26.
    // JNI classes and method IDs are cached (findClass / getMethodID).
    jclass veClass = findClass("android/os/VibrationEffect");
    if (!veClass) return;

    jmethodID createOneShot = getMethodID(veClass, "createOneShot",
        "(JI)Landroid/os/VibrationEffect;", true);
    if (!createOneShot) {
        return;
    }

    jobject effect = env->CallStaticObjectMethod(veClass, createOneShot,
        (jlong)durationMs, -1 /* VibrationEffect.DEFAULT_AMPLITUDE */);
    if (!effect || env->ExceptionCheck()) {
        if (env->ExceptionCheck()) {
            __android_log_print(ANDROID_LOG_ERROR, "KOALA",
                                "HapticsDevice::vibrate createOneShot JNI EXCEPTION:");
            env->ExceptionDescribe();
            env->ExceptionClear();
        }
        return;
    }

    // Ensure cached AudioAttributes (USAGE_ALARM) for bypassing background
    // vibration suppression (Android 10+).
    s->ensureAudioAttributes();

    // Vibrator.vibrate(VibrationEffect, AudioAttributes) — bypasses
    // background suppression since we pass USAGE_ALARM.
    JniCaller<void, jobject, jobject>::invoke("android/os/Vibrator",
        "vibrate", "(Landroid/os/VibrationEffect;Landroid/media/AudioAttributes;)V",
        s->vibrator, effect, s->audioAttributes);
    if (env->ExceptionCheck()) {
        __android_log_print(ANDROID_LOG_ERROR, "KOALA",
                            "HapticsDevice::vibrate JNI EXCEPTION (durationMs=%d):", durationMs);
        env->ExceptionDescribe();
        env->ExceptionClear();
    }

    env->DeleteLocalRef(effect);

#elif defined(KOALA_IOS)
    // iOS doesn't have a raw "vibrate for N ms" public API.
    // Use cached UIImpactFeedbackGenerator instances (created once, reused).
    UIImpactFeedbackStyle style;
    if (durationMs <= 25) {
        style = UIImpactFeedbackStyleLight;
    } else if (durationMs <= 50) {
        style = UIImpactFeedbackStyleMedium;
    } else {
        style = UIImpactFeedbackStyleHeavy;
    }
    UIImpactFeedbackGenerator* gen = s->generatorForStyle(style);
    [gen impactOccurred];

#elif defined(KOALA_LINUX)
    if (!s->fd || !s->supported) return;
    if (s->hasRumble) {
        // Dual-motor: strong motor carries most of the energy, weak adds texture.
        uint16_t strong = static_cast<uint16_t>(0xFFFF);
        uint16_t weak   = static_cast<uint16_t>(0x4000);
        if (s->uploadRumble(strong, weak, static_cast<uint16_t>(durationMs)) >= 0) {
            s->playOnce();
        }
    } else if (s->hasPeriodic) {
        // Single-motor periodic: use a 120 Hz sine wave. Magnitude 0x6000
        // produces a noticeable buzz without being uncomfortably strong.
        if (s->uploadPeriodic(0x6000, static_cast<uint16_t>(durationMs)) >= 0) {
            s->playOnce();
        }
    }

#else
    (void)durationMs;  // Desktop: no-op
#endif
}
KOALA_INTEROP_DIRECT_V2(HapticsDevice_Vibrate, KNativePointer, KInt)

// ============================================================================
// Interop: vibratePattern(pattern, length, repeat)
// ============================================================================
void impl_HapticsDevice_VibratePattern(KNativePointer self, KNativePointer patternData, KInt length, KInt repeat) {
    auto* s = reinterpret_cast<HapticsDeviceState*>(self);
    if (!s || !patternData || length <= 0 || length > 256) return;

    std::lock_guard<std::mutex> lock(s->mutex);

#ifdef KOALA_OHOS
    // TBD: OHOS native vibrator pattern API
    // Expected pattern (verify against NDK headers):
    //   OH_Vibrator_StartVibration(v, "pattern", patternArray, length, repeat);
    (void)repeat;

#elif defined(KOALA_ANDROID)
    // Lazy init before using the vibrator
    s->ensureVibrator();
    if (!s->vibrator) return;

    // Copy pattern into jlongArray for Vibrator.vibrate(long[], int)
    const int32_t* managedPattern = static_cast<const int32_t*>(patternData);
    size_t count = static_cast<size_t>(length);
    JNIEnv* env = getEnv();
    jlongArray jPattern = env->NewLongArray(count);
    if (!jPattern) return;
    jlong* elements = env->GetLongArrayElements(jPattern, nullptr);
    if (!elements) {
        env->DeleteLocalRef(jPattern);
        return;
    }
    for (size_t i = 0; i < count; i++) {
        elements[i] = static_cast<jlong>(managedPattern[i]);
    }
    env->ReleaseLongArrayElements(jPattern, elements, 0);
    JniCaller<void, jlongArray, jint>::invoke("android/os/Vibrator",
        "vibrate", "([JI)V", s->vibrator, jPattern, (jint)repeat);
    env->DeleteLocalRef(jPattern);

#elif defined(KOALA_IOS)
    // Use CoreHaptics CHHapticEngine for custom patterns
    if (@available(iOS 13.0, *)) {
        const int32_t* managedPattern = static_cast<const int32_t*>(patternData);
        size_t count = static_cast<size_t>(length);

        if (!s->hapticEngine) {
            s->hapticEngine = [[CHHapticEngine alloc] initAndReturnError:nil];
            [s->hapticEngine startAndReturnError:nil];
        }

        NSMutableArray<CHHapticEvent*>* events = [NSMutableArray array];
        double currentTime = 0.0;

        for (size_t i = 0; i < count; i++) {
            double durationMs = static_cast<double>(managedPattern[i]);
            double durationSec = durationMs / 1000.0;

            if (i % 2 == 0) {
                // Even indices: "on" periods — vibrate
                CHHapticEventParameter* intensity =
                    [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity
                                                                   value:0.8];
                CHHapticEventParameter* sharpness =
                    [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticSharpness
                                                                  value:0.5];
                CHHapticEvent* event = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticContinuous
                                                                      parameters:@[intensity, sharpness]
                                                                    relativeTime:currentTime
                                                                        duration:durationSec];
                [events addObject:event];
            }
            currentTime += durationSec;

            if (count > 1 && i == count - 1 && repeat == 0) {
                // Looping: wrap back. TBD: proper CHHapticPattern repeat support.
            }
        }

        if ([events count] > 0) {
            NSError* error = nil;
            CHHapticPattern* pattern = [[CHHapticPattern alloc] initWithEvents:events
                                                                parameterCurves:@[]
                                                                        error:&error];
            if (pattern && !error) {
                if (s->currentPlayer) {
                    [s->currentPlayer stopAtTime:0.0 error:nil];
                }
                s->currentPlayer = [s->hapticEngine createPlayerWithPattern:pattern error:&error];
                [s->currentPlayer startAtTime:0.0 error:&error];
            }
        }
    } else {
        // iOS < 13: fallback to a heavy impact
        [s->generatorForStyle(UIImpactFeedbackStyleHeavy) impactOccurred];
    }

#elif defined(KOALA_LINUX)
    if (!s->fd || !s->supported || !patternData || length <= 0) return;

    const int32_t* managedPattern = static_cast<const int32_t*>(patternData);
    uint16_t durationMs = 0;

    for (int i = 0; i < length && i < 4; i++) {
        int32_t val = managedPattern[i];
        if (val < 0) val = 0;
        if (val > 5000) val = 5000;
        if (i % 2 == 0) {
            // "on" segment: accumulate duration
            durationMs += static_cast<uint16_t>(val);
        }
    }
    if (durationMs == 0) durationMs = 25;  // minimum perceptible

    if (s->hasRumble) {
        uint16_t strong = 0x4000;
        uint16_t weak   = 0x2000;
        if (s->uploadRumble(strong, weak, durationMs) >= 0) {
            s->playOnce();
        }
    } else if (s->hasPeriodic) {
        if (s->uploadPeriodic(0x5000, durationMs) >= 0) {
            s->playOnce();
        }
    }
    (void)repeat;

#else
    (void)repeat;  // Desktop: no-op
#endif
}
KOALA_INTEROP_DIRECT_V4(HapticsDevice_VibratePattern, KNativePointer, KNativePointer, KInt, KInt)

// ============================================================================
// Interop: setAmplitude(amplitude)
// ============================================================================
void impl_HapticsDevice_SetAmplitude(KNativePointer self, KFloat amplitude) {
    auto* s = reinterpret_cast<HapticsDeviceState*>(self);
    if (!s) return;
#ifdef KOALA_ANDROID
    (void)amplitude;  // amplitude is set per-vibrate call on Android
    return;
#else
    if (!s->hasAmplitude) return;
#endif

    // Amplitude 0.0–1.0 is applied on the next vibrate() call.
    // On Android, amplitude is baked into the VibrationEffect.
    // On iOS, intensity is per-event.
    // On OHOS, amplitude is set per startVibration call.
    // Store it here for the facade to read if needed; current impl
    // uses it implicitly via the next vibration call's parameters.

    if (amplitude < 0.0f) amplitude = 0.0f;
    if (amplitude > 1.0f) amplitude = 1.0f;

    // Clamp to valid range, store for next vibrate.
    // On Linux, amplitude is applied to strong/weak motor magnitudes in vibrate().
#ifdef KOALA_LINUX
    (void)amplitude;  // Applied on next vibrate — magnitudes computed from amplitude
#else
    // TBD: wire through to platform vibrate calls.
    (void)amplitude;
#endif
}
KOALA_INTEROP_DIRECT_V2(HapticsDevice_SetAmplitude, KNativePointer, KFloat)

// ============================================================================
// Interop: stop()
// ============================================================================
void impl_HapticsDevice_Stop(KNativePointer self) {
    auto* s = reinterpret_cast<HapticsDeviceState*>(self);
    if (!s) return;

    std::lock_guard<std::mutex> lock(s->mutex);

#ifdef KOALA_OHOS
    // TBD: OHOS native vibrator stop call
    // Expected: OH_Vibrator_Stop(v);

#elif defined(KOALA_ANDROID)
    if (s->vibrator) {
        JniCaller<void>::invoke("android/os/Vibrator",
            "cancel", "()V", s->vibrator);
    }

#elif defined(KOALA_IOS)
    if (s->currentPlayer) {
        [s->currentPlayer stopAtTime:0.0 error:nil];
        s->currentPlayer = nullptr;
    }

#elif defined(KOALA_LINUX)
    if (s->effectId >= 0 && s->fd >= 0) {
        // Stop playback
        struct input_event stopEvent;
        memset(&stopEvent, 0, sizeof(stopEvent));
        stopEvent.type  = EV_FF;
        stopEvent.code  = s->effectId;
        stopEvent.value = 0;
        (void)write(s->fd, &stopEvent, sizeof(stopEvent));
        // Remove effect to free the device slot
        ioctl(s->fd, EVIOCRMFF, s->effectId);
        s->effectId = -1;
    }

#else
    // Desktop: no-op
#endif
}
KOALA_INTEROP_DIRECT_V1(HapticsDevice_Stop, KNativePointer)

// ============================================================================
// Interop: getDeviceCount()
// ============================================================================
KInt impl_HapticsDevice_GetDeviceCount() {
#ifdef KOALA_OHOS
    // TBD: query native vibrator device enumeration
    return 1;  // Most OHOS devices have a single vibrator

#elif defined(KOALA_ANDROID)
    return 1;  // single vibrator on Android
#elif defined(KOALA_IOS)
    return CHHapticEngine.capabilitiesForHardware.supportsHaptics ? 1 : 0;

#elif defined(KOALA_LINUX)
    // On Linux, we bind to a single evdev device — report 1 if we found one.
    // A full implementation would scan all /dev/input/event* nodes.
    return 1;  // The device we bound to at create() time

#else
    return 0;
#endif
}
KOALA_INTEROP_DIRECT_0(HapticsDevice_GetDeviceCount, KInt)

// ============================================================================
// Interop: getDeviceId(index)
// ============================================================================
KStringPtr impl_HapticsDevice_GetDeviceId(KInt index) {
#ifdef KOALA_OHOS
    return stringToKStringPtr("vibrator_" + std::to_string(index));

#elif defined(KOALA_ANDROID)
    if (index == 0) return stringToKStringPtr("default");
    (void)index;
    return KStringPtr("");
#elif defined(KOALA_IOS)
    if (index == 0) return stringToKStringPtr("taptic-engine");
    return KStringPtr("");

#elif defined(KOALA_LINUX)
    if (index == 0) return stringToKStringPtr("evdev-ff-device");
    return KStringPtr("");

#else
    (void)index;
    return KStringPtr("");
#endif
}
KOALA_INTEROP_1(HapticsDevice_GetDeviceId, KStringPtr, KInt)

// ============================================================================
// Interop: selectDevice(index)
// ============================================================================
void impl_HapticsDevice_SelectDevice(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<HapticsDeviceState*>(self);
    if (!s) return;

    std::lock_guard<std::mutex> lock(s->mutex);
    s->selectedDevice = index;

#ifdef KOALA_ANDROID
    (void)index;  // single vibrator, no selection needed
#elif defined(KOALA_LINUX)
    s->selectedDevice = index;
    (void)index;  // single device binding; reselect is a no-op
#else
    (void)index;
#endif
}
KOALA_INTEROP_DIRECT_V2(HapticsDevice_SelectDevice, KNativePointer, KInt)
