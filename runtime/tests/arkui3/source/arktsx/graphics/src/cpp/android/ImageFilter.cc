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

#define LOG_TAG "GraphicsAndroidImageFilter"

// Stub ImageFilter.
//
// There is no public android.graphics.ImageFilter class. SkImageFilter is a
// tree of per-paint filters; Android's closest analog is RenderEffect
// (API 31+), but RenderEffect attaches to a View/HardwareRenderer, not to a
// Paint - there is no public Paint.setImageFilter() in the Java API. We
// therefore return a non-null placeholder so ArkTS's Finalizable wrapper
// does not throw "Cannot have nullptr ptr", and record the requested
// parameters in case a future RenderEffect-based playback layer wants to
// translate them at the View/RenderNode boundary.
struct ImageFilterData {
    KInt kind;            // discriminator: 0 = blur, reserved for future kinds
    KFloat fparam[4];     // blur: sigmaX, sigmaY, 0, 0
    KInt iparam[2];       // blur: tileMode, 0
    KNativePointer input; // optional source filter
};

namespace {
    void imageFilterFinalizer(ImageFilterData* data) {
        delete data;
    }
}

KNativePointer impl_ImageFilter_GetFinalizer() {
    return fnPtr<ImageFilterData>(imageFilterFinalizer);
}
KOALA_INTEROP_DIRECT_0(ImageFilter_GetFinalizer, KNativePointer)

KNativePointer impl_ImageFilter_MakeArithmetic(KFloat k1, KFloat k2, KFloat k3, KFloat k4, KBoolean enforcePMColor, KNativePointer bgPtr, KNativePointer fgPtr, KInt cropInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeArithmetic");
    return nullptr;
}
KOALA_INTEROP_8(ImageFilter_MakeArithmetic, KNativePointer, KFloat, KFloat, KFloat, KFloat, KBoolean, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeBlend(KInt blendModeInt, KNativePointer bgPtr, KNativePointer fgPtr, KInt cropInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeBlend");
    return nullptr;
}
KOALA_INTEROP_4(ImageFilter_MakeBlend, KNativePointer, KInt, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeBlur(KFloat sigmaX, KFloat sigmaY, KInt tileModeInt, KNativePointer inputPtr, KInt cropRectInts[4]) {
    (void)cropRectInts;  // crop rect not representable in this stub
    ImageFilterData* data = new ImageFilterData();
    data->kind = 0;  // blur
    data->fparam[0] = sigmaX;
    data->fparam[1] = sigmaY;
    data->iparam[0] = tileModeInt;
    data->input = inputPtr;

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG,
        "MakeBlur: stub sigmaX=%.3f sigmaY=%.3f tileMode=%d input=%p (no-op on Android)",
        sigmaX, sigmaY, tileModeInt, reinterpret_cast<void*>(inputPtr));

    return reinterpret_cast<KNativePointer>(data);
}
KOALA_INTEROP_5(ImageFilter_MakeBlur, KNativePointer, KFloat, KFloat, KInt, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeColorFilter(KNativePointer colorFilterPtr, KNativePointer inputPtr, KInt cropRectInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeColorFilter");
    return nullptr;
}
KOALA_INTEROP_3(ImageFilter_MakeColorFilter, KNativePointer, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeCompose(KNativePointer outerPtr, KNativePointer innerPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeCompose");
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(ImageFilter_MakeCompose, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_ImageFilter_MakeDisplacementMap(KInt xChanInt, KInt yChanInt, KFloat scale, KNativePointer displacementPtr, KNativePointer colorPtr, KInt* cropRectInts) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeDisplacementMap");
    return nullptr;
}
KOALA_INTEROP_6(ImageFilter_MakeDisplacementMap, KNativePointer, KInt, KInt, KFloat, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeDropShadow(KFloat dx, KFloat dy, KFloat sigmaX, KFloat sigmaY, KInt color, KNativePointer inputPtr, KInt cropRectInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeDropShadow");
    return nullptr;
}
KOALA_INTEROP_7(ImageFilter_MakeDropShadow, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInt, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeDropShadowOnly(KFloat dx, KFloat dy, KFloat sigmaX, KFloat sigmaY, KInt color, KNativePointer inputPtr, KInt cropRectInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeDropShadowOnly");
    return nullptr;
}
KOALA_INTEROP_7(ImageFilter_MakeDropShadowOnly, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInt, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeImage(KNativePointer imagePtr, KFloat srcBuf[4], KFloat dstBuf[4], KFloat samplingModePtr[3]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeImage");
    return nullptr;
}
KOALA_INTEROP_4(ImageFilter_MakeImage, KNativePointer, KNativePointer, KFloat*, KFloat*, KFloat*)

KNativePointer impl_ImageFilter_MakeMagnifier(KFloat srcBuf[4], KFloat zoomAmount, KFloat inset, KNativePointer inputPtr, KInt cropRectInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeMagnifier");
    return nullptr;
}
KOALA_INTEROP_5(ImageFilter_MakeMagnifier, KNativePointer, KFloat*, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeMatrixConvolution(KInt kernelW, KInt kernelH, KFloat* kernelArray, KFloat gain, KFloat bias, KInt offsetX, KInt offsetY, KInt tileModeInt, KBoolean convolveAlpha, KNativePointer inputPtr, KInt cropRectInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeMatrixConvolution");
    return nullptr;
}
KOALA_INTEROP_11(ImageFilter_MakeMatrixConvolution, KNativePointer, KInt, KInt, KFloat*, KFloat, KFloat, KInt, KInt, KInt, KBoolean, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeMatrixTransform(KFloat matrixArray[9], KFloat samplingModePtr[3], KNativePointer inputPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeMatrixTransform");
    return nullptr;
}
KOALA_INTEROP_3(ImageFilter_MakeMatrixTransform, KNativePointer, KFloat*, KFloat*, KNativePointer)

KNativePointer impl_ImageFilter_MakeMerge(KNativePointerArray filtersArray, KInt filtersArraySize, KInt cropRectInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeMerge");
    return nullptr;
}
KOALA_INTEROP_3(ImageFilter_MakeMerge, KNativePointer, KNativePointerArray, KInt, KInt*)

KNativePointer impl_ImageFilter_MakeOffset(KFloat dx, KFloat dy, KNativePointer inputPtr, KInt cropRectInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeOffset");
    return nullptr;
}
KOALA_INTEROP_4(ImageFilter_MakeOffset, KNativePointer, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakePicture(KNativePointer picturePtr, KFloat rectBuf[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakePicture");
    return nullptr;
}
KOALA_INTEROP_2(ImageFilter_MakePicture, KNativePointer, KNativePointer, KFloat*)

KNativePointer impl_ImageFilter_MakeRuntimeShader(KNativePointer runtimeShaderBuilderPtr, const KStringPtr& childShaderName, KNativePointer inputPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeRuntimeShader");
    return nullptr;
}
KOALA_INTEROP_3(ImageFilter_MakeRuntimeShader, KNativePointer, KNativePointer, KStringPtr, KNativePointer)

KNativePointer impl_ImageFilter_MakeRuntimeShaderFromArray(KNativePointer runtimeShaderBuilderPtr, KStringArray childShaderNames, KNativePointerArray inputFiltersArray, KInt inputCount) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeRuntimeShaderFromArray");
    return nullptr;
}
KOALA_INTEROP_4(ImageFilter_MakeRuntimeShaderFromArray, KNativePointer, KNativePointer, KStringArray, KNativePointerArray, KInt)

KNativePointer impl_ImageFilter_MakeTile(KFloat srcBuf[4], KFloat dstBuf[4], KNativePointer inputPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeTile");
    return nullptr;
}
KOALA_INTEROP_3(ImageFilter_MakeTile, KNativePointer, KFloat*, KFloat*, KNativePointer)

KNativePointer impl_ImageFilter_MakeDilate(float rx, KFloat ry, KNativePointer inputPtr, KInt cropRectInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeDilate");
    return nullptr;
}
KOALA_INTEROP_4(ImageFilter_MakeDilate, KNativePointer, float, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeErode(float rx, KFloat ry, KNativePointer inputPtr, KInt cropRectInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeErode");
    return nullptr;
}
KOALA_INTEROP_4(ImageFilter_MakeErode, KNativePointer, float, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeDistantLitDiffuse(KFloat x, KFloat y, KFloat z, KInt lightColor, KFloat surfaceScale, KFloat kd, KNativePointer inputPtr, KInt* cropRectInts) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeDistantLitDiffuse");
    return nullptr;
}
KOALA_INTEROP_8(ImageFilter_MakeDistantLitDiffuse, KNativePointer, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakePointLitDiffuse(KFloat x, KFloat y, KFloat z, KInt lightColor, KFloat surfaceScale, KFloat kd, KNativePointer inputPtr, KInt* cropRectInts) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakePointLitDiffuse");
    return nullptr;
}
KOALA_INTEROP_8(ImageFilter_MakePointLitDiffuse, KNativePointer, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeSpotLitDiffuse(KFloat x0, KFloat y0, KFloat z0, KFloat x1, KFloat y1, KFloat z1, KFloat falloffExponent, KFloat cutoffAngle, KInt lightColor, KFloat surfaceScale, KFloat kd, KNativePointer inputPtr, KInt* cropRectInts) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeSpotLitDiffuse");
    return nullptr;
}
KOALA_INTEROP_13(ImageFilter_MakeSpotLitDiffuse, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeDistantLitSpecular(KFloat x, KFloat y, KFloat z, KInt lightColor, KFloat surfaceScale, KFloat ks, KFloat shininess, KNativePointer inputPtr, KInt* cropRectInts) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeDistantLitSpecular");
    return nullptr;
}
KOALA_INTEROP_9(ImageFilter_MakeDistantLitSpecular, KNativePointer, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakePointLitSpecular(KFloat x, KFloat y, KFloat z, KInt lightColor, KFloat surfaceScale, KFloat ks, KFloat shininess, KNativePointer inputPtr, KInt* cropRectInts) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakePointLitSpecular");
    return nullptr;
}
KOALA_INTEROP_9(ImageFilter_MakePointLitSpecular, KNativePointer, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeSpotLitSpecular(KFloat x0, KFloat y0, KFloat z0, KFloat x1, KFloat y1, KFloat z1, KFloat falloffExponent, KFloat cutoffAngle, KInt lightColor, KFloat surfaceScale, KFloat ks, KFloat shininess, KNativePointer inputPtr, KInt* cropRectInts) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: ImageFilter_MakeSpotLitSpecular");
    return nullptr;
}
KOALA_INTEROP_14(ImageFilter_MakeSpotLitSpecular, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KFloat, KNativePointer, KInt*)
