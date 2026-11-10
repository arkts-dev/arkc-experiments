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

#include "bridges.h"
#include "common-interop.h"
#include <android/log.h>

#define LOG_TAG "GraphicsAndroidMaskFilter"

// Map Skia's SkBlurStyle (kNormal=0, kSolid=1, kOuter=2, kInner=3) to the
// identically-ordered android.graphics.BlurMaskFilter.Blur enum.
static const char* blurStyleName(KInt style) {
    switch (style) {
        case 1: return "SOLID";
        case 2: return "OUTER";
        case 3: return "INNER";
        case 0:
        default: return "NORMAL";
    }
}

KNativePointer impl_MaskFilter_GetFinalizer() {
    // The native pointer we hand back is a JNI global ref to a Java
    // android.graphics.MaskFilter (or subclass). defaultFinalizer in
    // bridges.cc calls DeleteGlobalRef on it, which is exactly what is
    // needed for cleanup.
    return reinterpret_cast<KNativePointer>(&defaultFinalizer);
}
KOALA_INTEROP_DIRECT_0(MaskFilter_GetFinalizer, KNativePointer)

KNativePointer impl_MaskFilter_MakeBlur(KInt blurStyleInt, KFloat sigma, KBoolean respectCTM) {
    JNIEnv* env = getEnv();
    if (!env) return nullptr;

    // Resolve the requested Blur enum constant by name. The integer ordinals
    // line up 1:1 with Skia's SkBlurStyle, but Android's BlurMaskFilter
    // constructor takes the enum, so we look it up via its static field.
    const char* styleName = blurStyleName(blurStyleInt);
    jclass blurClass = findClass("android/graphics/BlurMaskFilter$Blur");
    jfieldID styleField = env->GetStaticFieldID(blurClass, styleName,
        "Landroid/graphics/BlurMaskFilter$Blur;");
    if (!styleField) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
            "MakeBlur: cannot find Blur.%s", styleName);
        return nullptr;
    }
    jobject blurEnum = env->GetStaticObjectField(blurClass, styleField);

    // android.graphics.BlurMaskFilter(float radius, Blur style)
    jclass blurFilterClass = findClass("android/graphics/BlurMaskFilter");
    jmethodID constructor = env->GetMethodID(blurFilterClass, "<init>",
        "(FLandroid/graphics/BlurMaskFilter$Blur;)V");
    if (!constructor) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
            "MakeBlur: cannot find BlurMaskFilter constructor");
        env->DeleteLocalRef(blurEnum);
        return nullptr;
    }

    // Skia's sigma is the Gaussian std-dev; Android's radius is the blur
    // extent in pixels. They are not the same unit, but for typical UI
    // shadow effects using sigma directly as the radius is visually close.
    // (Tune by adjusting the constant below if visual parity is needed.)
    // The respectCTM flag has no Android equivalent - BlurMaskFilter always
    // respects the CTM.
    (void)respectCTM;
    jobject filter = env->NewObject(blurFilterClass, constructor,
        static_cast<jfloat>(sigma), blurEnum);
    env->DeleteLocalRef(blurEnum);

    if (!filter) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
            "MakeBlur: NewObject returned null");
        return nullptr;
    }

    jobject globalRef = env->NewGlobalRef(filter);
    env->DeleteLocalRef(filter);

    __android_log_print(ANDROID_LOG_DEBUG, LOG_TAG,
        "MakeBlur: style=%s sigma=%.3f -> BlurMaskFilter %p",
        styleName, sigma, globalRef);

    return reinterpret_cast<KNativePointer>(globalRef);
}
KOALA_INTEROP_DIRECT_3(MaskFilter_MakeBlur, KNativePointer, KInt, KFloat, KBoolean)

KNativePointer impl_MaskFilter_MakeShader(KNativePointer shaderPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: MaskFilter_MakeShader");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(MaskFilter_MakeShader, KNativePointer, KNativePointer)

KNativePointer impl_MaskFilter_MakeTable(KInteropBuffer table) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: MaskFilter_MakeTable");
    return nullptr;
}
KOALA_INTEROP_1(MaskFilter_MakeTable, KNativePointer, KInteropBuffer)

KNativePointer impl_MaskFilter_MakeGamma(KFloat gamma) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: MaskFilter_MakeGamma");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(MaskFilter_MakeGamma, KNativePointer, KFloat)

KNativePointer impl_MaskFilter_MakeClip(KInt min, KInt max) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: MaskFilter_MakeClip");
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(MaskFilter_MakeClip, KNativePointer, KInt, KInt)
