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

#define LOG_TAG "GraphicsAndroidSurface"

// Android uses Surface and Canvas differently than Skia
// This implementation provides basic bridge functionality

KNativePointer impl_Surface_MakeRasterDirect(KInt imageInfo[8], KNativePointer pixelsPtr, KInt rowBytes, KInt surfaceProps[2]) {
    // Android doesn't have direct surface creation like Skia
    // Need to create a Bitmap and wrap it
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "MakeRasterDirect: Creating from Bitmap");

    KInt width = imageInfo[0];
    KInt height = imageInfo[1];

    // Create ARGB_8888 config directly using the enum constant
    jclass configClass = findClass("android/graphics/Bitmap$Config");
    jobject config = getEnv()->GetStaticObjectField(configClass,
        getEnv()->GetStaticFieldID(configClass, "ARGB_8888", "Landroid/graphics/Bitmap$Config;"));

    jobject bitmap = JniCaller<jobject, jint, jint, jobject, jboolean>::invokeStatic(
        "android/graphics/Bitmap", "createBitmap",
        "(IILandroid/graphics/Bitmap$Config;Z)Landroid/graphics/Bitmap;",
        static_cast<jint>(width), static_cast<jint>(height), config, JNI_FALSE);

    // Store bitmap as surface (simplified)
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(bitmap));
}
KOALA_INTEROP_4(Surface_MakeRasterDirect, KNativePointer, KInt*, KNativePointer, KInt, KInt*)

KNativePointer impl_Surface_MakeRaster(KInt imageInfo[8], KInt rowBytes, KInt surfaceProps[2]) {
    KInt width = imageInfo[0];
    KInt height = imageInfo[1];

    // Create ARGB_8888 config directly using the enum constant
    jclass configClass = findClass("android/graphics/Bitmap$Config");
    jobject config = getEnv()->GetStaticObjectField(configClass,
        getEnv()->GetStaticFieldID(configClass, "ARGB_8888", "Landroid/graphics/Bitmap$Config;"));

    jobject bitmap = JniCaller<jobject, jint, jint, jobject>::invokeStatic(
        "android/graphics/Bitmap", "createBitmap",
        "(IILandroid/graphics/Bitmap$Config;)Landroid/graphics/Bitmap;",
        static_cast<jint>(width), static_cast<jint>(height), config);

    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(bitmap));
}
KOALA_INTEROP_3(Surface_MakeRaster, KNativePointer, KInt*, KInt, KInt*)

KNativePointer impl_Surface_MakeRasterN32Premul(KInt width, KInt height) {
    // Create ARGB_8888 config directly using the enum constant
    jclass configClass = findClass("android/graphics/Bitmap$Config");
    jobject config = getEnv()->GetStaticObjectField(configClass,
        getEnv()->GetStaticFieldID(configClass, "ARGB_8888", "Landroid/graphics/Bitmap$Config;"));

    jobject bitmap = JniCaller<jobject, jint, jint, jobject>::invokeStatic(
        "android/graphics/Bitmap", "createBitmap",
        "(IILandroid/graphics/Bitmap$Config;)Landroid/graphics/Bitmap;",
        static_cast<jint>(width), static_cast<jint>(height), config);

    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(bitmap));
}
KOALA_INTEROP_DIRECT_2(Surface_MakeRasterN32Premul, KNativePointer, KInt, KInt)

KNativePointer impl_Surface_GetCanvas(KNativePointer surfacePtr) {
    jobject bitmap = reinterpret_cast<jobject>(surfacePtr);
    jclass canvasClass = findClass("android/graphics/Canvas");
    jmethodID canvasConstructor = getEnv()->GetMethodID(canvasClass, "<init>", "(Landroid/graphics/Bitmap;)V");
    jobject canvas = getEnv()->NewObject(canvasClass, canvasConstructor, bitmap);
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(canvas));
}
KOALA_INTEROP_DIRECT_1(Surface_GetCanvas, KNativePointer, KNativePointer)

KInt impl_Surface_GetWidth(KNativePointer surfacePtr) {
    jobject bitmap = reinterpret_cast<jobject>(surfacePtr);
    return JniCaller<jint>::invoke(
        "android/graphics/Bitmap", "getWidth",
        "()I", bitmap);
}
KOALA_INTEROP_DIRECT_1(Surface_GetWidth, KInt, KNativePointer)

KInt impl_Surface_GetHeight(KNativePointer surfacePtr) {
    jobject bitmap = reinterpret_cast<jobject>(surfacePtr);
    return JniCaller<jint>::invoke(
        "android/graphics/Bitmap", "getHeight",
        "()I", bitmap);
}
KOALA_INTEROP_DIRECT_1(Surface_GetHeight, KInt, KNativePointer)

KInt impl_Surface_GetImageInfo(KNativePointer surfacePtr, KInt imageInfo[8]) {
    imageInfo[0] = impl_Surface_GetWidth(surfacePtr);
    imageInfo[1] = impl_Surface_GetHeight(surfacePtr);
    imageInfo[2] = 4; // ARGB_8888
    imageInfo[3] = 0; // Premultiplied
    imageInfo[4] = imageInfo[0] * 4; // rowBytes
    return 0;
}
KOALA_INTEROP_2(Surface_GetImageInfo, KInt, KNativePointer, KInt*)

KInt impl_Surface_GenerationId(KNativePointer surfacePtr) {
    jobject bitmap = reinterpret_cast<jobject>(surfacePtr);
    return JniCaller<jint>::invoke(
        "android/graphics/Bitmap", "getGenerationId",
        "()I", bitmap);
}
KOALA_INTEROP_DIRECT_1(Surface_GenerationId, KInt, KNativePointer)

void impl_Surface_Flush(KNativePointer surfacePtr) {
    // Android bitmap doesn't need explicit flushing
}
KOALA_INTEROP_DIRECT_V1(Surface_Flush, KNativePointer)

void impl_Surface_FlushAndSubmit(KNativePointer surfacePtr, KBoolean syncCpu) {
    // Android bitmap doesn't need explicit flushing
}
KOALA_INTEROP_DIRECT_V2(Surface_FlushAndSubmit, KNativePointer, KBoolean)

KBoolean impl_Surface_ReadPixels(KNativePointer surfacePtr, KNativePointer bitmapPtr, KInt srcX, KInt srcY) {
    // For Android, copy pixels from surface bitmap to destination bitmap
    jobject srcBitmap = reinterpret_cast<jobject>(surfacePtr);
    jobject dstBitmap = reinterpret_cast<jobject>(bitmapPtr);

    // This would require Canvas to copy portion of bitmap
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "ReadPixels not fully implemented");
    return false;
}
KOALA_INTEROP_DIRECT_4(Surface_ReadPixels, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

void impl_Surface_WritePixels(KNativePointer surfacePtr, KNativePointer bitmapPtr, KInt dstX, KInt dstY) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "WritePixels not fully implemented");
}
KOALA_INTEROP_DIRECT_V4(Surface_WritePixels, KNativePointer, KNativePointer, KInt, KInt)

KNativePointer impl_Surface_MakeImageSnapshot(KNativePointer surfacePtr) {
    jobject bitmap = reinterpret_cast<jobject>(surfacePtr);
    // For Android, return the bitmap itself as an "image"
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(bitmap));
}
KOALA_INTEROP_DIRECT_1(Surface_MakeImageSnapshot, KNativePointer, KNativePointer)

KNativePointer impl_Surface_MakeImageSnapshotR(KNativePointer surfacePtr, KInt rect[4]) {
    jobject srcBitmap = reinterpret_cast<jobject>(surfacePtr);
    jclass rectClass = findClass("android/graphics/Rect");
    jmethodID rectConstructor = getEnv()->GetMethodID(rectClass, "<init>", "(IIII)V");
    jobject rectObj = getEnv()->NewObject(rectClass, rectConstructor,
        static_cast<jint>(rect[0]), static_cast<jint>(rect[1]),
        static_cast<jint>(rect[2]), static_cast<jint>(rect[3]));

    jobject subset = JniCaller<jobject, jobject, jobject>::invokeStatic(
        "android/graphics/Bitmap", "createBitmap",
        "(Landroid/graphics/Bitmap;Landroid/graphics/Rect;)Landroid/graphics/Bitmap;",
        srcBitmap, rectObj);

    getEnv()->DeleteLocalRef(rectObj);
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(subset));
}
KOALA_INTEROP_2(Surface_MakeImageSnapshotR, KNativePointer, KNativePointer, KInt*)

void impl_Surface_Draw(KNativePointer surfacePtr, KNativePointer canvasPtr, KFloat x, KFloat y, KNativePointer paintPtr) {
    jobject bitmap = reinterpret_cast<jobject>(surfacePtr);
    jobject canvas = reinterpret_cast<jobject>(canvasPtr);
    jobject paint = reinterpret_cast<jobject>(paintPtr);

    JniCaller<void, jobject, jfloat, jfloat, jobject>::invoke(
        "android/graphics/Canvas", "drawBitmap",
        "(Landroid/graphics/Bitmap;FFLandroid/graphics/Paint;)V",
        canvas, bitmap, static_cast<jfloat>(x), static_cast<jfloat>(y), paint);
}
KOALA_INTEROP_DIRECT_V5(Surface_Draw, KNativePointer, KNativePointer, KFloat, KFloat, KNativePointer)

KBoolean impl_Surface_Unique(KNativePointer surfacePtr) {
    // Android bitmaps are always reference-counted uniquely
    return true;
}
KOALA_INTEROP_1(Surface_Unique, KBoolean, KNativePointer)

// Finalizer

KNativePointer impl_Surface_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&defaultFinalizer);
}
KOALA_INTEROP_DIRECT_0(Surface_GetFinalizer, KNativePointer)
