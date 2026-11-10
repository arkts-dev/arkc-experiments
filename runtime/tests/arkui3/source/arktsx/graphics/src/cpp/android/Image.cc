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

#define LOG_TAG "GraphicsAndroidImage"

// Image data structure for Android - wraps a bitmap
struct ImageData {
    jobject bitmap;      // The Android Bitmap
    KInt width;          // Image width
    KInt height;         // Image height
    KInt refCount;       // Reference count for shared images
};

// Static counter for reference counting
static KInt nextImageId = 1;

// Helper function to get ImageData from a KNativePointer
static inline ImageData* getImageData(KNativePointer imagePtr) {
    if (imagePtr == nullptr) {
        return nullptr;
    }
    return reinterpret_cast<ImageData*>(imagePtr);
}

// Helper function to create ImageData from a bitmap
static ImageData* createImageData(jobject bitmap) {
    if (bitmap == nullptr) {
        return nullptr;
    }

    ImageData* data = new ImageData();
    data->bitmap = getEnv()->NewGlobalRef(bitmap);
    data->width = JniCaller<jint>::invoke("android/graphics/Bitmap", "getWidth", "()I", bitmap);
    data->height = JniCaller<jint>::invoke("android/graphics/Bitmap", "getHeight", "()I", bitmap);
    data->refCount = 1;

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Created ImageData: %dx%d", data->width, data->height);
    return data;
}

// Finalizer for Image
namespace {
    void imageFinalizer(ImageData* data) {
        if (data == nullptr) {
            return;
        }

        JNIEnv* env = getEnv();
        if (data->bitmap != nullptr) {
            env->DeleteGlobalRef(data->bitmap);
        }

        __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Deleted ImageData");
        delete data;
    }
}

// Factory methods

KNativePointer impl_Image_MakeFromEncoded(KInteropBuffer buffer) {
    if (buffer.data == nullptr || buffer.length <= 0) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "MakeFromEncoded: invalid buffer");
        return nullptr;
    }

    JNIEnv* env = getEnv();

    // Use BitmapFactory to decode the image
    jclass bitmapFactoryClass = findClass("android/graphics/BitmapFactory");
    jmethodID decodeByteArray = env->GetStaticMethodID(
        bitmapFactoryClass,
        "decodeByteArray",
        "([BII)Landroid/graphics/Bitmap;"
    );

    // Create Java byte array from buffer
    jbyteArray byteArray = env->NewByteArray(buffer.length);
    env->SetByteArrayRegion(byteArray, 0, buffer.length, reinterpret_cast<const jbyte*>(buffer.data));

    // Decode the bitmap
    jobject bitmap = env->CallStaticObjectMethod(
        bitmapFactoryClass,
        decodeByteArray,
        byteArray,
        0,
        buffer.length
    );

    env->DeleteLocalRef(byteArray);

    if (bitmap == nullptr || env->ExceptionCheck()) {
        env->ExceptionClear();
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "MakeFromEncoded: failed to decode image");
        return nullptr;
    }

    ImageData* imageData = createImageData(bitmap);
    env->DeleteLocalRef(bitmap);

    return reinterpret_cast<KNativePointer>(imageData);
}
KOALA_INTEROP_1(Image_MakeFromEncoded, KNativePointer, KInteropBuffer)

KNativePointer impl_Image_MakeFromEncodedData(KNativePointer dataPtr) {
    // dataPtr should be a Data object containing the encoded image data
    // For now, we'll need to extract the raw bytes from the Data object
    // This requires access to the Data implementation, which may not be directly available

    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "MakeFromEncodedData: not fully implemented for Android");

    // TODO: Extract bytes from Data object and call BitmapFactory
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Image_MakeFromEncodedData, KNativePointer, KNativePointer)

KNativePointer impl_Image_MakeRasterFromCompressed(KNativePointer dataPtr, KInt width, KInt height, KInt compressionType) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "MakeRasterFromCompressed: not implemented for Android");
    return nullptr;
}
KOALA_INTEROP_DIRECT_4(Image_MakeRasterFromCompressed, KNativePointer, KNativePointer, KInt, KInt, KInt)

KNativePointer impl_Image_MakeTextureFromCompressed(KNativePointer contextPtr, KNativePointer dataPtr, KInt width, KInt height, KInt compressionType) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "MakeTextureFromCompressed: not implemented for Android");
    return nullptr;
}
KOALA_INTEROP_DIRECT_5(Image_MakeTextureFromCompressed, KNativePointer, KNativePointer, KNativePointer, KInt, KInt, KInt)

// Properties

void impl_Image_GetImageInfo(KNativePointer imagePtr, KInt imageInfoResult[6]) {
    ImageData* data = getImageData(imagePtr);
    if (data == nullptr) {
        return;
    }

    // ImageInfo format: [width, height, colorType, alphaType, rowBytes, unused]
    imageInfoResult[0] = data->width;
    imageInfoResult[1] = data->height;
    imageInfoResult[2] = 4; // ARGB_8888
    imageInfoResult[3] = 1; // Premultiplied
    imageInfoResult[4] = data->width * 4; // rowBytes (ARGB_8888 = 4 bytes per pixel)
    imageInfoResult[5] = 0; // unused
}
KOALA_INTEROP_V2(Image_GetImageInfo, KNativePointer, KInt*)

KNativePointer impl_Image_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&imageFinalizer);
}
KOALA_INTEROP_DIRECT_0(Image_GetFinalizer, KNativePointer)

// Encoding (not implemented for Android)

KNativePointer impl_Image_EncodeToData(KNativePointer imagePtr, KInt format, KInt quality) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "EncodeToData: not implemented for Android");
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(Image_EncodeToData, KNativePointer, KInt, KInt)

KInt impl_Image_EncodeToBuffer(KNativePointer imagePtr, KInt format, KInt quality, KNativePointer destPtr, KInt destSize) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "EncodeToBuffer: not implemented for Android");
    return -1;
}
KOALA_INTEROP_DIRECT_5(Image_EncodeToBuffer, KNativePointer, KInt, KInt, KNativePointer, KInt)

// Shader creation

KNativePointer impl_Image_MakeShader(KNativePointer imagePtr, KFloat localMatrixArr[9], KInt tmx, KInt tmy, KFloat samplingModePtr[3]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "MakeShader: not implemented for Android");
    return nullptr;
}
KOALA_INTEROP_V5(Image_MakeShader, KNativePointer, KFloat*, KInt, KInt, KFloat*)

// Raster image conversion

KNativePointer impl_Image_MakeRasterImage(KNativePointer imagePtr) {
    // For Android, the image is already raster (bitmap), so just return the same pointer
    // Note: This doesn't create a new image, just returns the existing one
    // In a real implementation, you'd want to create a copy
    return imagePtr;
}
KOALA_INTEROP_DIRECT_1(Image_MakeRasterImage, KNativePointer, KNativePointer)

// Pixel operations

KBoolean impl_Image_PeekPixelsToPixmap(KNativePointer imagePtr, KNativePointer pixmapPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "PeekPixelsToPixmap: not implemented for Android");
    return false;
}
KOALA_INTEROP_DIRECT_2(Image_PeekPixelsToPixmap, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Image_ReadPixelsBitmap(KNativePointer imagePtr, KNativePointer contextPtr, KNativePointer bitmapPtr, KInt srcX, KInt srcY, KBoolean cache) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "ReadPixelsBitmap: not implemented for Android");
    return false;
}
KOALA_INTEROP_DIRECT_6(Image_ReadPixelsBitmap, KBoolean, KNativePointer, KNativePointer, KNativePointer, KInt, KInt, KBoolean)

KBoolean impl_Image_ReadPixelsPixmap(KNativePointer imagePtr, KNativePointer pixmapPtr, KInt srcX, KInt srcY, KBoolean cache) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "ReadPixelsPixmap: not implemented for Android");
    return false;
}
KOALA_INTEROP_DIRECT_6(Image_ReadPixelsPixmap, KBoolean, KNativePointer, KNativePointer, KInt, KInt, KBoolean)

KBoolean impl_Image_ScalePixels(KNativePointer imagePtr, KNativePointer pixmapPtr, KFloat samplingOptionsPtr[3], KBoolean cache) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "ScalePixels: not implemented for Android");
    return false;
}
KOALA_INTEROP_V5(Image_ScalePixels, KBoolean, KNativePointer, KNativePointer, KFloat*, KBoolean)

// Additional factory methods not implemented

KNativePointer impl_Image_MakeRaster(KInt imageInfoParam[6], KInteropBuffer bytesArr, KInt rowBytes) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "MakeRaster: not implemented for Android");
    return nullptr;
}
KOALA_INTEROP_3(Image_MakeRaster, KNativePointer, KInt*, KInteropBuffer, KInt)

KNativePointer impl_Image_MakeRasterData(KInt imageInfoParam[6], KNativePointer dataPtr, KInt rowBytes) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "MakeRasterData: not implemented for Android");
    return nullptr;
}
KOALA_INTEROP_3(Image_MakeRasterData, KNativePointer, KInt*, KNativePointer, KInt)

KNativePointer impl_Image_MakeFromBitmap(KNativePointer bitmapPtr) {
    // Create an Image wrapper around an existing bitmap
    jobject bitmap = reinterpret_cast<jobject>(bitmapPtr);
    if (bitmap == nullptr) {
        return nullptr;
    }

    ImageData* imageData = createImageData(bitmap);
    return reinterpret_cast<KNativePointer>(imageData);
}
KOALA_INTEROP_DIRECT_1(Image_MakeFromBitmap, KNativePointer, KNativePointer)

KNativePointer impl_Image_MakeFromPixmap(KNativePointer pixmapPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "MakeFromPixmap: not implemented for Android");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Image_MakeFromPixmap, KNativePointer, KNativePointer)

KNativePointer impl_Image_MakeFromPicture(KNativePointer picturePtr, KInt width, KInt height, KFloat matrixArr[9]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "MakeFromPicture: not implemented for Android");
    return nullptr;
}
KOALA_INTEROP_4(Image_MakeFromPicture, KNativePointer, KNativePointer, KInt, KInt, KFloat*)
