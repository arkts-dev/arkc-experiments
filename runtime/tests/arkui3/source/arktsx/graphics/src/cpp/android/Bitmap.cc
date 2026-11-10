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
#include <android/bitmap.h>

#define LOG_TAG "GraphicsAndroidBitmap"

// Factory methods

KNativePointer impl_Bitmap_Make() {
    // Create an empty bitmap using ARGB_8888 config
    jclass configClass = findClass("android/graphics/Bitmap$Config");
    jobject config = getEnv()->GetStaticObjectField(configClass,
        getEnv()->GetStaticFieldID(configClass, "ARGB_8888", "Landroid/graphics/Bitmap$Config;"));

    jobject bitmap = JniCaller<jobject, jint, jint, jobject>::invokeStatic(
        "android/graphics/Bitmap", "createBitmap",
        "(IILandroid/graphics/Bitmap$Config;)Landroid/graphics/Bitmap;",
        static_cast<jint>(1), static_cast<jint>(1), config);
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(bitmap));
}
KOALA_INTEROP_DIRECT_0(Bitmap_Make, KNativePointer)

KNativePointer impl_Bitmap_MakeClone(KNativePointer bitmapPtr) {
    jobject source = reinterpret_cast<jobject>(bitmapPtr);
    jobject bitmap = JniCaller<jobject, jobject>::invokeStatic(
        "android/graphics/Bitmap", "createBitmap",
        "(Landroid/graphics/Bitmap;)Landroid/graphics/Bitmap;", source);
    return reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(bitmap));
}
KOALA_INTEROP_DIRECT_1(Bitmap_MakeClone, KNativePointer, KNativePointer)

void impl_Bitmap_Swap(KNativePointer bitmapPtr, KNativePointer otherPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "Swap not implemented for Android Bitmap");
}
KOALA_INTEROP_DIRECT_V2(Bitmap_Swap, KNativePointer, KNativePointer)

// Properties

KInt impl_Bitmap_GetWidth(KNativePointer bitmapPtr) {
    return JniCaller<jint>::invoke(
        "android/graphics/Bitmap", "getWidth",
        "()I",
        reinterpret_cast<jobject>(bitmapPtr));
}
KOALA_INTEROP_1(Bitmap_GetWidth, KInt, KNativePointer)

KInt impl_Bitmap_GetHeight(KNativePointer bitmapPtr) {
    return JniCaller<jint>::invoke(
        "android/graphics/Bitmap", "getHeight",
        "()I",
        reinterpret_cast<jobject>(bitmapPtr));
}
KOALA_INTEROP_1(Bitmap_GetHeight, KInt, KNativePointer)

KInt impl_Bitmap_GetRowBytes(KNativePointer bitmapPtr) {
    return JniCaller<jint>::invoke(
        "android/graphics/Bitmap", "getRowBytes",
        "()I",
        reinterpret_cast<jobject>(bitmapPtr));
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetRowBytes, KInt, KNativePointer)

void impl_Bitmap_GetImageInfo(KNativePointer bitmapPtr, KInt imageInfo[8]) {
    // Android Bitmap doesn't have ImageInfo, fill in basic info
    imageInfo[0] = impl_Bitmap_GetWidth(bitmapPtr);  // width
    imageInfo[1] = impl_Bitmap_GetHeight(bitmapPtr); // height
    imageInfo[2] = 4; // colorType: ARGB_8888
    imageInfo[3] = 0; // alphaType
    imageInfo[4] = impl_Bitmap_GetRowBytes(bitmapPtr); // rowBytes
    imageInfo[5] = 0; // colorSpace
    imageInfo[6] = 0; // profileType
    imageInfo[7] = 0; // bufferAlignment
}
KOALA_INTEROP_V2(Bitmap_GetImageInfo, KNativePointer, KInt*)

KBoolean impl_Bitmap_IsOpaque(KNativePointer bitmapPtr) {
    return JniCaller<jboolean>::invoke(
        "android/graphics/Bitmap", "isOpaque",
        "()Z",
        reinterpret_cast<jobject>(bitmapPtr));
}
KOALA_INTEROP_1(Bitmap_IsOpaque, KBoolean, KNativePointer)

KBoolean impl_Bitmap_IsNull(KNativePointer bitmapPtr) {
    return bitmapPtr == nullptr;
}
KOALA_INTEROP_1(Bitmap_IsNull, KBoolean, KNativePointer)

KBoolean impl_Bitmap_IsImmutable(KNativePointer bitmapPtr) {
    return JniCaller<jboolean>::invoke(
        "android/graphics/Bitmap", "isMutable",
        "()Z",
        reinterpret_cast<jobject>(bitmapPtr)) == JNI_FALSE;
}
KOALA_INTEROP_1(Bitmap_IsImmutable, KBoolean, KNativePointer)

KInt impl_Bitmap_GetGenerationId(KNativePointer bitmapPtr) {
    return JniCaller<jint>::invoke(
        "android/graphics/Bitmap", "getGenerationId",
        "()I",
        reinterpret_cast<jobject>(bitmapPtr));
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetGenerationId, KInt, KNativePointer)

// Pixel operations

void impl_Bitmap_EraseColor(KNativePointer bitmapPtr, KInt color) {
    JniCaller<void, jint>::invoke(
        "android/graphics/Bitmap", "eraseColor",
        "(I)V",
        reinterpret_cast<jobject>(bitmapPtr),
        static_cast<jint>(color));
}
KOALA_INTEROP_DIRECT_V2(Bitmap_EraseColor, KNativePointer, KInt)

void impl_Bitmap_SetImmutable(KNativePointer bitmapPtr) {
    // Android Bitmaps are immutable after first pixel access
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "SetImmutable not applicable for Android");
}
KOALA_INTEROP_DIRECT_V1(Bitmap_SetImmutable, KNativePointer)

void impl_Bitmap_Reset(KNativePointer bitmapPtr) {
    // Android Bitmap can't be reset, need to recreate
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "Reset not applicable for Android Bitmap");
}
KOALA_INTEROP_DIRECT_V1(Bitmap_Reset, KNativePointer)

// Allocation methods

KBoolean impl_Bitmap_SetImageInfo(KNativePointer bitmapPtr, KInt imageInfo[8], KInt rowBytes) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "SetImageInfo not applicable for Android Bitmap");
    return false;
}
KOALA_INTEROP_3(Bitmap_SetImageInfo, KBoolean, KNativePointer, KInt*, KInt)

KBoolean impl_Bitmap_AllocPixelsFlags(KNativePointer bitmapPtr, KInt imageInfo[8], KInt flags) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "AllocPixelsFlags not applicable for Android Bitmap");
    return false;
}
KOALA_INTEROP_3(Bitmap_AllocPixelsFlags, KBoolean, KNativePointer, KInt*, KInt)

KBoolean impl_Bitmap_AllocPixelsRowBytes(KNativePointer bitmapPtr, KInt imageInfo[8], KInt rowBytes) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "AllocPixelsRowBytes not applicable for Android Bitmap");
    return false;
}
KOALA_INTEROP_3(Bitmap_AllocPixelsRowBytes, KBoolean, KNativePointer, KInt*, KInt)

KBoolean impl_Bitmap_AllocN32Pixels(KNativePointer bitmapPtr, KInt width, KInt height, KBoolean opaque) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "AllocN32Pixels not applicable for Android Bitmap");
    return false;
}
KOALA_INTEROP_DIRECT_4(Bitmap_AllocN32Pixels, KBoolean, KNativePointer, KInt, KInt, KBoolean)

KBoolean impl_Bitmap_AllocPixels(KNativePointer bitmapPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "AllocPixels not applicable for Android Bitmap");
    return false;
}
KOALA_INTEROP_DIRECT_V1(Bitmap_AllocPixels, KNativePointer)

KBoolean impl_Bitmap_InstallPixels(KNativePointer bitmapPtr, KInt imageInfo[8], KNativePointer pixelsPtr, KInt rowBytes) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "InstallPixels not applicable for Android Bitmap");
    return false;
}
KOALA_INTEROP_4(Bitmap_InstallPixels, KBoolean, KNativePointer, KInt*, KNativePointer, KInt)

KBoolean impl_Bitmap_InstallPixmap(KNativePointer bitmapPtr, KNativePointer pixmapPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "InstallPixmap not applicable for Android Bitmap");
    return false;
}
KOALA_INTEROP_DIRECT_2(Bitmap_InstallPixmap, KBoolean, KNativePointer, KNativePointer)

void impl_Bitmap_NotifyPixelsChanged(KNativePointer bitmapPtr) {
    // Android doesn't need this notification
}
KOALA_INTEROP_DIRECT_V1(Bitmap_NotifyPixelsChanged, KNativePointer)

void impl_Bitmap_Erase(KNativePointer bitmapPtr, KInt color, KInt area[4]) {
    jobject bitmap = reinterpret_cast<jobject>(bitmapPtr);
    jclass rectClass = findClass("android/graphics/Rect");
    jmethodID rectConstructor = getEnv()->GetMethodID(rectClass, "<init>", "(IIII)V");
    jobject rect = getEnv()->NewObject(rectClass, rectConstructor,
        static_cast<jint>(area[0]), static_cast<jint>(area[1]),
        static_cast<jint>(area[2]), static_cast<jint>(area[3]));

    // For Android, we'd need to use Canvas to erase a portion
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "Erase with area not directly supported");

    getEnv()->DeleteLocalRef(rect);
}
KOALA_INTEROP_V3(Bitmap_Erase, KNativePointer, KInt, KInt*)

KInt impl_Bitmap_GetColor(KNativePointer bitmapPtr, KInt x, KInt y) {
    jobject bitmap = reinterpret_cast<jobject>(bitmapPtr);
    AndroidBitmapInfo info;
    if (AndroidBitmap_getInfo(getEnv(), bitmap, &info) != ANDROID_BITMAP_RESULT_SUCCESS) {
        return 0;
    }
    void* pixels;
    if (AndroidBitmap_lockPixels(getEnv(), bitmap, &pixels) != ANDROID_BITMAP_RESULT_SUCCESS) {
        return 0;
    }
    uint32_t* pixel = reinterpret_cast<uint32_t*>(pixels) + y * info.stride + x;
    KInt color = static_cast<KInt>(*pixel);
    AndroidBitmap_unlockPixels(getEnv(), bitmap);
    return color;
}
KOALA_INTEROP_DIRECT_3(Bitmap_GetColor, KInt, KNativePointer, KInt, KInt)

KFloat impl_Bitmap_GetAlphaf(KNativePointer bitmapPtr, KInt x, KInt y) {
    KInt color = impl_Bitmap_GetColor(bitmapPtr, x, y);
    return static_cast<KFloat>(((color >> 24) & 0xFF) / 255.0f);
}
KOALA_INTEROP_DIRECT_3(Bitmap_GetAlphaf, KFloat, KNativePointer, KInt, KInt)

KBoolean impl_Bitmap_ExtractSubset(KNativePointer bitmapPtr, KNativePointer dstPtr, KInt area[4]) {
    jobject src = reinterpret_cast<jobject>(bitmapPtr);
    jclass rectClass = findClass("android/graphics/Rect");
    jmethodID rectConstructor = getEnv()->GetMethodID(rectClass, "<init>", "(IIII)V");
    jobject rect = getEnv()->NewObject(rectClass, rectConstructor,
        static_cast<jint>(area[0]), static_cast<jint>(area[1]),
        static_cast<jint>(area[2]), static_cast<jint>(area[3]));

    jobject subset = JniCaller<jobject, jobject, jobject>::invokeStatic(
        "android/graphics/Bitmap", "createBitmap",
        "(Landroid/graphics/Bitmap;Landroid/graphics/Rect;)Landroid/graphics/Bitmap;",
        src, rect);

    getEnv()->DeleteLocalRef(rect);

    if (subset != nullptr) {
        // Update dstPtr with new bitmap reference
        // This is a simplification; proper implementation would handle reference management
        getEnv()->DeleteGlobalRef(reinterpret_cast<jobject>(dstPtr));
        dstPtr = reinterpret_cast<KNativePointer>(getEnv()->NewGlobalRef(subset));
        return true;
    }
    return false;
}
KOALA_INTEROP_3(Bitmap_ExtractSubset, KBoolean, KNativePointer, KNativePointer, KInt*)

KBoolean impl_Bitmap_ReadPixels(KNativePointer bitmapPtr, KNativePointer dstPixmapPtr, KInt srcX, KInt srcY) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "ReadPixels to Pixmap not implemented for Android");
    return false;
}
KOALA_INTEROP_DIRECT_4(Bitmap_ReadPixels, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Bitmap_WritePixels(KNativePointer bitmapPtr, KNativePointer srcPixmapPtr, KInt dstX, KInt dstY) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "WritePixels from Pixmap not implemented for Android");
    return false;
}
KOALA_INTEROP_DIRECT_4(Bitmap_WritePixels, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

void impl_Bitmap_CopyPixelsFromBuffer(KNativePointer bitmapPtr, KNativePointer bufferPtr) {
    jobject bitmap = reinterpret_cast<jobject>(bitmapPtr);
    jobject buffer = reinterpret_cast<jobject>(bufferPtr);

    void* pixels;
    if (AndroidBitmap_lockPixels(getEnv(), bitmap, &pixels) == ANDROID_BITMAP_RESULT_SUCCESS) {
        // Get buffer data and copy
        jbyte* data = static_cast<jbyte*>(getEnv()->GetDirectBufferAddress(buffer));
        jlong capacity = getEnv()->GetDirectBufferCapacity(buffer);
        if (data && capacity > 0) {
            memcpy(pixels, data, static_cast<size_t>(capacity));
        }
        AndroidBitmap_unlockPixels(getEnv(), bitmap);
    }
}
KOALA_INTEROP_V2(Bitmap_CopyPixelsFromBuffer, KNativePointer, KNativePointer)

void impl_Bitmap_CopyPixelsToBuffer(KNativePointer bitmapPtr, KNativePointer bufferPtr) {
    jobject bitmap = reinterpret_cast<jobject>(bitmapPtr);
    jobject buffer = reinterpret_cast<jobject>(bufferPtr);

    void* pixels;
    if (AndroidBitmap_lockPixels(getEnv(), bitmap, &pixels) == ANDROID_BITMAP_RESULT_SUCCESS) {
        jbyte* data = static_cast<jbyte*>(getEnv()->GetDirectBufferAddress(buffer));
        jlong capacity = getEnv()->GetDirectBufferCapacity(buffer);
        if (data && capacity > 0) {
            memcpy(data, pixels, static_cast<size_t>(capacity));
        }
        AndroidBitmap_unlockPixels(getEnv(), bitmap);
    }
}
KOALA_INTEROP_V2(Bitmap_CopyPixelsToBuffer, KNativePointer, KNativePointer)

// Finalizer

KNativePointer impl_Bitmap_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&defaultFinalizer);
}
KOALA_INTEROP_DIRECT_0(Bitmap_GetFinalizer, KNativePointer)
