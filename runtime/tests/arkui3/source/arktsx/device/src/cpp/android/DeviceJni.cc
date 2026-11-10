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

#include "android/DeviceJni.h"

#include <jni.h>
#include <atomic>
#include <mutex>
#include <algorithm>

#define SIMPLE_JNI_LOG_TAG "DeviceAndroid"
#include "android/simple-jni.h"

namespace devicejni {

namespace {

// NOTE: this is an Android-only upward dependency device -> framework. The
// device .so registers its nativeOn* entry points into DeviceBridge, a Kotlin
// class living in the framework Android shell (com.arkui3.core), rather than
// calling android.* platform APIs directly like the haptics module does. It is
// a string-based coupling invisible to meson/package.json — see
// docs/second-brain/10_Architecture/Dependency_Graph.md for the documented
// edge. Refactoring it onto the ForeignContext + android.* shape is tracked
// separately; keep the class name and the RegisterNatives signatures in sync
// with DeviceBridge.kt when either side changes.
constexpr const char* kBridgeClass = "com/arkui3/core/DeviceBridge";

// Defined below; bound into DeviceBridge via RegisterNatives.
extern "C" JNIEXPORT void JNICALL Java_com_arkui3_core_DeviceBridge_nativeOnLocation(
    JNIEnv* env, jobject thiz, jdouble latitude, jdouble longitude, jdouble altitude,
    jdouble accuracy, jdouble speed, jdouble direction, jlong timeForFix);
extern "C" JNIEXPORT void JNICALL Java_com_arkui3_core_DeviceBridge_nativeOnTag(
    JNIEnv* env, jobject thiz, jstring technologies, jstring tagId, jint hasNdef,
    jstring ndefText);
extern "C" JNIEXPORT void JNICALL Java_com_arkui3_core_DeviceBridge_nativeOnSensor(
    JNIEnv* env, jobject thiz, jint type, jdoubleArray values, jlong timestamp,
    jint accuracy);

// JNI bridge state. Instance-scoped is impossible: the JVM reaches this
// library only through static JNI exports (nativeOnLocation/nativeOnTag/
// nativeOnSensor), which carry no receiver, so event callbacks must land in
// process-global slots. Lifecycle: g_activity is set once at
// onActivityCreated and never cleared (one activity per process for this
// module's lifetime); the callback slots are installed by the Location/Nfc/
// Sensor peers at create. Thread safety: g_activity is a JNI global ref
// (stable across threads), written under g_jniMutex; the callback slots are
// std::atomic so a slot registered on one thread is immediately visible to
// the Java event threads that fire it.
std::mutex g_jniMutex;
jobject g_activity = nullptr; // global ref, owned here
std::atomic<LocationCallback> g_locationCallback{nullptr};
std::atomic<TagCallback> g_tagCallback{nullptr};
std::atomic<SensorCallback> g_sensorCallback{nullptr};
// Foldable verdict cache: 0 = not computed yet, 1 = true, 2 = false. Only
// genuine PackageManager answers are cached — a missing context or a failed
// class lookup stays uncached so later calls retry.
std::atomic<int> g_foldableCache{0};

// Bind DeviceBridge.nativeOnLocation/nativeOnTag to the functions below so
// Java events arrive in this library instance. Returns false when the class
// cannot be loaded (shell without DeviceBridge) or binding fails.
bool ensureBridgeBound() {
    // Deliberately unsynchronized function-local flags: callers are this
    // module's entry points, which the runtime invokes before any Java event
    // callback can race, and a duplicate RegisterNatives is an overwrite, not
    // an error — so the worst case under a hypothetical race is a redundant
    // bind, never a broken one.
    static bool bound = false;
    static bool attempted = false;
    if (bound) return true;
    if (attempted) return false;
    attempted = true;

    JNIEnv* env = simple_jni::getEnv();
    if (!env) {
        __android_log_print(ANDROID_LOG_ERROR, "DeviceAndroid",
                            "ensureBridgeBound: no JNIEnv");
        return false;
    }

    // findClass falls back to the app classloader, so this also binds when
    // called from a thread without Java frames. Returns a cached global ref.
    jclass global = simple_jni::findClass(kBridgeClass);
    if (!global) {
        __android_log_print(ANDROID_LOG_ERROR, "DeviceAndroid",
                            "ensureBridgeBound: DeviceBridge class not found");
        return false;
    }

    JNINativeMethod methods[] = {
        {const_cast<char*>("nativeOnLocation"),
         const_cast<char*>("(DDDDDDJ)V"), // 6 doubles (lat/lon/alt/acc/speed/bearing) + long
         reinterpret_cast<void*>(&Java_com_arkui3_core_DeviceBridge_nativeOnLocation)},
        {const_cast<char*>("nativeOnTag"),
         const_cast<char*>("(Ljava/lang/String;Ljava/lang/String;ILjava/lang/String;)V"),
         reinterpret_cast<void*>(&Java_com_arkui3_core_DeviceBridge_nativeOnTag)},
        {const_cast<char*>("nativeOnSensor"),
         // int type, double[] values, long timestamp, int accuracy
         const_cast<char*>("(I[DJI)V"),
         reinterpret_cast<void*>(&Java_com_arkui3_core_DeviceBridge_nativeOnSensor)},
    };
    jint rc = env->RegisterNatives(global, methods, 3);
    if (rc != JNI_OK) {
        // The class global stays cached in simple_jni regardless — deleting
        // it here would poison every later findClass with a dangling ref.
        if (env->ExceptionCheck()) env->ExceptionClear();
        __android_log_print(ANDROID_LOG_ERROR, "DeviceAndroid",
                            "ensureBridgeBound: RegisterNatives rc=%d", rc);
        return false;
    }
    // The global class ref leaks deliberately: DeviceBridge lives for the
    // process lifetime and native bindings must stay registered.
    bound = true;
    __android_log_print(ANDROID_LOG_INFO, "DeviceAndroid",
                        "ensureBridgeBound: DeviceBridge events bound");
    return true;
}

} // namespace

// ---- Events from Java (called on the main looper thread) ----

extern "C" JNIEXPORT void JNICALL
Java_com_arkui3_core_DeviceBridge_nativeOnLocation(JNIEnv* /*env*/, jobject /*thiz*/,
                                                   jdouble latitude, jdouble longitude,
                                                   jdouble altitude, jdouble accuracy,
                                                   jdouble speed, jdouble direction,
                                                   jlong timeForFix) {
    LocationCallback callback = g_locationCallback;
    if (callback) callback(latitude, longitude, altitude, accuracy, speed, direction, (int64_t)timeForFix);
}

extern "C" JNIEXPORT void JNICALL
Java_com_arkui3_core_DeviceBridge_nativeOnTag(JNIEnv* env, jobject /*thiz*/,
                                              jstring technologies, jstring tagId,
                                              jint hasNdef, jstring ndefText) {
    const char* techs = env->GetStringUTFChars(technologies, nullptr);
    const char* id = env->GetStringUTFChars(tagId, nullptr);
    const char* text = ndefText ? env->GetStringUTFChars(ndefText, nullptr) : "";
    TagCallback callback = g_tagCallback;
    if (callback) callback(techs ? techs : "", id ? id : "", hasNdef, text ? text : "");
    env->ReleaseStringUTFChars(technologies, techs);
    env->ReleaseStringUTFChars(tagId, id);
    if (ndefText) env->ReleaseStringUTFChars(ndefText, text);
}

extern "C" JNIEXPORT void JNICALL
Java_com_arkui3_core_DeviceBridge_nativeOnSensor(JNIEnv* env, jobject /*thiz*/,
                                                 jint type, jdoubleArray values,
                                                 jlong timestamp, jint accuracy) {
    SensorCallback callback = g_sensorCallback;
    if (!callback || values == nullptr) return;
    const jsize length = env->GetArrayLength(values);
    if (length <= 0) return;
    jdouble* elements = env->GetDoubleArrayElements(values, nullptr);
    if (!elements) return;
    // The native side copies under its own lock, so a read-only release is
    // safe as soon as the callback returns.
    callback((int)type, elements, (int)length, (int64_t)timestamp, (int)accuracy);
    env->ReleaseDoubleArrayElements(values, elements, JNI_ABORT);
}

// ---- Seeding ----

void setForeignContext(void* environment, void* appContext) {
    JavaVM* vm = reinterpret_cast<JavaVM*>(environment);
    if (!vm) return;
    JNIEnv* env = nullptr;
    if (vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) != JNI_OK) return;

    simple_jni::init(vm, env);
    simple_jni::setMainActivity(reinterpret_cast<jobject>(appContext));
    // setMainActivity keeps its own global ref of the Activity.
    {
        std::lock_guard<std::mutex> lock(g_jniMutex);
        g_activity = simple_jni::getMainActivity();
    }
    // Pre-warm static facts before the first render reads them: this runs
    // synchronously inside ensureNativeContext() → create(), ahead of any
    // DeviceInfo query in the same render pass, so the foldable verdict is
    // settled rather than raced against class resolution.
    isFoldable();
    __android_log_print(ANDROID_LOG_INFO, "DeviceAndroid",
                        "setForeignContext: vm=%p activity=%p", vm, g_activity);
}

bool available() {
    std::lock_guard<std::mutex> lock(g_jniMutex);
    return g_activity != nullptr && simple_jni::getVM() != nullptr;
}

bool isFoldable() {
    int cached = g_foldableCache.load(std::memory_order_acquire);
    if (cached != 0) return cached == 1;
    if (!available()) return false; // no context yet — a guess, don't cache
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return false;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return false;
    bool foldable = simple_jni::JniCaller<jboolean, jobject>::invokeStatic(
                        clazz, "isFoldable", "(Landroid/content/Context;)Z", g_activity)
                        == JNI_TRUE;
    g_foldableCache.store(foldable ? 1 : 2, std::memory_order_release);
    __android_log_print(ANDROID_LOG_INFO, "DeviceAndroid",
                        "isFoldable: %s", foldable ? "true" : "false");
    return foldable;
}

// ---- Location ----

int isLocationEnabled() {
    if (!available()) return -1;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return -1;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return -1;
    return simple_jni::JniCaller<jboolean, jobject>::invokeStatic(
               clazz, "isLocationEnabled", "(Landroid/content/Context;)Z", g_activity)
               ? 1 : 0;
}

int checkLocationPermission() {
    if (!available()) return -1;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return -1;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return -1;
    return (int)simple_jni::JniCaller<jint, jobject>::invokeStatic(
        clazz, "checkLocationPermission", "(Landroid/content/Context;)I", g_activity);
}

bool startLocationUpdates(int intervalSec, int useScene) {
    if (!available() || !ensureBridgeBound()) return false;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return false;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return false;
    return simple_jni::JniCaller<jboolean, jobject, jint, jint>::invokeStatic(
               clazz, "startLocationUpdates", "(Landroid/content/Context;II)Z",
               g_activity, (jint)intervalSec, (jint)useScene) == JNI_TRUE;
}

void stopLocationUpdates() {
    if (!simple_jni::getVM()) return;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return;
    simple_jni::JniCaller<void>::invokeStatic(clazz, "stopLocationUpdates", "()V");
}

// ---- NFC ----

int isNfcSupported() {
    if (!available()) return -1;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return -1;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return -1;
    return simple_jni::JniCaller<jboolean, jobject>::invokeStatic(
               clazz, "isNfcSupported", "(Landroid/content/Context;)Z", g_activity)
               ? 1 : 0;
}

int isNfcEnabled() {
    if (!available()) return -1;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return -1;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return -1;
    return simple_jni::JniCaller<jboolean, jobject>::invokeStatic(
               clazz, "isNfcEnabled", "(Landroid/content/Context;)Z", g_activity)
               ? 1 : 0;
}

bool startTagReading() {
    if (!available() || !ensureBridgeBound()) return false;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return false;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return false;
    return simple_jni::JniCaller<jboolean, jobject>::invokeStatic(
               clazz, "startTagReading", "(Landroid/content/Context;)Z", g_activity) == JNI_TRUE;
}

void stopTagReading() {
    if (!simple_jni::getVM()) return;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return;
    simple_jni::JniCaller<void>::invokeStatic(clazz, "stopTagReading", "()V");
}

// ---- Sensors ----

namespace {

// Invoke a DeviceBridge static String getter taking (Context, int); "" on
// any failure. Frees the local ref.
std::string sensorString(JNIEnv* env, jclass clazz, const char* name, jint index) {
    jobject result = simple_jni::JniCaller<jobject, jobject, jint>::invokeStatic(
        clazz, name, "(Landroid/content/Context;I)Ljava/lang/String;", g_activity, index);
    if (!result) return "";
    const char* chars = env->GetStringUTFChars((jstring)result, nullptr);
    std::string out = chars ? chars : "";
    if (chars) env->ReleaseStringUTFChars((jstring)result, chars);
    env->DeleteLocalRef(result);
    return out;
}

} // namespace

int getSensorCount() {
    if (!available()) return 0;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return 0;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return 0;
    return (int)simple_jni::JniCaller<jint, jobject>::invokeStatic(
        clazz, "getSensorCount", "(Landroid/content/Context;)I", g_activity);
}

std::string getSensorName(int index) {
    if (!available()) return "";
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return "";
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return "";
    return sensorString(env, clazz, "getSensorName", (jint)index);
}

int getSensorType(int index) {
    if (!available()) return 255; // OTHER
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return 255;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return 255;
    return (int)simple_jni::JniCaller<jint, jobject, jint>::invokeStatic(
        clazz, "getSensorType", "(Landroid/content/Context;I)I", g_activity, (jint)index);
}

int getSensorPlatformType(int index) {
    if (!available()) return 0;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return 0;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return 0;
    return (int)simple_jni::JniCaller<jint, jobject, jint>::invokeStatic(
        clazz, "getSensorPlatformType", "(Landroid/content/Context;I)I", g_activity,
        (jint)index);
}

std::string getSensorVendor(int index) {
    if (!available()) return "";
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return "";
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return "";
    return sensorString(env, clazz, "getSensorVendor", (jint)index);
}

double getSensorResolution(int index) {
    if (!available()) return 0.0;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return 0.0;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return 0.0;
    return (double)simple_jni::JniCaller<jdouble, jobject, jint>::invokeStatic(
        clazz, "getSensorResolution", "(Landroid/content/Context;I)D", g_activity,
        (jint)index);
}

double getSensorMinRateHz(int index) {
    if (!available()) return 0.0;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return 0.0;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return 0.0;
    return (double)simple_jni::JniCaller<jdouble, jobject, jint>::invokeStatic(
        clazz, "getSensorMinRateHz", "(Landroid/content/Context;I)D", g_activity,
        (jint)index);
}

double getSensorMaxRateHz(int index) {
    if (!available()) return 0.0;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return 0.0;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return 0.0;
    return (double)simple_jni::JniCaller<jdouble, jobject, jint>::invokeStatic(
        clazz, "getSensorMaxRateHz", "(Landroid/content/Context;I)D", g_activity,
        (jint)index);
}

int isSensorAvailable(int ourType) {
    if (!available()) return -1;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return -1;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return -1;
    return simple_jni::JniCaller<jboolean, jobject, jint>::invokeStatic(
               clazz, "isSensorAvailable", "(Landroid/content/Context;I)Z", g_activity,
               (jint)ourType)
               ? 1
               : 0;
}

bool startSensor(int ourType, int rateHz) {
    if (!available() || !ensureBridgeBound()) return false;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return false;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return false;
    return simple_jni::JniCaller<jboolean, jobject, jint, jint>::invokeStatic(
               clazz, "startSensor", "(Landroid/content/Context;II)Z", g_activity,
               (jint)ourType, (jint)rateHz)
               == JNI_TRUE;
}

void stopSensor(int ourType) {
    if (!simple_jni::getVM()) return;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return;
    simple_jni::JniCaller<void, jint>::invokeStatic(clazz, "stopSensor", "(I)V",
                                                    (jint)ourType);
}

// ---- Callback registration ----

void setLocationCallback(LocationCallback callback) {
    g_locationCallback = callback;
}

void setTagCallback(TagCallback callback) {
    g_tagCallback = callback;
}

void setSensorCallback(SensorCallback callback) {
    g_sensorCallback = callback;
}

// ---- Device-level commands, connectivity, battery, secure store ----
//
// Event entry points defined by the owning .cc files (teardown-barrier
// re-validation happens there, next to the state they protect).
void devicejni_onBatteryChanged();
void devicejni_onConnectivityChanged();

extern "C" JNIEXPORT void JNICALL Java_com_arkui3_core_DeviceBridge_nativeOnBatteryChanged(
    JNIEnv* env, jobject thiz) {
    (void)env;
    (void)thiz;
    devicejni_onBatteryChanged();
}

extern "C" JNIEXPORT void JNICALL Java_com_arkui3_core_DeviceBridge_nativeOnConnectivityChanged(
    JNIEnv* env, jobject thiz) {
    (void)env;
    (void)thiz;
    devicejni_onConnectivityChanged();
}

namespace {

// String result of a Context-less static call; "" on failure.
std::string bridgeStringNoArg(JNIEnv* env, jclass clazz, const char* name) {
    jobject result = simple_jni::JniCaller<jobject>::invokeStatic(clazz, name, "()Ljava/lang/String;");
    if (!result) return "";
    const char* chars = env->GetStringUTFChars((jstring)result, nullptr);
    std::string out = chars ? chars : "";
    if (chars) env->ReleaseStringUTFChars((jstring)result, chars);
    env->DeleteLocalRef(result);
    return out;
}

// String result of a static call taking (Context, String).
std::string bridgeStringOneString(JNIEnv* env, jclass clazz, const char* name,
                                  const char* signature, const char* argument) {
    jstring javaArgument = env->NewStringUTF(argument ? argument : "");
    jobject result = simple_jni::JniCaller<jobject, jobject, jstring>::invokeStatic(
        clazz, name, signature, g_activity, javaArgument);
    std::string out;
    if (result) {
        const char* chars = env->GetStringUTFChars((jstring)result, nullptr);
        out = chars ? chars : "";
        if (chars) env->ReleaseStringUTFChars((jstring)result, chars);
        env->DeleteLocalRef(result);
    }
    env->DeleteLocalRef(javaArgument);
    return out;
}

// Result buffers for the two string-returning secure-store calls. Static
// storage: the callers copy immediately and the platform keeps one prompt
// in flight, so a single slot per call site is enough.
std::string g_secureEncryptResult;
std::string g_secureDecryptResult;

// Zero a buffer before reuse. std::string::clear() only resets the size — the
// bytes linger in the heap until the allocator reuses them. Decrypted
// plaintext must not outlive the caller's immediate copy.
static void wipeSecure(std::string& s) {
    if (!s.empty()) {
        std::fill(s.begin(), s.end(), '\0');
    }
    s.clear();
}

} // namespace

std::string getClipboardText() {
    if (!available()) return "";
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return "";
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return "";
    return bridgeStringNoArg(env, clazz, "getClipboardText");
}

bool setClipboardText(const char* text) {
    if (!available()) return false;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return false;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return false;
    jstring javaText = env->NewStringUTF(text ? text : "");
    const bool ok = simple_jni::JniCaller<jboolean, jobject, jstring>::invokeStatic(
                        clazz, "setClipboardText", "(Landroid/content/Context;Ljava/lang/String;)Z",
                        g_activity, javaText) == JNI_TRUE;
    env->DeleteLocalRef(javaText);
    return ok;
}

bool keepScreenOn(bool enabled) {
    if (!available()) return false;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return false;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return false;
    return simple_jni::JniCaller<jboolean, jobject, jboolean>::invokeStatic(
               clazz, "keepScreenOn", "(Landroid/content/Context;Z)Z",
               g_activity, enabled ? JNI_TRUE : JNI_FALSE) == JNI_TRUE;
}

bool setTorch(bool enabled) {
    if (!available()) return false;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return false;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return false;
    return simple_jni::JniCaller<jboolean, jboolean>::invokeStatic(
               clazz, "setTorch", "(Z)Z", enabled ? JNI_TRUE : JNI_FALSE) == JNI_TRUE;
}

bool openPermissionSettings() {
    if (!available()) return false;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return false;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return false;
    return simple_jni::JniCaller<jboolean>::invokeStatic(clazz, "openPermissionSettings", "()Z") == JNI_TRUE;
}

int getConnectivityType() {
    if (!available()) return 4;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return 4;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return 4;
    return (int)simple_jni::JniCaller<jint>::invokeStatic(clazz, "getConnectivityType", "()I");
}

int isConnectivityMetered() {
    if (!available()) return -1;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return -1;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return -1;
    return (int)simple_jni::JniCaller<jint>::invokeStatic(clazz, "isConnectivityMetered", "()I");
}

bool startConnectivityWatch() {
    if (!available()) return false;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return false;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return false;
    return simple_jni::JniCaller<jboolean>::invokeStatic(clazz, "startConnectivityWatch", "()Z") == JNI_TRUE;
}

void stopConnectivityWatch() {
    if (!simple_jni::getVM()) return;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return;
    simple_jni::JniCaller<void>::invokeStatic(clazz, "stopConnectivityWatch", "()V");
}

int getBatteryLevel() {
    if (!available()) return -1;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return -1;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return -1;
    return (int)simple_jni::JniCaller<jint>::invokeStatic(clazz, "getBatteryLevel", "()I");
}

int isBatteryCharging() {
    if (!available()) return -1;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return -1;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return -1;
    return (int)simple_jni::JniCaller<jint>::invokeStatic(clazz, "isBatteryCharging", "()I");
}

int getBatteryChargingType() {
    if (!available()) return 3;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return 3;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return 3;
    return (int)simple_jni::JniCaller<jint>::invokeStatic(clazz, "getBatteryChargingType", "()I");
}

int isPowerSaver() {
    if (!available()) return -1;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return -1;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return -1;
    return (int)simple_jni::JniCaller<jint>::invokeStatic(clazz, "isPowerSaver", "()I");
}

bool startBatteryWatch() {
    if (!available()) return false;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return false;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return false;
    return simple_jni::JniCaller<jboolean>::invokeStatic(clazz, "startBatteryWatch", "()Z") == JNI_TRUE;
}

void stopBatteryWatch() {
    if (!simple_jni::getVM()) return;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return;
    simple_jni::JniCaller<void>::invokeStatic(clazz, "stopBatteryWatch", "()V");
}

bool secureStoreGenerate(const char* alias) {
    if (!available()) return false;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return false;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return false;
    jstring javaAlias = env->NewStringUTF(alias ? alias : "");
    const bool ok = simple_jni::JniCaller<jboolean, jstring>::invokeStatic(
                        clazz, "secureStoreGenerate", "(Ljava/lang/String;)Z", javaAlias) == JNI_TRUE;
    env->DeleteLocalRef(javaAlias);
    return ok;
}

bool secureStoreHas(const char* alias) {
    if (!available()) return false;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return false;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return false;
    jstring javaAlias = env->NewStringUTF(alias ? alias : "");
    const bool ok = simple_jni::JniCaller<jboolean, jstring>::invokeStatic(
                        clazz, "secureStoreHas", "(Ljava/lang/String;)Z", javaAlias) == JNI_TRUE;
    env->DeleteLocalRef(javaAlias);
    return ok;
}

void secureStoreDelete(const char* alias) {
    if (!simple_jni::getVM()) return;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return;
    jstring javaAlias = env->NewStringUTF(alias ? alias : "");
    simple_jni::JniCaller<void, jstring>::invokeStatic(clazz, "secureStoreDelete", "(Ljava/lang/String;)V", javaAlias);
    env->DeleteLocalRef(javaAlias);
}

const char* secureStoreEncrypt(const char* alias, const char* plain) {
    if (!available()) return nullptr;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return nullptr;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return nullptr;
    jstring javaAlias = env->NewStringUTF(alias ? alias : "");
    jstring javaPlain = env->NewStringUTF(plain ? plain : "");
    jobject result = simple_jni::JniCaller<jobject, jstring, jstring>::invokeStatic(
        clazz, "secureStoreEncrypt", "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;",
        javaAlias, javaPlain);
    wipeSecure(g_secureEncryptResult);
    if (result) {
        const char* chars = env->GetStringUTFChars((jstring)result, nullptr);
        if (chars) {
            g_secureEncryptResult = chars;
            env->ReleaseStringUTFChars((jstring)result, chars);
        }
        env->DeleteLocalRef(result);
    }
    env->DeleteLocalRef(javaAlias);
    env->DeleteLocalRef(javaPlain);
    return g_secureEncryptResult.empty() ? nullptr : g_secureEncryptResult.c_str();
}

const char* secureStoreDecrypt(const char* alias, const char* cipherHex) {
    if (!available()) return nullptr;
    JNIEnv* env = simple_jni::getEnv();
    if (!env) return nullptr;
    jclass clazz = simple_jni::findClass(kBridgeClass);
    if (!clazz) return nullptr;
    jstring javaAlias = env->NewStringUTF(alias ? alias : "");
    jstring javaCipher = env->NewStringUTF(cipherHex ? cipherHex : "");
    jobject result = simple_jni::JniCaller<jobject, jstring, jstring>::invokeStatic(
        clazz, "secureStoreDecrypt", "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;",
        javaAlias, javaCipher);
    wipeSecure(g_secureDecryptResult);
    if (result) {
        const char* chars = env->GetStringUTFChars((jstring)result, nullptr);
        if (chars) {
            g_secureDecryptResult = chars;
            env->ReleaseStringUTFChars((jstring)result, chars);
        }
        env->DeleteLocalRef(result);
    }
    env->DeleteLocalRef(javaAlias);
    env->DeleteLocalRef(javaCipher);
    return g_secureDecryptResult.empty() ? nullptr : g_secureDecryptResult.c_str();
}

} // namespace devicejni
