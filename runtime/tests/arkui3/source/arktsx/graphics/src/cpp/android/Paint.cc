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

#define LOG_TAG "GraphicsAndroidPaint"

// Factory methods

KNativePointer impl_Paint_Make() {
    jclass paintClass = findClass("android/graphics/Paint");
    jmethodID paintConstructor = getEnv()->GetMethodID(paintClass, "<init>", "()V");
    jobject paint = getEnv()->NewObject(paintClass, paintConstructor);
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(paint));
}
KOALA_INTEROP_DIRECT_0(Paint_Make, KNativePointer)

KNativePointer impl_Paint_Clone(KNativePointer paintPtr) {
    jobject source = reinterpret_cast<jobject>(paintPtr);
    jclass paintClass = getEnv()->GetObjectClass(source);
    jmethodID constructor = getEnv()->GetMethodID(paintClass, "<init>", "(Landroid/graphics/Paint;)V");
    jobject paint = getEnv()->NewObject(paintClass, constructor, source);
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(paint));
}
KOALA_INTEROP_DIRECT_1(Paint_Clone, KNativePointer, KNativePointer)

KBoolean impl_Paint_Equals(KNativePointer aPtr, KNativePointer bPtr) {
    // Android Paint doesn't have equals(), compare object references
    return reinterpret_cast<jobject>(aPtr) == reinterpret_cast<jobject>(bPtr);
}
KOALA_INTEROP_DIRECT_2(Paint_Equals, KBoolean, KNativePointer, KNativePointer)

void impl_Paint_Reset(KNativePointer paintPtr) {
    JniCaller<void>::invoke(
        "android/graphics/Paint", "reset",
        "()V",
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_V1(Paint_Reset, KNativePointer)

// Property getters/setters

KBoolean impl_Paint_GetIsAntiAlias(KNativePointer paintPtr) {
    return JniCaller<jboolean>::invoke(
        "android/graphics/Paint", "isAntiAlias",
        "()Z",
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_1(Paint_GetIsAntiAlias, KBoolean, KNativePointer)

void impl_Paint_SetIsAntiAlias(KNativePointer paintPtr, KBoolean value) {
    JniCaller<void, jboolean>::invoke(
        "android/graphics/Paint", "setAntiAlias",
        "(Z)V",
        reinterpret_cast<jobject>(paintPtr),
        static_cast<jboolean>(value));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetIsAntiAlias, KNativePointer, KBoolean)

KBoolean impl_Paint_GetIsDither(KNativePointer paintPtr) {
    return JniCaller<jboolean>::invoke(
        "android/graphics/Paint", "isDither",
        "()Z",
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_1(Paint_GetIsDither, KBoolean, KNativePointer)

void impl_Paint_SetIsDither(KNativePointer paintPtr, KBoolean value) {
    JniCaller<void, jboolean>::invoke(
        "android/graphics/Paint", "setDither",
        "(Z)V",
        reinterpret_cast<jobject>(paintPtr),
        static_cast<jboolean>(value));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetIsDither, KNativePointer, KBoolean)

KInt impl_Paint_GetColor(KNativePointer paintPtr) {
    return JniCaller<jint>::invoke(
        "android/graphics/Paint", "getColor",
        "()I",
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_1(Paint_GetColor, KInt, KNativePointer)

void impl_Paint_SetColor(KNativePointer paintPtr, KInt color) {
    JniCaller<void, jint>::invoke(
        "android/graphics/Paint", "setColor",
        "(I)V",
        reinterpret_cast<jobject>(paintPtr),
        static_cast<jint>(color));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetColor, KNativePointer, KInt)

void impl_Paint_GetColor4f(KNativePointer paintPtr, KFloat resultPtr[4]) {
    jint color = JniCaller<jint>::invoke(
        "android/graphics/Paint", "getColor",
        "()I",
        reinterpret_cast<jobject>(paintPtr));

    // Convert ARGB int to RGBA float array
    resultPtr[0] = static_cast<KFloat>(((color >> 16) & 0xFF) / 255.0f); // R
    resultPtr[1] = static_cast<KFloat>(((color >> 8) & 0xFF) / 255.0f);  // G
    resultPtr[2] = static_cast<KFloat>((color & 0xFF) / 255.0f);         // B
    resultPtr[3] = static_cast<KFloat>(((color >> 24) & 0xFF) / 255.0f); // A
}
KOALA_INTEROP_V2(Paint_GetColor4f, KNativePointer, KFloat*)

void impl_Paint_SetColor4f(KNativePointer paintPtr, KFloat color4f[4]) {
    // Convert RGBA float array to ARGB int
    jint r = static_cast<jint>(color4f[0] * 255.0f);
    jint g = static_cast<jint>(color4f[1] * 255.0f);
    jint b = static_cast<jint>(color4f[2] * 255.0f);
    jint a = static_cast<jint>(color4f[3] * 255.0f);
    jint color = (a << 24) | (r << 16) | (g << 8) | b;

    JniCaller<void, jint>::invoke(
        "android/graphics/Paint", "setColor",
        "(I)V",
        reinterpret_cast<jobject>(paintPtr), color);
}
KOALA_INTEROP_V2(Paint_SetColor4f, KNativePointer, KFloat*)

KFloat impl_Paint_GetAlpha(KNativePointer paintPtr) {
    jint color = JniCaller<jint>::invoke(
        "android/graphics/Paint", "getColor",
        "()I",
        reinterpret_cast<jobject>(paintPtr));
    return static_cast<KFloat>(((color >> 24) & 0xFF) / 255.0f);
}
KOALA_INTEROP_DIRECT_1(Paint_GetAlpha, KFloat, KNativePointer)

void impl_Paint_SetAlpha(KNativePointer paintPtr, KFloat alpha) {
    jint a = static_cast<jint>(alpha * 255.0f);
    jint color = JniCaller<jint>::invoke(
        "android/graphics/Paint", "getColor",
        "()I",
        reinterpret_cast<jobject>(paintPtr));
    // Preserve RGB, set new alpha
    jint newColor = (a << 24) | (color & 0x00FFFFFF);
    JniCaller<void, jint>::invoke(
        "android/graphics/Paint", "setColor",
        "(I)V",
        reinterpret_cast<jobject>(paintPtr), newColor);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetAlpha, KNativePointer, KFloat)

KInt impl_Paint_GetMode(KNativePointer paintPtr) {
    return JniCaller<jint>::invoke(
        "android/graphics/Paint", "getStyle",
        "()Landroid/graphics/Paint$Style;",
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_1(Paint_GetMode, KInt, KNativePointer)

void impl_Paint_SetMode(KNativePointer paintPtr, KInt mode) {
    // mode is Paint.Style enum value: 0=FILL, 1=STROKE, 3=FILL_AND_STROKE
    jclass styleClass = findClass("android/graphics/Paint$Style");
    jobject styleObj = nullptr;
    if (mode == 0) {
        styleObj = getEnv()->GetStaticObjectField(styleClass,
            getEnv()->GetStaticFieldID(styleClass, "FILL", "Landroid/graphics/Paint$Style;"));
    } else if (mode == 1) {
        styleObj = getEnv()->GetStaticObjectField(styleClass,
            getEnv()->GetStaticFieldID(styleClass, "STROKE", "Landroid/graphics/Paint$Style;"));
    } else {
        styleObj = getEnv()->GetStaticObjectField(styleClass,
            getEnv()->GetStaticFieldID(styleClass, "FILL_AND_STROKE", "Landroid/graphics/Paint$Style;"));
    }
    JniCaller<void, jobject>::invoke(
        "android/graphics/Paint", "setStyle",
        "(Landroid/graphics/Paint$Style;)V",
        reinterpret_cast<jobject>(paintPtr), styleObj);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetMode, KNativePointer, KInt)

KFloat impl_Paint_GetStrokeWidth(KNativePointer paintPtr) {
    return JniCaller<jfloat>::invoke(
        "android/graphics/Paint", "getStrokeWidth",
        "()F",
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_1(Paint_GetStrokeWidth, KFloat, KNativePointer)

void impl_Paint_SetStrokeWidth(KNativePointer paintPtr, KFloat width) {
    JniCaller<void, jfloat>::invoke(
        "android/graphics/Paint", "setStrokeWidth",
        "(F)V",
        reinterpret_cast<jobject>(paintPtr),
        static_cast<jfloat>(width));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetStrokeWidth, KNativePointer, KFloat)

KFloat impl_Paint_GetStrokeMiter(KNativePointer paintPtr) {
    return JniCaller<jfloat>::invoke(
        "android/graphics/Paint", "getStrokeMiter",
        "()F",
        reinterpret_cast<jobject>(paintPtr));
}
KOALA_INTEROP_DIRECT_1(Paint_GetStrokeMiter, KFloat, KNativePointer)

void impl_Paint_SetStrokeMiter(KNativePointer paintPtr, KFloat miter) {
    JniCaller<void, jfloat>::invoke(
        "android/graphics/Paint", "setStrokeMiter",
        "(F)V",
        reinterpret_cast<jobject>(paintPtr),
        static_cast<jfloat>(miter));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetStrokeMiter, KNativePointer, KFloat)

KInt impl_Paint_GetStrokeCap(KNativePointer paintPtr) {
    jobject cap = JniCaller<jobject>::invoke(
        "android/graphics/Paint", "getStrokeCap",
        "()Landroid/graphics/Paint$Cap;",
        reinterpret_cast<jobject>(paintPtr));
    // Convert object to enum ordinal
    jclass capClass = getEnv()->GetObjectClass(cap);
    jint ordinal = getEnv()->CallIntMethod(cap, getEnv()->GetMethodID(capClass, "ordinal", "()I"));
    getEnv()->DeleteLocalRef(cap);
    getEnv()->DeleteLocalRef(capClass);
    return ordinal;
}
KOALA_INTEROP_DIRECT_1(Paint_GetStrokeCap, KInt, KNativePointer)

void impl_Paint_SetStrokeCap(KNativePointer paintPtr, KInt cap) {
    jclass capClass = findClass("android/graphics/Paint$Cap");
    jobject capObj = nullptr;
    // Get enum values: 0=BUTT, 1=ROUND, 2=SQUARE
    jfieldID fieldId = nullptr;
    switch (cap) {
        case 0: fieldId = getEnv()->GetStaticFieldID(capClass, "BUTT", "Landroid/graphics/Paint$Cap;"); break;
        case 1: fieldId = getEnv()->GetStaticFieldID(capClass, "ROUND", "Landroid/graphics/Paint$Cap;"); break;
        case 2: fieldId = getEnv()->GetStaticFieldID(capClass, "SQUARE", "Landroid/graphics/Paint$Cap;"); break;
    }
    if (fieldId) {
        capObj = getEnv()->GetStaticObjectField(capClass, fieldId);
    }
    JniCaller<void, jobject>::invoke(
        "android/graphics/Paint", "setStrokeCap",
        "(Landroid/graphics/Paint$Cap;)V",
        reinterpret_cast<jobject>(paintPtr), capObj);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetStrokeCap, KNativePointer, KInt)

KInt impl_Paint_GetStrokeJoin(KNativePointer paintPtr) {
    jobject join = JniCaller<jobject>::invoke(
        "android/graphics/Paint", "getStrokeJoin",
        "()Landroid/graphics/Paint$Join;",
        reinterpret_cast<jobject>(paintPtr));
    jclass joinClass = getEnv()->GetObjectClass(join);
    jint ordinal = getEnv()->CallIntMethod(join, getEnv()->GetMethodID(joinClass, "ordinal", "()I"));
    getEnv()->DeleteLocalRef(join);
    getEnv()->DeleteLocalRef(joinClass);
    return ordinal;
}
KOALA_INTEROP_DIRECT_1(Paint_GetStrokeJoin, KInt, KNativePointer)

void impl_Paint_SetStrokeJoin(KNativePointer paintPtr, KInt join) {
    jclass joinClass = findClass("android/graphics/Paint$Join");
    jobject joinObj = nullptr;
    jfieldID fieldId = nullptr;
    switch (join) {
        case 0: fieldId = getEnv()->GetStaticFieldID(joinClass, "MITER", "Landroid/graphics/Paint$Join;"); break;
        case 1: fieldId = getEnv()->GetStaticFieldID(joinClass, "ROUND", "Landroid/graphics/Paint$Join;"); break;
        case 2: fieldId = getEnv()->GetStaticFieldID(joinClass, "BEVEL", "Landroid/graphics/Paint$Join;"); break;
    }
    if (fieldId) {
        joinObj = getEnv()->GetStaticObjectField(joinClass, fieldId);
    }
    JniCaller<void, jobject>::invoke(
        "android/graphics/Paint", "setStrokeJoin",
        "(Landroid/graphics/Paint$Join;)V",
        reinterpret_cast<jobject>(paintPtr), joinObj);
}
KOALA_INTEROP_DIRECT_V2(Paint_SetStrokeJoin, KNativePointer, KInt)

// BlendMode - Android uses PorterDuff.Mode which is similar
KInt impl_Paint_GetBlendMode(KNativePointer paintPtr) {
    jobject xfermode = JniCaller<jobject>::invoke(
        "android/graphics/Paint", "getXfermode",
        "()Landroid/graphics/Xfermode;",
        reinterpret_cast<jobject>(paintPtr));
    if (xfermode == nullptr) return 0; // Default blend mode
    // Try to get PorterDuff mode
    getEnv()->DeleteLocalRef(xfermode);
    return 0;
}
KOALA_INTEROP_DIRECT_1(Paint_GetBlendMode, KInt, KNativePointer)

void impl_Paint_SetBlendMode(KNativePointer paintPtr, KInt blendMode) {
    // For API 29+, use setBlendMode() instead of deprecated setXfermode()
    // Map BlendMode to BlendMode enum (API 29+) or fall back to PorterDuff.Mode

    // First try to use the modern BlendMode API (API 29+)
    jclass blendModeClass = nullptr;
    jfieldID modeField = nullptr;

    // Try BlendMode class first (API 29+)
    blendModeClass = findClass("android/graphics/BlendMode");
    if (blendModeClass != nullptr) {
        // Map blendMode values to Android BlendMode enum
        switch (blendMode) {
            case 0: modeField = getEnv()->GetStaticFieldID(blendModeClass, "CLEAR", "Landroid/graphics/BlendMode;"); break;
            case 1: modeField = getEnv()->GetStaticFieldID(blendModeClass, "SRC", "Landroid/graphics/BlendMode;"); break;
            case 2: modeField = getEnv()->GetStaticFieldID(blendModeClass, "DST", "Landroid/graphics/BlendMode;"); break;
            case 3: modeField = getEnv()->GetStaticFieldID(blendModeClass, "SRC_OVER", "Landroid/graphics/BlendMode;"); break;
            case 4: modeField = getEnv()->GetStaticFieldID(blendModeClass, "DST_OVER", "Landroid/graphics/BlendMode;"); break;
            case 5: modeField = getEnv()->GetStaticFieldID(blendModeClass, "SRC_IN", "Landroid/graphics/BlendMode;"); break;
            case 6: modeField = getEnv()->GetStaticFieldID(blendModeClass, "DST_IN", "Landroid/graphics/BlendMode;"); break;
            case 7: modeField = getEnv()->GetStaticFieldID(blendModeClass, "SRC_OUT", "Landroid/graphics/BlendMode;"); break;
            case 8: modeField = getEnv()->GetStaticFieldID(blendModeClass, "DST_OUT", "Landroid/graphics/BlendMode;"); break;
            case 9: modeField = getEnv()->GetStaticFieldID(blendModeClass, "SRC_ATOP", "Landroid/graphics/BlendMode;"); break;
            case 10: modeField = getEnv()->GetStaticFieldID(blendModeClass, "DST_ATOP", "Landroid/graphics/BlendMode;"); break;
            case 11: modeField = getEnv()->GetStaticFieldID(blendModeClass, "XOR", "Landroid/graphics/BlendMode;"); break;
            case 16: modeField = getEnv()->GetStaticFieldID(blendModeClass, "MULTIPLY", "Landroid/graphics/BlendMode;"); break;
            case 14: modeField = getEnv()->GetStaticFieldID(blendModeClass, "SCREEN", "Landroid/graphics/BlendMode;"); break;
            case 13: modeField = getEnv()->GetStaticFieldID(blendModeClass, "ADD", "Landroid/graphics/BlendMode;"); break;
        }

        if (modeField != nullptr) {
            jobject modeObj = getEnv()->GetStaticObjectField(blendModeClass, modeField);
            // Use modern setBlendMode() that returns BlendMode (API 29+)
            JniCaller<void, jobject>::invoke(
                "android/graphics/Paint", "setBlendMode",
                "(Landroid/graphics/BlendMode;)V",
                reinterpret_cast<jobject>(paintPtr), modeObj);
            getEnv()->DeleteLocalRef(modeObj);
            return;
        }
    }

    // Fall back to deprecated Xfermode API for older Android versions
    jclass porterDuffClass = findClass("android/graphics/PorterDuff$Mode");
    jclass xfermodeClass = findClass("android/graphics/PorterDuffXfermode");

    // Map BlendMode to PorterDuff.Mode
    switch (blendMode) {
        case 0: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "CLEAR", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 1: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "SRC", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 2: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "DST", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 3: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "SRC_OVER", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 4: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "DST_OVER", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 5: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "SRC_IN", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 6: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "DST_IN", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 7: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "SRC_OUT", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 8: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "DST_OUT", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 9: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "SRC_ATOP", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 10: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "DST_ATOP", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 11: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "XOR", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 16: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "MULTIPLY", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 14: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "SCREEN", "Landroid/graphics/PorterDuff$Mode;"); break;
        case 13: modeField = getEnv()->GetStaticFieldID(porterDuffClass, "ADD", "Landroid/graphics/PorterDuff$Mode;"); break;
    }

    if (modeField) {
        jobject modeObj = getEnv()->GetStaticObjectField(porterDuffClass, modeField);
        jmethodID xfermodeConstructor = getEnv()->GetMethodID(xfermodeClass, "<init>", "(Landroid/graphics/PorterDuff$Mode;)V");
        jobject xfermode = getEnv()->NewObject(xfermodeClass, xfermodeConstructor, modeObj);

        // For older API versions, setXfermode() returns void, but we use the modern signature that returns Xfermode
        // The JniCaller will handle both cases gracefully
        JniCaller<jobject, jobject>::invoke(
            "android/graphics/Paint", "setXfermode",
            "(Landroid/graphics/Xfermode;)Landroid/graphics/Xfermode;",
            reinterpret_cast<jobject>(paintPtr), xfermode);
        getEnv()->DeleteLocalRef(xfermode);
    }
}
KOALA_INTEROP_DIRECT_V2(Paint_SetBlendMode, KNativePointer, KInt)

// PathEffect, MaskFilter, ImageFilter, ColorFilter, Shader - not fully implemented for Android
void impl_Paint_SetPathEffect(KNativePointer paintPtr, KNativePointer pathEffectPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "SetPathEffect not fully implemented for Android");
}
KOALA_INTEROP_DIRECT_V2(Paint_SetPathEffect, KNativePointer, KNativePointer)

void impl_Paint_SetMaskFilter(KNativePointer paintPtr, KNativePointer maskFilterPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "SetMaskFilter not fully implemented for Android");
}
KOALA_INTEROP_DIRECT_V2(Paint_SetMaskFilter, KNativePointer, KNativePointer)

void impl_Paint_SetImageFilter(KNativePointer paintPtr, KNativePointer imageFilterPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "SetImageFilter not fully implemented for Android");
}
KOALA_INTEROP_DIRECT_V2(Paint_SetImageFilter, KNativePointer, KNativePointer)

void impl_Paint_SetColorFilter(KNativePointer paintPtr, KNativePointer colorFilterPtr) {
    // Modern setColorFilter() returns ColorFilter (API 29+)
    // Older versions returned void - we handle both
    JniCaller<jobject, jobject>::invoke(
        "android/graphics/Paint", "setColorFilter",
        "(Landroid/graphics/ColorFilter;)Landroid/graphics/ColorFilter;",
        reinterpret_cast<jobject>(paintPtr),
        reinterpret_cast<jobject>(colorFilterPtr));
    // Note: For older API versions where setColorFilter returns void,
    // the JniCaller template specialization should handle it gracefully
    // If we get crashes, we may need to check API level and use void return instead
}
KOALA_INTEROP_DIRECT_V2(Paint_SetColorFilter, KNativePointer, KNativePointer)

void impl_Paint_SetShader(KNativePointer paintPtr, KNativePointer shaderPtr) {
    JniCaller<void, jobject>::invoke(
        "android/graphics/Paint", "setShader",
        "(Landroid/graphics/Shader;)V",
        reinterpret_cast<jobject>(paintPtr),
        reinterpret_cast<jobject>(shaderPtr));
}
KOALA_INTEROP_DIRECT_V2(Paint_SetShader, KNativePointer, KNativePointer)

// Finalizer

KNativePointer impl_Paint_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&defaultFinalizer);
}
KOALA_INTEROP_DIRECT_0(Paint_GetFinalizer, KNativePointer)

// HasNothingToDraw - Android Paint doesn't have this, always return false
KBoolean impl_Paint_HasNothingToDraw(KNativePointer paintPtr) {
    return false;
}
KOALA_INTEROP_DIRECT_1(Paint_HasNothingToDraw, KBoolean, KNativePointer)

// GetFillPath - Android doesn't have this equivalent
KNativePointer impl_Paint_GetFillPath(KNativePointer paintPtr, KNativePointer srcPtr, KFloat resScale) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "GetFillPath not implemented for Android");
    return srcPtr; // Return original path
}
KOALA_INTEROP_DIRECT_3(Paint_GetFillPath, KNativePointer, KNativePointer, KNativePointer, KFloat)

KNativePointer impl_Paint_GetFillPathCull(KNativePointer paintPtr, KNativePointer srcPtr, KFloat cull[4], KFloat resScale) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "GetFillPathCull not implemented for Android");
    return srcPtr;
}
KOALA_INTEROP_4(Paint_GetFillPathCull, KNativePointer, KNativePointer, KNativePointer, KFloat*, KFloat)
