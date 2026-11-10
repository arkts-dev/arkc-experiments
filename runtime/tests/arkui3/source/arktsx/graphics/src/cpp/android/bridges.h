/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#include <jni.h>

////////////////////////////////////////////////////////////////

void defaultFinalizer(void* ref);

////////////////////////////////////////////////////////////////

int loadVM(JavaVM *vm, JNIEnv *env);
bool unloadVM();
JNIEnv *getEnv();
JavaVM *getVM();
void setMainActivityHandle(jobject activity);

jclass findClass(const char *);
jmethodID getMethodID(jclass clazz, const char *method, const char *sig, bool isStatic);

////////////////////////////////////////////////////////////////

template <typename R, typename... Args>
struct JniCaller
{
    static R invoke(const char *className, const char *methodName, const char *methodSig, jobject self, Args... args) = delete;
    static R invokeStatic(const char *className, const char *methodName, const char *methodSig, Args... args) = delete;
};

template <typename... Args>
struct JniCaller<void, Args...>
{
    static void invoke(const char *className, const char *methodName, const char *methodSig, jobject self, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, false);
        JNIEnv* env = getEnv();
        env->CallVoidMethod(self, methodID, args...);
    }
    static void invokeStatic(const char *className, const char *methodName, const char *methodSig, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, true);
        getEnv()->CallStaticVoidMethod(clazz, methodID, args...);
    }
};

template <typename... Args>
struct JniCaller<jboolean, Args...>
{
    static jboolean invoke(const char *className, const char *methodName, const char *methodSig, jobject self, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallBooleanMethod(self, methodID, args...);
    }
    static jboolean invokeStatic(const char *className, const char *methodName, const char *methodSig, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, true);
        return getEnv()->CallStaticBooleanMethod(clazz, methodID, args...);
    }
};

template <typename... Args>
struct JniCaller<jbyte, Args...>
{
    static jbyte invoke(const char *className, const char *methodName, const char *methodSig, jobject self, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallByteMethod(self, methodID, args...);
    }
    static jbyte invokeStatic(const char *className, const char *methodName, const char *methodSig, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, true);
        return getEnv()->CallStaticByteMethod(clazz, methodID, args...);
    }
};

template <typename... Args>
struct JniCaller<jshort, Args...>
{
    static jshort invoke(const char *className, const char *methodName, const char *methodSig, jobject self, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallShortMethod(self, methodID, args...);
    }
    static jshort invokeStatic(const char *className, const char *methodName, const char *methodSig, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, true);
        return getEnv()->CallStaticShortMethod(clazz, methodID, args...);
    }
};

template <typename... Args>
struct JniCaller<jint, Args...>
{
    static jint invoke(const char *className, const char *methodName, const char *methodSig, jobject self, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallIntMethod(self, methodID, args...);
    }
    static jint invokeStatic(const char *className, const char *methodName, const char *methodSig, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, true);
        return getEnv()->CallStaticIntMethod(clazz, methodID, args...);
    }
};

template <typename... Args>
struct JniCaller<jlong, Args...>
{
    static jlong invoke(const char *className, const char *methodName, const char *methodSig, jobject self, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallLongMethod(self, methodID, args...);
    }
    static jlong invokeStatic(const char *className, const char *methodName, const char *methodSig, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, true);
        return getEnv()->CallStaticLongMethod(clazz, methodID, args...);
    }
};

template <typename... Args>
struct JniCaller<jfloat, Args...>
{
    static jfloat invoke(const char *className, const char *methodName, const char *methodSig, jobject self, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallFloatMethod(self, methodID, args...);
    }
    static jfloat invokeStatic(const char *className, const char *methodName, const char *methodSig, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, true);
        return getEnv()->CallStaticFloatMethod(clazz, methodID, args...);
    }
};

template <typename... Args>
struct JniCaller<jdouble, Args...>
{
    static jdouble invoke(const char *className, const char *methodName, const char *methodSig, jobject self, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallDoubleMethod(self, methodID, args...);
    }
    static jdouble invokeStatic(const char *className, const char *methodName, const char *methodSig, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, true);
        return getEnv()->CallStaticDoubleMethod(clazz, methodID, args...);
    }
};

template <typename... Args>
struct JniCaller<jobject, Args...>
{
    static jobject invoke(const char *className, const char *methodName, const char *methodSig, jobject self, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, false);
        return getEnv()->CallObjectMethod(self, methodID, args...);
    }
    static jobject invokeStatic(const char *className, const char *methodName, const char *methodSig, Args... args)
    {
        jclass clazz = findClass(className);
        jmethodID methodID = getMethodID(clazz, methodName, methodSig, true);
        return getEnv()->CallStaticObjectMethod(clazz, methodID, args...);
    }
};
