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

#define LOG_TAG "GraphicsAndroidRegion"

// Factory methods

KNativePointer impl_Region_Make() {
    jclass regionClass = findClass("android/graphics/Region");
    jmethodID regionConstructor = getEnv()->GetMethodID(regionClass, "<init>", "()V");
    jobject region = getEnv()->NewObject(regionClass, regionConstructor);
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(region));
}
KOALA_INTEROP_DIRECT_0(Region_Make, KNativePointer)

KBoolean impl_Region_Set(KNativePointer regionPtr, KNativePointer srcPtr) {
    return JniCaller<jboolean, jobject>::invoke(
        "android/graphics/Region", "set",
        "(Landroid/graphics/Region;)Z",
        reinterpret_cast<jobject>(regionPtr),
        reinterpret_cast<jobject>(srcPtr));
}
KOALA_INTEROP_DIRECT_2(Region_Set, KBoolean, KNativePointer, KNativePointer)

void impl_Region_GetBounds(KNativePointer regionPtr, KInt bounds[4]) {
    jobject region = reinterpret_cast<jobject>(regionPtr);
    jclass rectClass = findClass("android/graphics/Rect");
    jobject rect = JniCaller<jobject>::invoke(
        "android/graphics/Region", "getBounds",
        "()Landroid/graphics/Rect;",
        region);

    if (rect != nullptr) {
        jfieldID leftField = getEnv()->GetFieldID(rectClass, "left", "I");
        jfieldID topField = getEnv()->GetFieldID(rectClass, "top", "I");
        jfieldID rightField = getEnv()->GetFieldID(rectClass, "right", "I");
        jfieldID bottomField = getEnv()->GetFieldID(rectClass, "bottom", "I");

        bounds[0] = getEnv()->GetIntField(rect, leftField);
        bounds[1] = getEnv()->GetIntField(rect, topField);
        bounds[2] = getEnv()->GetIntField(rect, rightField);
        bounds[3] = getEnv()->GetIntField(rect, bottomField);

        getEnv()->DeleteLocalRef(rect);
    }
}
KOALA_INTEROP_V2(Region_GetBounds, KNativePointer, KInt*)

KBoolean impl_Region_IsEmpty(KNativePointer regionPtr) {
    return JniCaller<jboolean>::invoke(
        "android/graphics/Region", "isEmpty",
        "()Z",
        reinterpret_cast<jobject>(regionPtr));
}
KOALA_INTEROP_1(Region_IsEmpty, KBoolean, KNativePointer)

KBoolean impl_Region_IsRect(KNativePointer regionPtr) {
    return JniCaller<jboolean>::invoke(
        "android/graphics/Region", "isRect",
        "()Z",
        reinterpret_cast<jobject>(regionPtr));
}
KOALA_INTEROP_1(Region_IsRect, KBoolean, KNativePointer)

KBoolean impl_Region_IsComplex(KNativePointer regionPtr) {
    return JniCaller<jboolean>::invoke(
        "android/graphics/Region", "isComplex",
        "()Z",
        reinterpret_cast<jobject>(regionPtr));
}
KOALA_INTEROP_1(Region_IsComplex, KBoolean, KNativePointer)

KInt impl_Region_ComputeRegionComplexity(KNativePointer regionPtr) {
    // Android doesn't have complexity metric
    return 1;
}
KOALA_INTEROP_DIRECT_1(Region_ComputeRegionComplexity, KInt, KNativePointer)

KBoolean impl_Region_GetBoundaryPath(KNativePointer regionPtr, KNativePointer pathPtr) {
    return JniCaller<jboolean, jobject>::invoke(
        "android/graphics/Region", "getBoundaryPath",
        "(Landroid/graphics/Path;)Z",
        reinterpret_cast<jobject>(regionPtr),
        reinterpret_cast<jobject>(pathPtr));
}
KOALA_INTEROP_DIRECT_2(Region_GetBoundaryPath, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Region_SetEmpty(KNativePointer regionPtr) {
    return JniCaller<jboolean>::invoke(
        "android/graphics/Region", "setEmpty",
        "()Z",
        reinterpret_cast<jobject>(regionPtr));
}
KOALA_INTEROP_DIRECT_1(Region_SetEmpty, KBoolean, KNativePointer)

KBoolean impl_Region_SetRect(KNativePointer regionPtr, KInt rect[4]) {
    return JniCaller<jboolean, jint, jint, jint, jint>::invoke(
        "android/graphics/Region", "set",
        "(IIII)Z",
        reinterpret_cast<jobject>(regionPtr),
        static_cast<jint>(rect[0]), static_cast<jint>(rect[1]),
        static_cast<jint>(rect[2]), static_cast<jint>(rect[3]));
}
KOALA_INTEROP_2(Region_SetRect, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_SetPath(KNativePointer regionPtr, KNativePointer pathPtr, KNativePointer clipPtr) {
    return JniCaller<jboolean, jobject, jobject>::invoke(
        "android/graphics/Region", "setPath",
        "(Landroid/graphics/Path;Landroid/graphics/Region;)Z",
        reinterpret_cast<jobject>(regionPtr),
        reinterpret_cast<jobject>(pathPtr),
        reinterpret_cast<jobject>(clipPtr));
}
KOALA_INTEROP_DIRECT_3(Region_SetPath, KBoolean, KNativePointer, KNativePointer, KNativePointer)

KBoolean impl_Region_IntersectsIRect(KNativePointer regionPtr, KInt rect[4]) {
    return JniCaller<jboolean, jint, jint, jint, jint>::invoke(
        "android/graphics/Region", "quickIntersects",
        "(IIII)Z",
        reinterpret_cast<jobject>(regionPtr),
        static_cast<jint>(rect[0]), static_cast<jint>(rect[1]),
        static_cast<jint>(rect[2]), static_cast<jint>(rect[3]));
}
KOALA_INTEROP_2(Region_IntersectsIRect, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_IntersectsRegion(KNativePointer regionPtr, KNativePointer otherPtr) {
    return JniCaller<jboolean, jobject>::invoke(
        "android/graphics/Region", "quickIntersects",
        "(Landroid/graphics/Region;)Z",
        reinterpret_cast<jobject>(regionPtr),
        reinterpret_cast<jobject>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(Region_IntersectsRegion, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Region_ContainsIPoint(KNativePointer regionPtr, KInt x, KInt y) {
    return JniCaller<jboolean, jint, jint>::invoke(
        "android/graphics/Region", "contains",
        "(II)Z",
        reinterpret_cast<jobject>(regionPtr),
        static_cast<jint>(x), static_cast<jint>(y));
}
KOALA_INTEROP_DIRECT_3(Region_ContainsIPoint, KBoolean, KNativePointer, KInt, KInt)

KBoolean impl_Region_ContainsIRect(KNativePointer regionPtr, KInt rect[4]) {
    jclass rectClass = findClass("android/graphics/Rect");
    jmethodID rectConstructor = getEnv()->GetMethodID(rectClass, "<init>", "(IIII)V");
    jobject rectObj = getEnv()->NewObject(rectClass, rectConstructor,
        static_cast<jint>(rect[0]), static_cast<jint>(rect[1]),
        static_cast<jint>(rect[2]), static_cast<jint>(rect[3]));

    jboolean result = JniCaller<jboolean, jobject>::invoke(
        "android/graphics/Region", "contains",
        "(Landroid/graphics/Rect;)Z",
        reinterpret_cast<jobject>(regionPtr), rectObj);

    getEnv()->DeleteLocalRef(rectObj);
    return result;
}
KOALA_INTEROP_2(Region_ContainsIRect, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_QuickContains(KNativePointer regionPtr, KInt rect[4]) {
    return JniCaller<jboolean, jint, jint, jint, jint>::invoke(
        "android/graphics/Region", "quickContains",
        "(IIII)Z",
        reinterpret_cast<jobject>(regionPtr),
        static_cast<jint>(rect[0]), static_cast<jint>(rect[1]),
        static_cast<jint>(rect[2]), static_cast<jint>(rect[3]));
}
KOALA_INTEROP_2(Region_QuickContains, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_QuickRejectIRect(KNativePointer regionPtr, KInt rect[4]) {
    return JniCaller<jboolean, jint, jint, jint, jint>::invoke(
        "android/graphics/Region", "quickReject",
        "(IIII)Z",
        reinterpret_cast<jobject>(regionPtr),
        static_cast<jint>(rect[0]), static_cast<jint>(rect[1]),
        static_cast<jint>(rect[2]), static_cast<jint>(rect[3]));
}
KOALA_INTEROP_2(Region_QuickRejectIRect, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_QuickRejectRegion(KNativePointer regionPtr, KNativePointer otherPtr) {
    return JniCaller<jboolean, jobject>::invoke(
        "android/graphics/Region", "quickReject",
        "(Landroid/graphics/Region;)Z",
        reinterpret_cast<jobject>(regionPtr),
        reinterpret_cast<jobject>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(Region_QuickRejectRegion, KBoolean, KNativePointer, KNativePointer)

void impl_Region_Translate(KNativePointer regionPtr, KInt dx, KInt dy) {
    JniCaller<void, jint, jint>::invoke(
        "android/graphics/Region", "translate",
        "(II)V",
        reinterpret_cast<jobject>(regionPtr),
        static_cast<jint>(dx), static_cast<jint>(dy));
}
KOALA_INTEROP_DIRECT_V3(Region_Translate, KNativePointer, KInt, KInt)

KBoolean impl_Region_OpIRect(KNativePointer regionPtr, KInt rect[4], KInt op) {
    jclass rectClass = findClass("android/graphics/Rect");
    jmethodID rectConstructor = getEnv()->GetMethodID(rectClass, "<init>", "(IIII)V");
    jobject rectObj = getEnv()->NewObject(rectClass, rectConstructor,
        static_cast<jint>(rect[0]), static_cast<jint>(rect[1]),
        static_cast<jint>(rect[2]), static_cast<jint>(rect[3]));

    jclass opClass = findClass("android/graphics/Region$Op");
    jfieldID opField = nullptr;
    switch (op) {
        case 0: opField = getEnv()->GetStaticFieldID(opClass, "DIFFERENCE", "Landroid/graphics/Region$Op;"); break;
        case 1: opField = getEnv()->GetStaticFieldID(opClass, "INTERSECT", "Landroid/graphics/Region$Op;"); break;
        case 2: opField = getEnv()->GetStaticFieldID(opClass, "UNION", "Landroid/graphics/Region$Op;"); break;
        case 3: opField = getEnv()->GetStaticFieldID(opClass, "XOR", "Landroid/graphics/Region$Op;"); break;
        case 4: opField = getEnv()->GetStaticFieldID(opClass, "REVERSE_DIFFERENCE", "Landroid/graphics/Region$Op;"); break;
        case 5: opField = getEnv()->GetStaticFieldID(opClass, "REPLACE", "Landroid/graphics/Region$Op;"); break;
    }

    jobject opObj = opField ? getEnv()->GetStaticObjectField(opClass, opField) : nullptr;

    jboolean result = JniCaller<jboolean, jobject, jobject>::invoke(
        "android/graphics/Region", "op",
        "(Landroid/graphics/Rect;Landroid/graphics/Region$Op;)Z",
        reinterpret_cast<jobject>(regionPtr), rectObj, opObj);

    getEnv()->DeleteLocalRef(rectObj);
    return result;
}
KOALA_INTEROP_3(Region_OpIRect, KBoolean, KNativePointer, KInt*, KInt)

KBoolean impl_Region_OpRegion(KNativePointer regionPtr, KNativePointer otherPtr, KInt op) {
    jclass opClass = findClass("android/graphics/Region$Op");
    jfieldID opField = nullptr;
    switch (op) {
        case 0: opField = getEnv()->GetStaticFieldID(opClass, "DIFFERENCE", "Landroid/graphics/Region$Op;"); break;
        case 1: opField = getEnv()->GetStaticFieldID(opClass, "INTERSECT", "Landroid/graphics/Region$Op;"); break;
        case 2: opField = getEnv()->GetStaticFieldID(opClass, "UNION", "Landroid/graphics/Region$Op;"); break;
        case 3: opField = getEnv()->GetStaticFieldID(opClass, "XOR", "Landroid/graphics/Region$Op;"); break;
        case 4: opField = getEnv()->GetStaticFieldID(opClass, "REVERSE_DIFFERENCE", "Landroid/graphics/Region$Op;"); break;
        case 5: opField = getEnv()->GetStaticFieldID(opClass, "REPLACE", "Landroid/graphics/Region$Op;"); break;
    }

    jobject opObj = opField ? getEnv()->GetStaticObjectField(opClass, opField) : nullptr;

    return JniCaller<jboolean, jobject, jobject>::invoke(
        "android/graphics/Region", "op",
        "(Landroid/graphics/Region;Landroid/graphics/Region$Op;)Z",
        reinterpret_cast<jobject>(regionPtr),
        reinterpret_cast<jobject>(otherPtr), opObj);
}
KOALA_INTEROP_DIRECT_3(Region_OpRegion, KBoolean, KNativePointer, KNativePointer, KInt)

// Finalizer

KNativePointer impl_Region_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&defaultFinalizer);
}
KOALA_INTEROP_DIRECT_0(Region_GetFinalizer, KNativePointer)
