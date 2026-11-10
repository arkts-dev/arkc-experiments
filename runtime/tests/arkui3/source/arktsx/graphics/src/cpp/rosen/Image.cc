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

#include "rosen-interop.h"

static void deleteImage(ImagePtr* image) {
    graphics_unregister_ptr(image);
    delete image;
}

KNativePointer impl_Image_GetFinalizer() {
    return fnPtr<ImagePtr>(&deleteImage);
}
KOALA_INTEROP_DIRECT_0(Image_GetFinalizer, KNativePointer)

KNativePointer impl_Image_MakeRaster(KInt imageInfoParam[6], KInteropBuffer bytesArr, KInt rowBytes) {
    OH_Drawing_Image_Info imageInfo;
    imageInfo.colorType = static_cast<OH_Drawing_ColorFormat>(imageInfoParam[0]);
    imageInfo.alphaType = static_cast<OH_Drawing_AlphaFormat>(imageInfoParam[1]);
    imageInfo.width = imageInfoParam[4];
    imageInfo.height = imageInfoParam[5];

    ImagePtr* image = new ImagePtr(OH_Drawing_ImageCreate(), ImageDeleter());
    OH_Drawing_BitmapFormat cFormat {imageInfo.colorType, imageInfo.alphaType};
    auto* bitmap = OH_Drawing_BitmapCreateFromPixels(&imageInfo, bytesArr.data, rowBytes);
    OH_Drawing_ImageBuildFromBitmap(image->get(), bitmap);
    OH_Drawing_BitmapDestroy(bitmap);
    return graphics_register_ptr(image);
}
KOALA_INTEROP_3(Image_MakeRaster, KNativePointer, KInt*, KInteropBuffer, KInt)

KNativePointer impl_Image_MakeRasterData(KInt imageInfoParam[6], KNativePointer dataPtr, KInt rowBytes) {
    OH_Drawing_Image_Info imageInfo;
    imageInfo.colorType = static_cast<OH_Drawing_ColorFormat>(imageInfoParam[0]);
    imageInfo.alphaType = static_cast<OH_Drawing_AlphaFormat>(imageInfoParam[1]);
    imageInfo.width = imageInfoParam[4];
    imageInfo.height = imageInfoParam[5];

    ImagePtr* image = new ImagePtr(OH_Drawing_ImageCreate(), ImageDeleter());
    OH_Drawing_BitmapFormat cFormat {imageInfo.colorType, imageInfo.alphaType};
    auto* bitmap = OH_Drawing_BitmapCreateFromPixels(&imageInfo, graphics_ptr<RosenData>(dataPtr)->writable_data(), rowBytes);
    OH_Drawing_ImageBuildFromBitmap(image->get(), bitmap);
    OH_Drawing_BitmapDestroy(bitmap);
    return graphics_register_ptr(image);
}
KOALA_INTEROP_3(Image_MakeRasterData, KNativePointer, KInt*, KNativePointer, KInt)

KNativePointer impl_Image_MakeFromBitmap(KNativePointer bitmapPtr) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    ImagePtr* image = new ImagePtr(OH_Drawing_ImageCreate(), ImageDeleter());
    OH_Drawing_ImageBuildFromBitmap(image->get(), bitmap);
    return graphics_register_ptr(image);
}
KOALA_INTEROP_DIRECT_1(Image_MakeFromBitmap, KNativePointer, KNativePointer)

KNativePointer impl_Image_MakeFromPixmap(KNativePointer pixmapPtr) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Image_MakeFromPixmap, KNativePointer, KNativePointer)

KNativePointer impl_Image_MakeFromPicture(KNativePointer picturePtr, KInt width, KInt height, KFloat matrixArr[9]) {
    return nullptr;
}
KOALA_INTEROP_4(Image_MakeFromPicture, KNativePointer, KNativePointer, KInt, KInt, KFloat*)

KNativePointer impl_Image_MakeFromEncodedData(KNativePointer data) {
    if (!data) return nullptr;

    // Assume dataPtr points to RosenData which has a data() method
    RosenData* rosenData = graphics_ptr<RosenData>(data);
    if (!rosenData) return nullptr;
    uint32_t width = 0;
    uint32_t height = 0;

    OH_ImageSourceNative* imageSource = nullptr;
    OH_PixelmapNative* pixelMap = nullptr;
    Image_ErrorCode success = OH_ImageSourceNative_CreateFromData((uint8_t*)rosenData->writable_data(), rosenData->getSize(), &imageSource);
    if (success != IMAGE_SUCCESS) { return nullptr; }
    OH_ImageSource_Info *info;
    OH_ImageSourceInfo_Create(&info);
    OH_ImageSourceNative_GetImageInfo(imageSource, 0, info);
    OH_ImageSourceInfo_GetWidth(info, &width);
    OH_ImageSourceInfo_GetHeight(info, &height);

    OH_DecodingOptions *options;
    OH_DecodingOptions_Create(&options);
    OH_DecodingOptions_SetPixelFormat(options, PIXEL_FORMAT_RGBA_8888);
    success = OH_ImageSourceNative_CreatePixelmap(imageSource, options, &pixelMap);
    if (success != IMAGE_SUCCESS) {
        OH_ImageSourceNative_Release(imageSource);
        return nullptr;
    }
    size_t size = width * height * 4;
    uint8_t * decoded_image = (uint8_t*)malloc(size);
    OH_PixelmapNative_ReadPixels(pixelMap, decoded_image, &size);
    OH_PixelmapNative_Release(pixelMap);
    OH_ImageSourceNative_Release(imageSource);


    // Create image from decoded RGBA data
    OH_Drawing_Image_Info imageInfo;
    imageInfo.colorType = COLOR_FORMAT_RGBA_8888;
    imageInfo.alphaType = ALPHA_FORMAT_OPAQUE;
    imageInfo.width = width;
    imageInfo.height = height;

    ImagePtr* image = new ImagePtr(OH_Drawing_ImageCreate(), ImageDeleter());
    if (!image) { return nullptr; }
    size_t rowBytes = imageInfo.width * 4;
    OH_Drawing_Bitmap* bitmap = OH_Drawing_BitmapCreateFromPixels(&imageInfo, decoded_image, rowBytes);
    if (!bitmap) {
        OH_Drawing_ImageDestroy(image->get());
        free(decoded_image);
        return nullptr;
    }

    OH_Drawing_ImageBuildFromBitmap(image->get(), bitmap);
    OH_Drawing_BitmapDestroy(bitmap);
    free(decoded_image);
    return graphics_register_ptr(image);
}
KOALA_INTEROP_DIRECT_1(Image_MakeFromEncodedData, KNativePointer, KNativePointer)

KNativePointer impl_Image_MakeFromEncoded(KInteropBuffer buffer) {
    auto* bytes = reinterpret_cast<KByte*>(malloc(buffer.length));
    if (!bytes) return nullptr;
    memcpy(bytes, reinterpret_cast<KByte*>(buffer.data), buffer.length);
    
    // Assume dataPtr points to RosenData which has a data() method
    auto* rosenData = new RosenData(bytes, buffer.length, true);
    if (!rosenData) return nullptr;
    return impl_Image_MakeFromEncodedData(rosenData);
}
KOALA_INTEROP_1(Image_MakeFromEncoded, KNativePointer, KInteropBuffer)

KNativePointer impl_Image_MakeRasterFromCompressed(KNativePointer dataPtr, KInt width, KInt height, KInt compressionType) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_4(Image_MakeRasterFromCompressed, KNativePointer, KNativePointer, KInt, KInt, KInt)

KNativePointer impl_Image_MakeTextureFromCompressed(KNativePointer contextPtr, KNativePointer dataPtr, KInt width, KInt height, KInt compressionType) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_5(Image_MakeTextureFromCompressed, KNativePointer, KNativePointer, KNativePointer, KInt, KInt, KInt)

void impl_Image_GetImageInfo(KNativePointer imagePtr, KInt imageInfoResult[6]) {
    auto* image = graphics_ptr<ImagePtr>(imagePtr);
    OH_Drawing_Image_Info imageInfo;
    OH_Drawing_ImageGetImageInfo(image->get(), &imageInfo);
    imageInfoResult[0] = static_cast<int>(imageInfo.colorType);
    imageInfoResult[1] = static_cast<int>(imageInfo.alphaType);
    imageInfoResult[2] = 0;
    imageInfoResult[3] = 0;
    imageInfoResult[4] = imageInfo.width;
    imageInfoResult[5] = imageInfo.height;
}
KOALA_INTEROP_V2(Image_GetImageInfo, KNativePointer, KInt*)

KNativePointer impl_Image_EncodeToData(KNativePointer imagePtr, KInt format, KInt quality) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(Image_EncodeToData, KNativePointer, KNativePointer, KInt, KInt)

KNativePointer impl_Image_MakeShader(KNativePointer imagePtr, KFloat localMatrixArr[9], KInt tmx, KInt tmy, KFloat samplingModePtr[3]) {
    return nullptr;
}
KOALA_INTEROP_5(Image_MakeShader, KNativePointer, KNativePointer, KFloat*, KInt, KInt, KFloat*)

KNativePointer impl_Image_MakeRasterImage(KNativePointer imagePtr) {
    auto sPtr = reinterpret_cast<ImagePtr*>(imagePtr);
    auto result = new ImagePtr(*sPtr);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_1(Image_MakeRasterImage, KNativePointer, KNativePointer)

KBoolean impl_Image_PeekPixelsToPixmap(KNativePointer imagePtr, KNativePointer pixmapPtr) {
    return false;
}
KOALA_INTEROP_DIRECT_2(Image_PeekPixelsToPixmap, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Image_ReadPixelsBitmap(KNativePointer imagePtr, KNativePointer contextPtr, KNativePointer bitmapPtr, KInt srcX, KInt srcY, KBoolean cache) {
    return false;
}
KOALA_INTEROP_DIRECT_6(Image_ReadPixelsBitmap, KBoolean, KNativePointer, KNativePointer, KNativePointer, KInt, KInt, KBoolean)

KBoolean impl_Image_ReadPixelsPixmap(KNativePointer imagePtr, KNativePointer pixmapPtr, KInt srcX, KInt srcY, KBoolean cache) {
    return false;
}
KOALA_INTEROP_DIRECT_5(Image_ReadPixelsPixmap, KBoolean, KNativePointer, KNativePointer, KInt, KInt, KBoolean)

KBoolean impl_Image_ScalePixels(KNativePointer imagePtr, KNativePointer pixmapPtr, KFloat samplingOptionsPtr[3], KBoolean cache) {
    return false;
}
KOALA_INTEROP_4(Image_ScalePixels, KBoolean, KNativePointer, KNativePointer, KFloat*, KBoolean)

KNativePointer impl_Image_EncodeRgbaToJpeg(KNativePointer rgbaPtr, KInt width, KInt height, KInt quality) {
    uint8_t* rgba = reinterpret_cast<uint8_t*>(rgbaPtr);

    OH_PixelmapNative* pixelMap = nullptr;
    OH_Pixelmap_InitializationOptions *options;
    OH_PixelmapInitializationOptions_Create(&options);
    OH_PixelmapInitializationOptions_SetWidth(options, width);
    OH_PixelmapInitializationOptions_SetHeight(options, height);
    OH_PixelmapInitializationOptions_SetPixelFormat(options, PIXEL_FORMAT_RGBA_8888);
    OH_PixelmapInitializationOptions_SetSrcPixelFormat(options, PIXEL_FORMAT_RGBA_8888);
    OH_PixelmapInitializationOptions_SetAlphaType(options, PIXELMAP_ALPHA_TYPE_OPAQUE);
    OH_PixelmapInitializationOptions_SetRowStride(options, width * 4);
    OH_PixelmapNative_CreatePixelmap(rgba, width * height * 4, options, &pixelMap);

    OH_ImagePackerNative* imagePacker = nullptr;
    OH_PackingOptions* packOptions = nullptr;

    Image_ErrorCode success = OH_ImagePackerNative_Create(&imagePacker);
    if (success != IMAGE_SUCCESS) {
        return nullptr;
    }
    success = OH_PackingOptions_Create(&packOptions);
    if (success != IMAGE_SUCCESS) {
        OH_ImagePackerNative_Release(imagePacker);
        return nullptr;
    }
    Image_MimeType jpegMime = {
        .data = (char*)"image/jpeg",
        .size = strlen("image/jpeg")
    };
    success = OH_PackingOptions_SetMimeType(packOptions, &jpegMime);
    if (success != IMAGE_SUCCESS) {
        OH_PackingOptions_Release(packOptions);
        OH_ImagePackerNative_Release(imagePacker);
        return nullptr;
    }
    success = OH_PackingOptions_SetQuality(packOptions, quality);
    if (success != IMAGE_SUCCESS) {
        OH_PackingOptions_Release(packOptions);
        OH_ImagePackerNative_Release(imagePacker);
        return nullptr;
    }
    size_t jpegSize = width * height * 4;
    uint8_t* jpegData = (uint8_t*)malloc(jpegSize);
    success = OH_ImagePackerNative_PackToDataFromPixelmap(imagePacker, packOptions, pixelMap, jpegData, &jpegSize);
    if (success != IMAGE_SUCCESS) {
        OH_PackingOptions_Release(packOptions);
        OH_ImagePackerNative_Release(imagePacker);
        return nullptr;
    }

    if (success == IMAGE_SUCCESS) {
        auto memory = new KByte[jpegSize];
        memcpy(memory, reinterpret_cast<const char*>(jpegData), jpegSize);
        free(jpegData);
        auto data = new RosenData(memory, jpegSize, true);
        return graphics_register_ptr(data);
    } else {
        return nullptr;
    }
}
KOALA_INTEROP_DIRECT_4(Image_EncodeRgbaToJpeg, KNativePointer, KNativePointer, KInt, KInt, KInt)
