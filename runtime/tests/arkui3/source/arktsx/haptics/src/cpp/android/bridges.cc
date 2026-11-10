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

#include <cstdio>
#include <jni.h>
#include "bridges.h"
#include "common-interop.h"
#include <mutex>
#include <unordered_map>
#include <map>
#include <tuple>

#include <android/log.h>

KOALA_ANI_INTEROP_MODULE_CLASSPATH(HapticsNativeModule, "arktsx.haptics.generated.framework.HapticsNativeModule")

static JavaVM *currentVM = nullptr;
static thread_local JNIEnv *currentEnv = nullptr;

static std::mutex jniCacheMutex;
std::unordered_map<std::string, jclass> classes;
std::map<std::tuple<jclass, bool, std::string, std::string>, jmethodID> methods;

void defaultFinalizer(void *ref)
{
    getEnv()->DeleteGlobalRef(reinterpret_cast<jobject>(ref));
}

int loadVM(JavaVM *vm, JNIEnv *env)
{
    if (vm)
    {
        currentVM = vm;
        if (!env && vm->AttachCurrentThreadAsDaemon(&env, nullptr) != 0)
        {
            fprintf(stderr, "Cannot attach current thread to JVM\n");
            return 1;
        }
        else
        {
            currentEnv = env;
        }
        return 0;
    }
    return 2;
}
bool unloadVM()
{
    if (currentVM && currentEnv)
    {
        for (const auto &kv : classes)
        {
            currentEnv->DeleteGlobalRef(kv.second);
        }
        currentVM->DetachCurrentThread();
    }
    currentVM = nullptr;
    currentEnv = nullptr;
    return true;
}
JNIEnv *getEnv()
{
    if (currentVM == nullptr)
    {
        return nullptr;
    }
    JNIEnv *env = nullptr;
    // GetEnv is the JVM's source of truth for "is this thread attached?".
    // It returns JNI_OK if the calling thread is attached, JNI_EDETACHED if not.
    // We deliberately do NOT trust the cached thread_local currentEnv here:
    // the ArkTS runtime (libarkruntime) and the JVM daemon-thread reaper can
    // detach a worker thread out from under us, which would leave our cached
    // pointer dangling and cause CheckJNI to abort with:
    //   "a thread is making JNI calls without being attached"
    // GetEnv is cheap (TLS lookup), so asking every time is both safe and
    // effectively free.
    jint rc = currentVM->GetEnv(reinterpret_cast<void **>(&env), JNI_VERSION_1_6);
    if (rc == JNI_OK)
    {
        return env;
    }
    if (rc == JNI_EDETACHED)
    {
        if (currentVM->AttachCurrentThread(&env, nullptr) == JNI_OK)
        {
            return env;
        }
        __android_log_print(ANDROID_LOG_ERROR, "HapticsAndroid",
                            "getEnv: AttachCurrentThread failed");
    }
    else
    {
        __android_log_print(ANDROID_LOG_ERROR, "HapticsAndroid",
                            "getEnv: GetEnv returned %d", rc);
    }
    return nullptr;
}
JavaVM *getVM()
{
    return currentVM;
}

jclass findClass(const char *className)
{
    std::lock_guard<std::mutex> lock(jniCacheMutex);
    auto it = classes.find(className);
    if (it == classes.end())
    {
        auto result = getEnv()->FindClass(className);
        classes[className] = reinterpret_cast<jclass>(getEnv()->NewGlobalRef(result));
        return result;
    }
    else
    {
        return it->second;
    }
}
jmethodID getMethodID(jclass clazz, const char *method, const char *sig, bool isStatic)
{
    std::lock_guard<std::mutex> lock(jniCacheMutex);
    auto key = std::make_tuple(clazz, isStatic, method, sig);
    auto it = methods.find(key);
    if (it == methods.end())
    {
        auto result = isStatic ? getEnv()->GetStaticMethodID(clazz, method, sig) : getEnv()->GetMethodID(clazz, method, sig);
        methods[key] = result;
        return result;
    }
    else
    {
        return it->second;
    }
}
