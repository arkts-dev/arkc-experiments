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

// Header-only shared JNI bridge.
//
// Included by native modules (graphics, haptics, device, …) that need
// to call Java SDK APIs via JNI.  Each .so that includes this header
// gets its own copy of the VM handle and class/method caches.
//
// Usage (per module):
//   1. #define SIMPLE_JNI_LOG_TAG "MyModule"  (optional, before include)
//   2. #include "android/simple-jni.h"
//   3. Call simple_jni::init(vm, env) once during module load.
//   4. Use simple_jni::getEnv(), simple_jni::findClass(), simple_jni::JniCaller<>, etc.
//
// The ForeignContext (JavaVM* + jobject Activity) is passed from ArkTS
// via @arktsx/utils foreignContext and stored here for convenient access.

#pragma once

#include <jni.h>
#include <mutex>
#include <string>
#include <unordered_map>
#include <map>
#include <tuple>
#include <cstdio>

#include <android/log.h>

// ---- Per-module log tag ----

#ifndef SIMPLE_JNI_LOG_TAG
#define SIMPLE_JNI_LOG_TAG "SimpleJNI"
#endif

#define SIMPLE_JNI_LOGE(fmt, ...) \
    __android_log_print(ANDROID_LOG_ERROR, SIMPLE_JNI_LOG_TAG, fmt, ##__VA_ARGS__)

// ---- Public API ----

namespace simple_jni {

// --- State (per-.so, process-wide JVM is shared) ---
// Instance-scoped is impossible: JNI_OnLoad and the JNI exports are static
// entry points with no receiver. Lifecycle: g_vm/g_classLoader are set once
// (JNI_OnLoad / setMainActivity) and never cleared — the process hosts one
// JVM and one activity for the library's lifetime. Thread safety: class and
// method caches are guarded by g_cacheMutex; the jobject globals are JNI
// global refs, which are thread-stable once published. KNOWN RELAXATION:
// setMainActivity() publishes g_mainActivity/g_classLoader outside
// g_cacheMutex — safe today because it runs on the main thread during
// activity create, before any consumer thread can race it; a future caller
// from another thread must take the mutex.
inline JavaVM *g_vm = nullptr;
inline std::mutex g_cacheMutex;
inline std::unordered_map<std::string, jclass> g_classes;
inline std::map<std::tuple<jclass, bool, std::string, std::string>, jmethodID> g_methods;
inline jobject g_mainActivity = nullptr;   // optional, set via setMainActivity()
inline jobject g_classLoader = nullptr;    // app loader, derived from g_mainActivity

// --- VM lifecycle ---

inline int init(JavaVM *vm, JNIEnv *env)
{
    if (!vm) return 1;
    g_vm = vm;
    if (!env && vm->AttachCurrentThreadAsDaemon(&env, nullptr) != 0) {
        fprintf(stderr, "[" SIMPLE_JNI_LOG_TAG "] Cannot attach current thread to JVM\n");
        return 2;
    }
    return 0;
}

// --- Thread-safe JNI env access ---

inline JNIEnv* getEnv()
{
    if (!g_vm) return nullptr;
    JNIEnv *env = nullptr;
    jint rc = g_vm->GetEnv(reinterpret_cast<void **>(&env), JNI_VERSION_1_6);
    if (rc == JNI_OK) return env;
    if (rc == JNI_EDETACHED) {
        if (g_vm->AttachCurrentThread(&env, nullptr) == JNI_OK) return env;
        SIMPLE_JNI_LOGE("getEnv: AttachCurrentThread failed");
    } else {
        SIMPLE_JNI_LOGE("getEnv: GetEnv returned %d", rc);
    }
    return nullptr;
}

inline JavaVM* getVM() { return g_vm; }

inline void shutdown()
{
    if (!g_vm) return;
    {
        std::lock_guard<std::mutex> lock(g_cacheMutex);
        JNIEnv *env = getEnv();
        if (env) {
            for (const auto &kv : g_classes)
                env->DeleteGlobalRef(kv.second);
        }
        g_classes.clear();
        g_methods.clear();
    }
    if (g_mainActivity) {
        JNIEnv *env = getEnv();
        if (env) env->DeleteGlobalRef(g_mainActivity);
        g_mainActivity = nullptr;
    }
    if (g_classLoader) {
        JNIEnv *env = getEnv();
        if (env) env->DeleteGlobalRef(g_classLoader);
        g_classLoader = nullptr;
    }
    g_vm->DetachCurrentThread();
    g_vm = nullptr;
}

// --- Activity handle ---

inline void setMainActivity(jobject activity) {
    if (g_mainActivity) getEnv()->DeleteGlobalRef(g_mainActivity);
    g_mainActivity = activity ? getEnv()->NewGlobalRef(activity) : nullptr;
}
inline jobject getMainActivity() { return g_mainActivity; }

// --- Thread-safe class cache ---

// The app's ClassLoader, derived from the stored Activity reference without
// FindClass: GetObjectClass/GetMethodID/CallObjectMethod on a held object
// reference resolve through that object's class, so they work on any
// attached thread. Call with g_cacheMutex held (findClass is the only caller).
inline jobject getAppClassLoader(JNIEnv *env)
{
    if (g_classLoader) return g_classLoader;
    if (!g_mainActivity) {
        SIMPLE_JNI_LOGE("getAppClassLoader: no activity ref (setForeignContext not called yet?)");
        return nullptr;
    }

    jclass activityClass = env->GetObjectClass(g_mainActivity);
    if (!activityClass) return nullptr;
    // Context.getClassLoader() — the loader that sees the app's dex files.
    jmethodID mid = env->GetMethodID(activityClass, "getClassLoader",
                                     "()Ljava/lang/ClassLoader;");
    env->DeleteLocalRef(activityClass);
    if (!mid) {
        if (env->ExceptionCheck()) env->ExceptionClear();
        SIMPLE_JNI_LOGE("getAppClassLoader: getClassLoader method not found");
        return nullptr;
    }
    jobject loader = env->CallObjectMethod(g_mainActivity, mid);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        SIMPLE_JNI_LOGE("getAppClassLoader: getClassLoader() threw");
        return nullptr;
    }
    if (!loader) {
        SIMPLE_JNI_LOGE("getAppClassLoader: getClassLoader() returned null");
        return nullptr;
    }
    g_classLoader = env->NewGlobalRef(loader);
    env->DeleteLocalRef(loader);
    return g_classLoader;
}

// FindClass resolves against the classloader of the calling thread. On a
// thread attached without Java frames (e.g. a pure-native render thread)
// that is the boot classloader, which cannot see app dex classes — the
// pending ClassNotFoundException then aborts under CheckJNI at the next JNI
// call. So: clear pending exceptions, and retry through the app loader.
inline jclass findClass(const char *className)
{
    std::lock_guard<std::mutex> lock(g_cacheMutex);
    auto it = g_classes.find(className);
    if (it != g_classes.end()) return it->second;

    JNIEnv *env = getEnv();
    if (!env) return nullptr;

    jclass local = env->FindClass(className);
    if (env->ExceptionCheck()) env->ExceptionClear();
    if (!local) {
        jobject loader = getAppClassLoader(env);
        if (loader) {
            // Class.forName is a public static on java.lang.Class — a boot
            // class FindClass can always resolve; initialize lazily.
            jclass classClass = env->FindClass("java/lang/Class");
            if (env->ExceptionCheck()) env->ExceptionClear();
            if (classClass) {
                jmethodID forName = env->GetStaticMethodID(
                    classClass, "forName",
                    "(Ljava/lang/String;ZLjava/lang/ClassLoader;)Ljava/lang/Class;");
                if (env->ExceptionCheck()) env->ExceptionClear();
                if (forName) {
                    // Class.forName takes the dotted binary name; the JNI
                    // spelling used by FindClass uses slashes.
                    std::string dotted(className);
                    for (char &c : dotted) {
                        if (c == '/') c = '.';
                    }
                    jstring name = env->NewStringUTF(dotted.c_str());
                    local = reinterpret_cast<jclass>(env->CallStaticObjectMethod(
                        classClass, forName, name, JNI_FALSE, loader));
                    env->DeleteLocalRef(name);
                    if (env->ExceptionCheck()) {
                        env->ExceptionClear();
                        local = nullptr;
                    }
                }
                env->DeleteLocalRef(classClass);
            }
        }
    }
    if (!local) {
        // Not caching the failure: a later call (after the activity ref
        // arrives, or from a thread with Java frames) may succeed.
        SIMPLE_JNI_LOGE("findClass: %s not found via FindClass or app classloader",
                        className);
        return nullptr;
    }
    jclass global = reinterpret_cast<jclass>(env->NewGlobalRef(local));
    env->DeleteLocalRef(local);
    g_classes[className] = global;
    return global;
}

// --- Object class (thin wrapper, not cached — caller holds the ref) ---

inline jclass getObjectClass(jobject obj) {
    return getEnv()->GetObjectClass(obj);
}

// --- Thread-safe method ID cache ---

inline jmethodID getMethodID(jclass clazz, const char *name, const char *sig, bool isStatic)
{
    std::lock_guard<std::mutex> lock(g_cacheMutex);
    auto key = std::make_tuple(clazz, isStatic, name, sig);
    auto it = g_methods.find(key);
    if (it == g_methods.end()) {
        jmethodID mid = isStatic
            ? getEnv()->GetStaticMethodID(clazz, name, sig)
            : getEnv()->GetMethodID(clazz, name, sig);
        g_methods[key] = mid;
        return mid;
    }
    return it->second;
}

inline jmethodID getStaticMethodID(jclass clazz, const char *name, const char *sig) {
    return getMethodID(clazz, name, sig, true);
}

// --- Global ref cleanup (suitable as Finalizable callback) ---

inline void releaseGlobalRef(void *ref) {
    if (ref) getEnv()->DeleteGlobalRef(reinterpret_cast<jobject>(ref));
}

// ---- Typed JNI caller ----

template <typename R, typename... Args>
struct JniCaller
{
    // By class name (caches findClass)
    static R invoke(const char *className, const char *methodName,
                    const char *methodSig, jobject self, Args... args) = delete;
    static R invokeStatic(const char *className, const char *methodName,
                          const char *methodSig, Args... args) = delete;
    // By jclass (for dynamically-obtained classes, e.g. getObjectClass)
    static R invoke(jclass clazz, const char *methodName,
                    const char *methodSig, jobject self, Args... args) = delete;
    static R invokeStatic(jclass clazz, const char *methodName,
                          const char *methodSig, Args... args) = delete;
};

// void
template <typename... Args>
struct JniCaller<void, Args...>
{
    static void invoke(const char *className, const char *methodName,
                       const char *methodSig, jobject self, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        getEnv()->CallVoidMethod(self, mid, args...);
    }
    static void invokeStatic(const char *className, const char *methodName,
                             const char *methodSig, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        getEnv()->CallStaticVoidMethod(clazz, mid, args...);
    }
    // By jclass
    static void invoke(jclass clazz, const char *methodName,
                       const char *methodSig, jobject self, Args... args) {
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        getEnv()->CallVoidMethod(self, mid, args...);
    }
    static void invokeStatic(jclass clazz, const char *methodName,
                             const char *methodSig, Args... args) {
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        getEnv()->CallStaticVoidMethod(clazz, mid, args...);
    }
};

// jboolean
template <typename... Args>
struct JniCaller<jboolean, Args...>
{
    static jboolean invoke(const char *className, const char *methodName,
                           const char *methodSig, jobject self, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallBooleanMethod(self, mid, args...);
    }
    static jboolean invokeStatic(const char *className, const char *methodName,
                                 const char *methodSig, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticBooleanMethod(clazz, mid, args...);
    }
    static jboolean invoke(jclass clazz, const char *methodName,
                           const char *methodSig, jobject self, Args... args) {
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallBooleanMethod(self, mid, args...);
    }
    static jboolean invokeStatic(jclass clazz, const char *methodName,
                                 const char *methodSig, Args... args) {
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticBooleanMethod(clazz, mid, args...);
    }
};

// jbyte
template <typename... Args>
struct JniCaller<jbyte, Args...>
{
    static jbyte invoke(const char *className, const char *methodName,
                        const char *methodSig, jobject self, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallByteMethod(self, mid, args...);
    }
    static jbyte invokeStatic(const char *className, const char *methodName,
                              const char *methodSig, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticByteMethod(clazz, mid, args...);
    }
    static jbyte invoke(jclass clazz, const char *methodName,
                          const char *methodSig, jobject self, Args... args) {
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallByteMethod(self, mid, args...);
    }
    static jbyte invokeStatic(jclass clazz, const char *methodName,
                                const char *methodSig, Args... args) {
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticByteMethod(clazz, mid, args...);
    }
};

// jshort
template <typename... Args>
struct JniCaller<jshort, Args...>
{
    static jshort invoke(const char *className, const char *methodName,
                         const char *methodSig, jobject self, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallShortMethod(self, mid, args...);
    }
    static jshort invokeStatic(const char *className, const char *methodName,
                               const char *methodSig, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticShortMethod(clazz, mid, args...);
    }
    static jshort invoke(jclass clazz, const char *methodName,
                          const char *methodSig, jobject self, Args... args) {
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallShortMethod(self, mid, args...);
    }
    static jshort invokeStatic(jclass clazz, const char *methodName,
                                const char *methodSig, Args... args) {
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticShortMethod(clazz, mid, args...);
    }
};

// jint
template <typename... Args>
struct JniCaller<jint, Args...>
{
    static jint invoke(const char *className, const char *methodName,
                       const char *methodSig, jobject self, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallIntMethod(self, mid, args...);
    }
    static jint invokeStatic(const char *className, const char *methodName,
                             const char *methodSig, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticIntMethod(clazz, mid, args...);
    }
    static jint invoke(jclass clazz, const char *methodName,
                          const char *methodSig, jobject self, Args... args) {
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallIntMethod(self, mid, args...);
    }
    static jint invokeStatic(jclass clazz, const char *methodName,
                                const char *methodSig, Args... args) {
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticIntMethod(clazz, mid, args...);
    }
};

// jlong
template <typename... Args>
struct JniCaller<jlong, Args...>
{
    static jlong invoke(const char *className, const char *methodName,
                        const char *methodSig, jobject self, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallLongMethod(self, mid, args...);
    }
    static jlong invokeStatic(const char *className, const char *methodName,
                              const char *methodSig, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticLongMethod(clazz, mid, args...);
    }
    static jlong invoke(jclass clazz, const char *methodName,
                          const char *methodSig, jobject self, Args... args) {
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallLongMethod(self, mid, args...);
    }
    static jlong invokeStatic(jclass clazz, const char *methodName,
                                const char *methodSig, Args... args) {
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticLongMethod(clazz, mid, args...);
    }
};

// jfloat
template <typename... Args>
struct JniCaller<jfloat, Args...>
{
    static jfloat invoke(const char *className, const char *methodName,
                         const char *methodSig, jobject self, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallFloatMethod(self, mid, args...);
    }
    static jfloat invokeStatic(const char *className, const char *methodName,
                               const char *methodSig, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticFloatMethod(clazz, mid, args...);
    }
    static jfloat invoke(jclass clazz, const char *methodName,
                          const char *methodSig, jobject self, Args... args) {
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallFloatMethod(self, mid, args...);
    }
    static jfloat invokeStatic(jclass clazz, const char *methodName,
                                const char *methodSig, Args... args) {
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticFloatMethod(clazz, mid, args...);
    }
};

// jdouble
template <typename... Args>
struct JniCaller<jdouble, Args...>
{
    static jdouble invoke(const char *className, const char *methodName,
                          const char *methodSig, jobject self, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallDoubleMethod(self, mid, args...);
    }
    static jdouble invokeStatic(const char *className, const char *methodName,
                                const char *methodSig, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticDoubleMethod(clazz, mid, args...);
    }
    static jdouble invoke(jclass clazz, const char *methodName,
                          const char *methodSig, jobject self, Args... args) {
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallDoubleMethod(self, mid, args...);
    }
    static jdouble invokeStatic(jclass clazz, const char *methodName,
                                const char *methodSig, Args... args) {
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticDoubleMethod(clazz, mid, args...);
    }
};

// jobject
template <typename... Args>
struct JniCaller<jobject, Args...>
{
    static jobject invoke(const char *className, const char *methodName,
                          const char *methodSig, jobject self, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallObjectMethod(self, mid, args...);
    }
    static jobject invokeStatic(const char *className, const char *methodName,
                                const char *methodSig, Args... args) {
        jclass clazz = findClass(className);
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticObjectMethod(clazz, mid, args...);
    }
    static jobject invoke(jclass clazz, const char *methodName,
                          const char *methodSig, jobject self, Args... args) {
        jmethodID mid = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallObjectMethod(self, mid, args...);
    }
    static jobject invokeStatic(jclass clazz, const char *methodName,
                                const char *methodSig, Args... args) {
        jmethodID mid = getStaticMethodID(clazz, methodName, methodSig);
        return getEnv()->CallStaticObjectMethod(clazz, mid, args...);
    }
};

} // namespace simple_jni
