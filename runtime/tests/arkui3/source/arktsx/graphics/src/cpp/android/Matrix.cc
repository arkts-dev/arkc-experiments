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

#define LOG_TAG "GraphicsAndroidMatrix"

// Android only has 3x3 Matrix (Matrix33), not 4x4 (Matrix44)
// For Matrix44 operations, we'll use identity transformations

// Matrix33 (android.graphics.Matrix)

KNativePointer impl_Matrix33_Make() {
    jclass matrixClass = findClass("android/graphics/Matrix");
    jmethodID matrixConstructor = getEnv()->GetMethodID(matrixClass, "<init>", "()V");
    jobject matrix = getEnv()->NewObject(matrixClass, matrixConstructor);
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(matrix));
}
KOALA_INTEROP_0(Matrix33_Make, KNativePointer)

KNativePointer impl_Matrix33_MakeFromValues(KFloat values[9]) {
    jclass matrixClass = findClass("android/graphics/Matrix");
    jmethodID matrixConstructor = getEnv()->GetMethodID(matrixClass, "<init>", "()V");
    jobject matrix = getEnv()->NewObject(matrixClass, matrixConstructor);

    // Set the matrix values
    jfloatArray jValues = getEnv()->NewFloatArray(9);
    getEnv()->SetFloatArrayRegion(jValues, 0, 9, reinterpret_cast<jfloat*>(values));
    JniCaller<void, jfloatArray>::invoke(
        "android/graphics/Matrix", "setValues",
        "([F)V", matrix, jValues);

    getEnv()->DeleteLocalRef(jValues);
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(matrix));
}
KOALA_INTEROP_1(Matrix33_MakeFromValues, KNativePointer, KFloat*)

void impl_Matrix33_GetValues(KNativePointer matrixPtr, KFloat values[9]) {
    jobject matrix = reinterpret_cast<jobject>(matrixPtr);
    jfloatArray jValues = getEnv()->NewFloatArray(9);

    JniCaller<void, jfloatArray>::invoke(
        "android/graphics/Matrix", "getValues",
        "([F)V", matrix, jValues);

    getEnv()->GetFloatArrayRegion(jValues, 0, 9, reinterpret_cast<jfloat*>(values));
    getEnv()->DeleteLocalRef(jValues);
}
KOALA_INTEROP_V2(Matrix33_GetValues, KNativePointer, KFloat*)

void impl_Matrix33_SetValues(KNativePointer matrixPtr, KFloat values[9]) {
    jobject matrix = reinterpret_cast<jobject>(matrixPtr);
    jfloatArray jValues = getEnv()->NewFloatArray(9);
    getEnv()->SetFloatArrayRegion(jValues, 0, 9, reinterpret_cast<jfloat*>(values));

    JniCaller<void, jfloatArray>::invoke(
        "android/graphics/Matrix", "setValues",
        "([F)V", matrix, jValues);

    getEnv()->DeleteLocalRef(jValues);
}
KOALA_INTEROP_V2(Matrix33_SetValues, KNativePointer, KFloat*)

KBoolean impl_Matrix33_IsIdentity(KNativePointer matrixPtr) {
    return JniCaller<jboolean>::invoke(
        "android/graphics/Matrix", "isIdentity",
        "()Z",
        reinterpret_cast<jobject>(matrixPtr));
}
KOALA_INTEROP_1(Matrix33_IsIdentity, KBoolean, KNativePointer)

KBoolean impl_Matrix33_IsFinite(KNativePointer matrixPtr) {
    // Android Matrix is always finite
    return true;
}
KOALA_INTEROP_1(Matrix33_IsFinite, KBoolean, KNativePointer)

KBoolean impl_Matrix33_Equals(KNativePointer aPtr, KNativePointer bPtr) {
    return JniCaller<jboolean, jobject>::invoke(
        "android/graphics/Matrix", "equals",
        "(Ljava/lang/Object;)Z",
        reinterpret_cast<jobject>(aPtr),
        reinterpret_cast<jobject>(bPtr));
}
KOALA_INTEROP_2(Matrix33_Equals, KBoolean, KNativePointer, KNativePointer)

void impl_Matrix33_Reset(KNativePointer matrixPtr) {
    JniCaller<void>::invoke(
        "android/graphics/Matrix", "reset",
        "()V",
        reinterpret_cast<jobject>(matrixPtr));
}
KOALA_INTEROP_V1(Matrix33_Reset, KNativePointer)

void impl_Matrix33_SetIdentity(KNativePointer matrixPtr) {
    impl_Matrix33_Reset(matrixPtr);
}
KOALA_INTEROP_V1(Matrix33_SetIdentity, KNativePointer)

void impl_Matrix33_SetScale(KNativePointer matrixPtr, KFloat sx, KFloat sy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Matrix", "setScale",
        "(FF)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(sx), static_cast<jfloat>(sy));
}
KOALA_INTEROP_V3(Matrix33_SetScale, KNativePointer, KFloat, KFloat)

void impl_Matrix33_SetScaleTranslate(KNativePointer matrixPtr, KFloat sx, KFloat sy, KFloat tx, KFloat ty) {
    JniCaller<void, jfloat, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Matrix", "setScale",
        "(FFFF)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(sx), static_cast<jfloat>(sy),
        static_cast<jfloat>(tx), static_cast<jfloat>(ty));
}
KOALA_INTEROP_V5(Matrix33_SetScaleTranslate, KNativePointer, KFloat, KFloat, KFloat, KFloat)

void impl_Matrix33_SetTranslate(KNativePointer matrixPtr, KFloat dx, KFloat dy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Matrix", "setTranslate",
        "(FF)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(dx), static_cast<jfloat>(dy));
}
KOALA_INTEROP_V3(Matrix33_SetTranslate, KNativePointer, KFloat, KFloat)

void impl_Matrix33_SetRotate(KNativePointer matrixPtr, KFloat degrees) {
    JniCaller<void, jfloat>::invoke(
        "android/graphics/Matrix", "setRotate",
        "(F)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(degrees));
}
KOALA_INTEROP_V2(Matrix33_SetRotate, KNativePointer, KFloat)

void impl_Matrix33_SetRotatePivot(KNativePointer matrixPtr, KFloat degrees, KFloat px, KFloat py) {
    JniCaller<void, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Matrix", "setRotate",
        "(FFF)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(degrees),
        static_cast<jfloat>(px), static_cast<jfloat>(py));
}
KOALA_INTEROP_V4(Matrix33_SetRotatePivot, KNativePointer, KFloat, KFloat, KFloat)

void impl_Matrix33_SetSinCos(KNativePointer matrixPtr, KFloat sinValue, KFloat cosValue) {
    // Android doesn't have setSinCos, need to use setRotate with asin/acos
    KFloat degrees = static_cast<KFloat>(atan2(sinValue, cosValue) * 180.0f / 3.14159265358979323846f);
    impl_Matrix33_SetRotate(matrixPtr, degrees);
}
KOALA_INTEROP_V3(Matrix33_SetSinCos, KNativePointer, KFloat, KFloat)

void impl_Matrix33_SetSinCosPivot(KNativePointer matrixPtr, KFloat sinValue, KFloat cosValue, KFloat px, KFloat py) {
    KFloat degrees = static_cast<KFloat>(atan2(sinValue, cosValue) * 180.0f / 3.14159265358979323846f);
    impl_Matrix33_SetRotatePivot(matrixPtr, degrees, px, py);
}
KOALA_INTEROP_V5(Matrix33_SetSinCosPivot, KNativePointer, KFloat, KFloat, KFloat, KFloat)

void impl_Matrix33_SetConcat(KNativePointer matrixPtr, KNativePointer aPtr, KNativePointer bPtr) {
    JniCaller<jboolean, jobject, jobject>::invoke(
        "android/graphics/Matrix", "setConcat",
        "(Landroid/graphics/Matrix;Landroid/graphics/Matrix;)Z",
        reinterpret_cast<jobject>(matrixPtr),
        reinterpret_cast<jobject>(aPtr),
        reinterpret_cast<jobject>(bPtr));
}
KOALA_INTEROP_V3(Matrix33_SetConcat, KNativePointer, KNativePointer, KNativePointer)

void impl_Matrix33_PreTranslate(KNativePointer matrixPtr, KFloat dx, KFloat dy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Matrix", "preTranslate",
        "(FF)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(dx), static_cast<jfloat>(dy));
}
KOALA_INTEROP_V3(Matrix33_PreTranslate, KNativePointer, KFloat, KFloat)

void impl_Matrix33_PreScale(KNativePointer matrixPtr, KFloat sx, KFloat sy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Matrix", "preScale",
        "(FF)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(sx), static_cast<jfloat>(sy));
}
KOALA_INTEROP_V3(Matrix33_PreScale, KNativePointer, KFloat, KFloat)

void impl_Matrix33_PreRotate(KNativePointer matrixPtr, KFloat degrees) {
    JniCaller<void, jfloat>::invoke(
        "android/graphics/Matrix", "preRotate",
        "(F)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(degrees));
}
KOALA_INTEROP_V2(Matrix33_PreRotate, KNativePointer, KFloat)

void impl_Matrix33_PreRotatePivot(KNativePointer matrixPtr, KFloat degrees, KFloat px, KFloat py) {
    JniCaller<void, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Matrix", "preRotate",
        "(FFF)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(degrees),
        static_cast<jfloat>(px), static_cast<jfloat>(py));
}
KOALA_INTEROP_V4(Matrix33_PreRotatePivot, KNativePointer, KFloat, KFloat, KFloat)

void impl_Matrix33_PreConcat(KNativePointer matrixPtr, KNativePointer otherPtr) {
    JniCaller<jboolean, jobject>::invoke(
        "android/graphics/Matrix", "preConcat",
        "(Landroid/graphics/Matrix;)Z",
        reinterpret_cast<jobject>(matrixPtr),
        reinterpret_cast<jobject>(otherPtr));
}
KOALA_INTEROP_V2(Matrix33_PreConcat, KNativePointer, KNativePointer)

void impl_Matrix33_PostTranslate(KNativePointer matrixPtr, KFloat dx, KFloat dy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Matrix", "postTranslate",
        "(FF)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(dx), static_cast<jfloat>(dy));
}
KOALA_INTEROP_V3(Matrix33_PostTranslate, KNativePointer, KFloat, KFloat)

void impl_Matrix33_PostScale(KNativePointer matrixPtr, KFloat sx, KFloat sy) {
    JniCaller<void, jfloat, jfloat>::invoke(
        "android/graphics/Matrix", "postScale",
        "(FF)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(sx), static_cast<jfloat>(sy));
}
KOALA_INTEROP_V3(Matrix33_PostScale, KNativePointer, KFloat, KFloat)

void impl_Matrix33_PostRotate(KNativePointer matrixPtr, KFloat degrees) {
    JniCaller<void, jfloat>::invoke(
        "android/graphics/Matrix", "postRotate",
        "(F)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(degrees));
}
KOALA_INTEROP_V2(Matrix33_PostRotate, KNativePointer, KFloat)

void impl_Matrix33_PostRotatePivot(KNativePointer matrixPtr, KFloat degrees, KFloat px, KFloat py) {
    JniCaller<void, jfloat, jfloat, jfloat>::invoke(
        "android/graphics/Matrix", "postRotate",
        "(FFF)V",
        reinterpret_cast<jobject>(matrixPtr),
        static_cast<jfloat>(degrees),
        static_cast<jfloat>(px), static_cast<jfloat>(py));
}
KOALA_INTEROP_V4(Matrix33_PostRotatePivot, KNativePointer, KFloat, KFloat, KFloat)

void impl_Matrix33_PostConcat(KNativePointer matrixPtr, KNativePointer otherPtr) {
    JniCaller<jboolean, jobject>::invoke(
        "android/graphics/Matrix", "postConcat",
        "(Landroid/graphics/Matrix;)Z",
        reinterpret_cast<jobject>(matrixPtr),
        reinterpret_cast<jobject>(otherPtr));
}
KOALA_INTEROP_V2(Matrix33_PostConcat, KNativePointer, KNativePointer)

KBoolean impl_Matrix33_Invert(KNativePointer matrixPtr, KNativePointer inversePtr) {
    return JniCaller<jboolean, jobject>::invoke(
        "android/graphics/Matrix", "invert",
        "(Landroid/graphics/Matrix;)Z",
        reinterpret_cast<jobject>(matrixPtr),
        reinterpret_cast<jobject>(inversePtr));
}
KOALA_INTEROP_2(Matrix33_Invert, KBoolean, KNativePointer, KNativePointer)

void impl_Matrix33_MapPoints(KNativePointer matrixPtr, KFloat* dst, KFloat* src, KInt count) {
    jobject matrix = reinterpret_cast<jobject>(matrixPtr);

    jfloatArray jSrc = getEnv()->NewFloatArray(count * 2);
    getEnv()->SetFloatArrayRegion(jSrc, 0, count * 2, reinterpret_cast<jfloat*>(src));

    JniCaller<void, jfloatArray, jint>::invoke(
        "android/graphics/Matrix", "mapPoints",
        "([FI)V", matrix, jSrc, static_cast<jint>(0));

    getEnv()->GetFloatArrayRegion(jSrc, 0, count * 2, reinterpret_cast<jfloat*>(dst));
    getEnv()->DeleteLocalRef(jSrc);
}
KOALA_INTEROP_V4(Matrix33_MapPoints, KNativePointer, KFloat*, KFloat*, KInt)

void impl_Matrix33_MapXY(KNativePointer matrixPtr, KFloat x, KFloat y, KFloat result[2]) {
    jobject matrix = reinterpret_cast<jobject>(matrixPtr);
    jfloatArray jPoints = getEnv()->NewFloatArray(2);

    jfloat points[2] = {static_cast<jfloat>(x), static_cast<jfloat>(y)};
    getEnv()->SetFloatArrayRegion(jPoints, 0, 2, points);

    JniCaller<void, jfloatArray, jint>::invoke(
        "android/graphics/Matrix", "mapPoints",
        "([FI)V", matrix, jPoints, static_cast<jint>(0));

    getEnv()->GetFloatArrayRegion(jPoints, 0, 2, reinterpret_cast<jfloat*>(result));
    getEnv()->DeleteLocalRef(jPoints);
}
KOALA_INTEROP_V4(Matrix33_MapXY, KNativePointer, KFloat, KFloat, KFloat*)

KFloat impl_Matrix33_MapRadius(KNativePointer matrixPtr, KFloat radius) {
    // Android doesn't have mapRadius, approximate with scale
    jfloatArray values = getEnv()->NewFloatArray(9);
    jobject matrix = reinterpret_cast<jobject>(matrixPtr);
    JniCaller<void, jfloatArray>::invoke(
        "android/graphics/Matrix", "getValues",
        "([F)V", matrix, values);

    jfloat vals[9];
    getEnv()->GetFloatArrayRegion(values, 0, 9, vals);
    getEnv()->DeleteLocalRef(values);

    // Approximate: use average of X and Y scale
    KFloat scaleX = sqrt(vals[0] * vals[0] + vals[3] * vals[3]);
    KFloat scaleY = sqrt(vals[1] * vals[1] + vals[4] * vals[4]);
    return radius * (scaleX + scaleY) / 2.0f;
}
KOALA_INTEROP_2(Matrix33_MapRadius, KFloat, KNativePointer, KFloat)

KBoolean impl_Matrix33_RectToRect(KNativePointer matrixPtr, KFloat src[4], KFloat dst[4], KInt scaleToFit) {
    jclass rectFClass = findClass("android/graphics/RectF");
    jmethodID rectFConstructor = getEnv()->GetMethodID(rectFClass, "<init>", "(FFFF)V");
    jobject srcRect = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(src[0]), static_cast<jfloat>(src[1]),
        static_cast<jfloat>(src[2]), static_cast<jfloat>(src[3]));
    jobject dstRect = getEnv()->NewObject(rectFClass, rectFConstructor,
        static_cast<jfloat>(dst[0]), static_cast<jfloat>(dst[1]),
        static_cast<jfloat>(dst[2]), static_cast<jfloat>(dst[3]));

    jclass scaleToFitClass = findClass("android/graphics/Matrix$ScaleToFit");
    jfieldID scaleToFitField = nullptr;
    switch (scaleToFit) {
        case 0: scaleToFitField = getEnv()->GetStaticFieldID(scaleToFitClass, "FILL", "Landroid/graphics/Matrix$ScaleToFit;"); break;
        case 1: scaleToFitField = getEnv()->GetStaticFieldID(scaleToFitClass, "START", "Landroid/graphics/Matrix$ScaleToFit;"); break;
        case 2: scaleToFitField = getEnv()->GetStaticFieldID(scaleToFitClass, "CENTER", "Landroid/graphics/Matrix$ScaleToFit;"); break;
        case 3: scaleToFitField = getEnv()->GetStaticFieldID(scaleToFitClass, "END", "Landroid/graphics/Matrix$ScaleToFit;"); break;
    }

    jobject scaleToFitObj = scaleToFitField ? getEnv()->GetStaticObjectField(scaleToFitClass, scaleToFitField) : nullptr;

    jboolean result = JniCaller<jboolean, jobject, jobject, jobject>::invoke(
        "android/graphics/Matrix", "setRectToRect",
        "(Landroid/graphics/RectF;Landroid/graphics/RectF;Landroid/graphics/Matrix$ScaleToFit;)Z",
        reinterpret_cast<jobject>(matrixPtr), srcRect, dstRect, scaleToFitObj);

    getEnv()->DeleteLocalRef(srcRect);
    getEnv()->DeleteLocalRef(dstRect);
    return result;
}
KOALA_INTEROP_4(Matrix33_RectToRect, KBoolean, KNativePointer, KFloat*, KFloat*, KInt)

KBoolean impl_Matrix33_PolyToPoly(KNativePointer matrixPtr, KFloat* src, KInt srcCount, KFloat* dst, KInt dstCount) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "PolyToPoly not implemented for Android Matrix");
    return false;
}
KOALA_INTEROP_5(Matrix33_PolyToPoly, KBoolean, KNativePointer, KFloat*, KInt, KFloat*, KInt)

// Matrix44 - Android doesn't have 4x4 matrices, use identity transformations

KNativePointer impl_Matrix44_Make() {
    // Return a 3x3 matrix since Android doesn't support 4x4
    return impl_Matrix33_Make();
}
KOALA_INTEROP_0(Matrix44_Make, KNativePointer)

KNativePointer impl_Matrix44_MakeFromValues(KFloat values[16]) {
    // Extract 3x3 portion and create Android Matrix
    KFloat values33[9] = {values[0], values[1], values[3],
                          values[4], values[5], values[7],
                          values[12], values[13], values[15]};
    return impl_Matrix33_MakeFromValues(values33);
}
KOALA_INTEROP_1(Matrix44_MakeFromValues, KNativePointer, KFloat*)

void impl_Matrix44_GetValues(KNativePointer matrixPtr, KFloat values[16]) {
    // Get 3x3 values and expand to 4x4 identity with 3x3 in top-left
    KFloat values33[9];
    impl_Matrix33_GetValues(matrixPtr, values33);

    // Set to identity with 3x3 values
    values[0] = values33[0]; values[1] = values33[1]; values[2] = 0; values[3] = values33[2];
    values[4] = values33[3]; values[5] = values33[4]; values[6] = 0; values[7] = values33[5];
    values[8] = 0;              values[9] = 0;              values[10] = 1; values[11] = 0;
    values[12] = values33[6]; values[13] = values33[7]; values[14] = 0; values[15] = values33[8];
}
KOALA_INTEROP_V2(Matrix44_GetValues, KNativePointer, KFloat*)

void impl_Matrix44_Reset(KNativePointer matrixPtr) {
    impl_Matrix33_Reset(matrixPtr);
}
KOALA_INTEROP_V1(Matrix44_Reset, KNativePointer)

KBoolean impl_Matrix44_Equals(KNativePointer aPtr, KNativePointer bPtr) {
    return impl_Matrix33_Equals(aPtr, bPtr);
}
KOALA_INTEROP_2(Matrix44_Equals, KBoolean, KNativePointer, KNativePointer)

// Finalizer

KNativePointer impl_Matrix33_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&defaultFinalizer);
}
KOALA_INTEROP_DIRECT_0(Matrix33_GetFinalizer, KNativePointer)

KNativePointer impl_Matrix44_GetFinalizer() {
    return impl_Matrix33_GetFinalizer();
}
KOALA_INTEROP_DIRECT_0(Matrix44_GetFinalizer, KNativePointer)
