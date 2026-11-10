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

#include "bridges.h"
#include "common-interop.h"
#include <android/log.h>

#define LOG_TAG "GraphicsAndroidColorFilter"

// ColorFilter factory methods

KNativePointer impl_ColorFilter_MakeMatrix(KInteropBuffer rowMajorData) {
    // Android uses ColorMatrix (4x5 matrix = 20 floats)
    JNIEnv* env = getEnv();

    // Create ColorMatrix object
    jclass colorMatrixClass = findClass("android/graphics/ColorMatrix");
    jmethodID colorMatrixConstructor = env->GetMethodID(colorMatrixClass, "<init>", "([F)V");

    // Create float array from the buffer
    jfloatArray jMatrixArray = env->NewFloatArray(20);
    env->SetFloatArrayRegion(jMatrixArray, 0, 20, reinterpret_cast<jfloat*>(rowMajorData.data));

    // Create ColorMatrix with the array
    jobject colorMatrixObj = env->NewObject(colorMatrixClass, colorMatrixConstructor, jMatrixArray);

    // Create ColorMatrixColorFilter from ColorMatrix
    jclass colorFilterClass = findClass("android/graphics/ColorMatrixColorFilter");
    jmethodID colorFilterConstructor = env->GetMethodID(colorFilterClass, "<init>", "(Landroid/graphics/ColorMatrix;)V");
    jobject colorFilterObj = env->NewObject(colorFilterClass, colorFilterConstructor, colorMatrixObj);

    // Create global reference to keep the ColorFilter alive
    jobject globalRef = env->NewGlobalRef(colorFilterObj);

    env->DeleteLocalRef(jMatrixArray);
    env->DeleteLocalRef(colorMatrixObj);
    env->DeleteLocalRef(colorFilterObj);

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ColorFilter_MakeMatrix: created ColorMatrixColorFilter %p", (void*)globalRef);

    return reinterpret_cast<KNativePointer>(globalRef);
}
KOALA_INTEROP_1(ColorFilter_MakeMatrix, KNativePointer, KInteropBuffer)

KNativePointer impl_ColorFilter_MakeHSLAMatrix(KFloat rowMajor[20]) {
    // Android uses ColorMatrix (4x5 matrix = 20 floats)
    JNIEnv* env = getEnv();

    // Create ColorMatrix object
    jclass colorMatrixClass = findClass("android/graphics/ColorMatrix");
    jmethodID colorMatrixConstructor = env->GetMethodID(colorMatrixClass, "<init>", "([F)V");

    // Create float array from the array
    jfloatArray jMatrixArray = env->NewFloatArray(20);
    env->SetFloatArrayRegion(jMatrixArray, 0, 20, reinterpret_cast<jfloat*>(rowMajor));

    // Create ColorMatrix with the array
    jobject colorMatrixObj = env->NewObject(colorMatrixClass, colorMatrixConstructor, jMatrixArray);

    // Create ColorMatrixColorFilter from ColorMatrix
    jclass colorFilterClass = findClass("android/graphics/ColorMatrixColorFilter");
    jmethodID colorFilterConstructor = env->GetMethodID(colorFilterClass, "<init>", "(Landroid/graphics/ColorMatrix;)V");
    jobject colorFilterObj = env->NewObject(colorFilterClass, colorFilterConstructor, colorMatrixObj);

    // Create global reference to keep the ColorFilter alive
    jobject globalRef = env->NewGlobalRef(colorFilterObj);

    env->DeleteLocalRef(jMatrixArray);
    env->DeleteLocalRef(colorMatrixObj);
    env->DeleteLocalRef(colorFilterObj);

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ColorFilter_MakeHSLAMatrix: created ColorMatrixColorFilter %p", (void*)globalRef);

    return reinterpret_cast<KNativePointer>(globalRef);
}
KOALA_INTEROP_1(ColorFilter_MakeHSLAMatrix, KNativePointer, KFloat*)

KNativePointer impl_ColorFilter_MakeBlend(KInt color, KInt modeInt) {
    // Android's PorterDuffColorFilter for blending
    JNIEnv* env = getEnv();

    // Get PorterDuff mode
    jclass porterDuffClass = findClass("android/graphics/PorterDuff$Mode");
    jfieldID modeField = nullptr;

    // Map blend mode to PorterDuff mode
    switch (modeInt) {
        case 0: modeField = env->GetStaticFieldID(porterDuffClass, "CLEAR", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 1: modeField = env->GetStaticFieldID(porterDuffClass, "SRC", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 2: modeField = env->GetStaticFieldID(porterDuffClass, "DST", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 3: modeField = env->GetStaticFieldID(porterDuffClass, "SRC_OVER", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 4: modeField = env->GetStaticFieldID(porterDuffClass, "DST_OVER", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 5: modeField = env->GetStaticFieldID(porterDuffClass, "SRC_IN", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 6: modeField = env->GetStaticFieldID(porterDuffClass, "DST_IN", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 7: modeField = env->GetStaticFieldID(porterDuffClass, "SRC_OUT", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 8: modeField = env->GetStaticFieldID(porterDuffClass, "DST_OUT", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 9: modeField = env->GetStaticFieldID(porterDuffClass, "SRC_ATOP", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 10: modeField = env->GetStaticFieldID(porterDuffClass, "DST_ATOP", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 11: modeField = env->GetStaticFieldID(porterDuffClass, "XOR", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 16: modeField = env->GetStaticFieldID(porterDuffClass, "DARKEN", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 17: modeField = env->GetStaticFieldID(porterDuffClass, "LIGHTEN", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 13: modeField = env->GetStaticFieldID(porterDuffClass, "MULTIPLY", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 14: modeField = env->GetStaticFieldID(porterDuffClass, "SCREEN", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 15: modeField = env->GetStaticFieldID(porterDuffClass, "ADD", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 12: modeField = env->GetStaticFieldID(porterDuffClass, "OVERLAY", "Landroid/graphics/PorterDuff$Mode;"); break;
        default: modeField = env->GetStaticFieldID(porterDuffClass, "SRC_OVER", "Landroid/graphics/PorterDuff$Mode;"); break;
    }

    jobject modeObj = modeField ? env->GetStaticObjectField(porterDuffClass, modeField) : nullptr;

    // Create PorterDuffColorFilter
    jclass colorFilterClass = findClass("android/graphics/PorterDuffColorFilter");
    jmethodID colorFilterConstructor = env->GetMethodID(colorFilterClass, "<init>", "(ILandroid/graphics/PorterDuff$Mode;)V");
    jobject colorFilterObj = env->NewObject(colorFilterClass, colorFilterConstructor, static_cast<jint>(color), modeObj);

    // Create global reference to keep the ColorFilter alive
    jobject globalRef = env->NewGlobalRef(colorFilterObj);

    env->DeleteLocalRef(colorFilterObj);

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ColorFilter_MakeBlend: created PorterDuffColorFilter %p color=0x%x mode=%d", (void*)globalRef, color, modeInt);

    return reinterpret_cast<KNativePointer>(globalRef);
}
KOALA_INTEROP_DIRECT_2(ColorFilter_MakeBlend, KNativePointer, KInt, KInt)

// Finalizer
KNativePointer impl_ColorFilter_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&defaultFinalizer);
}
KOALA_INTEROP_DIRECT_0(ColorFilter_GetFinalizer, KNativePointer)
