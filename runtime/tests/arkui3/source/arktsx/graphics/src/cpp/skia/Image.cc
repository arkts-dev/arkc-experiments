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

#include <cstddef>
#include <memory>

#include "include/gpu/ganesh/GrDirectContext.h"
#include "SkCodec.h"
#include "SkData.h"
#include "SkSize.h"
#include "SkPicture.h"
#include "SkImage.h"
#include "SkBitmap.h"
#include "SkImageGenerator.h"
#include "graphics-interop.h"
#include "graphics-interop-utils.h"
#include "SkStream.h"
#include "SkTextureCompressionType.h"
#include "ganesh/SkImageGanesh.h"
#include "codec/SkEncodedImageFormat.h"
#include "encode/SkJpegEncoder.h"
#include "encode/SkPngEncoder.h"
#include "src/image/SkImage_Base.h"
#include "encode/SkWebpEncoder.h"
#include "SkData.h"

KNativePointer impl_Image_MakeRaster(KInt imageInfoParam[6], KInteropBuffer bytesArr, KInt rowBytes) {
    auto colorType = imageInfoParam[0];
    auto alphaType = imageInfoParam[1];
    KNativePointer colorSpacePtr = reinterpret_cast<KNativePointer>(
        (static_cast<uint64_t>(static_cast<uint32_t>(imageInfoParam[3])) << 32) |
        static_cast<uint32_t>(imageInfoParam[2]));
    auto width = imageInfoParam[4];
    auto height = imageInfoParam[5];

    auto imageInfo = SkImageInfo::Make(width, height,
                                       static_cast<SkColorType>(colorType),
                                       static_cast<SkAlphaType>(alphaType),
                                       sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr)));

    return graphics_register_ptr(SkImages::RasterFromPixmapCopy(SkPixmap(imageInfo, bytesArr.data, rowBytes)).release());
}
KOALA_INTEROP_3(Image_MakeRaster, KNativePointer, KInt*, KInteropBuffer, KInt)

KNativePointer impl_Image_MakeRasterData(KInt imageInfoParam[6], KNativePointer dataPtr, KInt rowBytes) {
    auto colorType = imageInfoParam[0];
    auto alphaType = imageInfoParam[1];
    KNativePointer colorSpacePtr = reinterpret_cast<KNativePointer>(
        (static_cast<uint64_t>(static_cast<uint32_t>(imageInfoParam[3])) << 32) |
        static_cast<uint32_t>(imageInfoParam[2]));
    auto width = imageInfoParam[4];
    auto height = imageInfoParam[5];

    auto imageInfo = SkImageInfo::Make(width, height,
                                       static_cast<SkColorType>(colorType),
                                       static_cast<SkAlphaType>(alphaType),
                                       sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr)));
    return graphics_register_ptr(SkImages::RasterFromData(imageInfo, sk_ref_sp(graphics_ptr<SkData>(dataPtr)), rowBytes).release());

}
KOALA_INTEROP_3(Image_MakeRasterData, KNativePointer, KInt*, KNativePointer, KInt)

KNativePointer impl_Image_MakeFromBitmap(KNativePointer bitmapPtr) {
    return graphics_register_refptr(SkImages::RasterFromBitmap(graphics_ref<SkBitmap>(bitmapPtr)).release());
}
KOALA_INTEROP_DIRECT_1(Image_MakeFromBitmap, KNativePointer, KNativePointer)

void releasePixmap(const void* pixels, void* pixmap) {
    delete (SkPixmap*)pixmap;
}
KNativePointer impl_Image_MakeFromPixmap(KNativePointer pixmapPtr) {
    auto pixmap = graphics_ptr<SkPixmap>(pixmapPtr);
    auto image = SkImages::RasterFromPixmap(*pixmap, releasePixmap, pixmap);
    return graphics_register_refptr(image.release());
}
KOALA_INTEROP_DIRECT_1(Image_MakeFromPixmap, KNativePointer, KNativePointer)

KNativePointer impl_Image_MakeFromPicture(KNativePointer picturePtr, KInt width, KInt height, KFloat matrixArr[9]) {
    auto picture = sk_ref_sp(graphics_ptr<SkPicture>(picturePtr));
    auto matrix = graphicsMatrix(matrixArr);
    auto colorSpace = SkColorSpace::MakeSRGB();
#if DEBUG_TYPE_VALIDATION
    fprintf(stderr, "Image_MakeFromPicture: registering colorSpace %p\n", colorSpace.get());
#endif
    graphics_register_existing_refptr(colorSpace.get());
    auto image = SkImages::DeferredFromPicture(
        picture, SkISize::Make(width, height), matrix.get(), nullptr, SkImages::BitDepth::kU8, colorSpace);
    return graphics_register_refptr(image.release());
}
KOALA_INTEROP_4(Image_MakeFromPicture, KNativePointer, KNativePointer, KInt, KInt, KFloat*)

KNativePointer impl_Image_MakeFromEncoded(KInteropBuffer buffer) {
    auto encodedData = SkData::MakeWithCopy(static_cast<KByte*>(buffer.data), buffer.length);
    return graphics_register_refptr(SkImages::DeferredFromEncodedData(encodedData).release());
}
KOALA_INTEROP_1(Image_MakeFromEncoded, KNativePointer, KInteropBuffer)

KNativePointer impl_Image_MakeFromEncodedData(KNativePointer dataPtr) {
    auto data = sk_ref_sp(graphics_ptr<SkData>(dataPtr));
    return graphics_register_refptr(SkImages::DeferredFromEncodedData(data).release());
}
KOALA_INTEROP_DIRECT_1(Image_MakeFromEncodedData, KNativePointer, KNativePointer)

static void unrefImage(SkRefCnt* p) {
    graphics_unregister_ptr(static_cast<SkImage*>(p));
    p->unref();
}

KNativePointer impl_Image_GetFinalizer() {
    return fnPtr<SkRefCnt>(&unrefImage);
}
KOALA_INTEROP_DIRECT_0(Image_GetFinalizer, KNativePointer)

KNativePointer impl_Image_MakeRasterFromCompressed(KNativePointer dataPtr, KInt width, KInt height, KInt compressionType) {
    auto data = sk_ref_sp(graphics_ptr<SkData>(dataPtr));
    auto image = SkImages::RasterFromCompressedTextureData(data, width, height, static_cast<SkTextureCompressionType>(compressionType));
    return graphics_register_refptr(image.release());
}
KOALA_INTEROP_DIRECT_4(Image_MakeRasterFromCompressed, KNativePointer, KNativePointer, KInt, KInt, KInt)

KNativePointer impl_Image_MakeTextureFromCompressed(KNativePointer contextPtr, KNativePointer dataPtr, KInt width, KInt height, KInt compressionType) {
    auto context = graphics_ptr<GrDirectContext>(contextPtr);
    auto data = sk_ref_sp(graphics_ptr<SkData>(dataPtr));
    auto image = SkImages::TextureFromCompressedTextureData(context, data, width, height,
                                                            static_cast<SkTextureCompressionType>(compressionType));
    return graphics_register_refptr(image.release());
}
KOALA_INTEROP_DIRECT_5(Image_MakeTextureFromCompressed, KNativePointer, KNativePointer, KNativePointer, KInt, KInt, KInt)

void impl_Image_GetImageInfo(KNativePointer imagePtr, KInt imageInfoResult[6]) {
    auto imageInfo = graphics_ptr<SkImage>(imagePtr)->imageInfo();
    graphics::ImageInfo::writeImageInfoForInterop(imageInfo, imageInfoResult);
}
KOALA_INTEROP_V2(Image_GetImageInfo, KNativePointer, KInt*)

static sk_sp<SkData> encode_data(SkEncodedImageFormat type, const SkBitmap& bitmap, int quality) {
    SkPixmap src;
    if (!bitmap.peekPixels(&src)) {
        return nullptr;
    }
    SkDynamicMemoryWStream buf;
    switch (type) {
        case SkEncodedImageFormat::kPNG: {
            bool success = SkPngEncoder::Encode(&buf, src, {});
            return success ? buf.detachAsData() : nullptr;
        }
        case SkEncodedImageFormat::kJPEG: {
            SkJpegEncoder::Options opts;
            opts.fQuality = quality;
            bool success = SkJpegEncoder::Encode(&buf, src, opts);
            return success ? buf.detachAsData() : nullptr;
        }
        case SkEncodedImageFormat::kWEBP: {
            SkWebpEncoder::Options opts;
            opts.fQuality = quality;
            bool success = SkWebpEncoder::Encode(&buf, src, opts);
            return success ? buf.detachAsData() : nullptr;
        }
        default:
            SkUNREACHABLE;
    }
}

KNativePointer impl_Image_EncodeToData(KNativePointer imagePtr, KInt format, KInt quality) {
    auto imageBase = graphics_ptr<SkImage_Base>(imagePtr);
    auto grContext = imageBase->directContext();
    SkBitmap bitmap;
    SkData* data = nullptr;

    if (imageBase->getROPixels(grContext, &bitmap)) {
        data = encode_data(static_cast<SkEncodedImageFormat>(format), bitmap, quality).release();
    }
    return graphics_register_ptr(data);

}
KOALA_INTEROP_DIRECT_3(Image_EncodeToData, KNativePointer, KNativePointer, KInt, KInt)

static bool encode_to_stream(SkWStream* stream, SkEncodedImageFormat type, const SkBitmap& bitmap, int quality) {
    SkPixmap src;
    if (!bitmap.peekPixels(&src)) {
        return false;
    }
    switch (type) {
        case SkEncodedImageFormat::kPNG:
            return SkPngEncoder::Encode(stream, src, {});
        case SkEncodedImageFormat::kJPEG: {
            SkJpegEncoder::Options opts;
            opts.fQuality = quality;
            return SkJpegEncoder::Encode(stream, src, opts);
        }
        case SkEncodedImageFormat::kWEBP: {
            SkWebpEncoder::Options opts;
            opts.fQuality = quality;
            return SkWebpEncoder::Encode(stream, src, opts);
        }
        default:
            return false;
    }
}

/**
 * Simple fixed-buffer WStream that writes directly into user-provided memory.
 */
class FixedBufferWStream : public SkWStream {
public:
    FixedBufferWStream(void* buffer, size_t size)
        : fBuffer(reinterpret_cast<char*>(buffer))
        , fSize(size)
        , fWritten(0) {}

    bool write(const void* buffer, size_t size) override {
        if (fWritten + size > fSize) {
            return false;
        }
        memcpy(fBuffer + fWritten, buffer, size);
        fWritten += size;
        return true;
    }

    size_t bytesWritten() const override { return fWritten; }

private:
    char*   fBuffer;
    size_t  fSize;
    size_t  fWritten;
};

/**
 * Encode image directly into a pre-allocated buffer — zero extra copies.
 * Returns number of bytes written, or -1 on error, or -2 if buffer too small.
 */
KInt impl_Image_EncodeToBuffer(KNativePointer imagePtr, KInt format, KInt quality, KNativePointer destPtr, KInt destSize) {
    auto imageBase = graphics_ptr<SkImage_Base>(imagePtr);
    auto grContext = imageBase->directContext();
    SkBitmap bitmap;

    if (!imageBase->getROPixels(grContext, &bitmap)) {
        return -1;
    }

    void* dest = reinterpret_cast<void*>(destPtr);
    FixedBufferWStream wstream(dest, static_cast<size_t>(destSize));
    bool success = encode_to_stream(&wstream, static_cast<SkEncodedImageFormat>(format), bitmap, quality);
    if (!success) {
        if (wstream.bytesWritten() >= static_cast<size_t>(destSize)) {
            return -2; // buffer too small
        }
        return -1; // encoding error
    }
    return static_cast<KInt>(wstream.bytesWritten());
}
KOALA_INTEROP_DIRECT_5(Image_EncodeToBuffer, KInt, KNativePointer, KInt, KInt, KNativePointer, KInt)

KNativePointer impl_Image_EncodeRgbaToJpeg(KNativePointer rgbaPtr, KInt width, KInt height, KInt quality) {
    auto info = SkImageInfo::Make(width, height, kRGBA_8888_SkColorType, kOpaque_SkAlphaType, SkColorSpace::MakeSRGB());
    size_t rowBytes = info.minRowBytes();
    auto data = SkData::MakeWithoutCopy(reinterpret_cast<const void*>(rgbaPtr), rowBytes * height);
    SkPixmap pixmap(info, data->data(), rowBytes);
    SkDynamicMemoryWStream buf;
    SkJpegEncoder::Options opts;
    opts.fQuality = quality;
    if (SkJpegEncoder::Encode(&buf, pixmap, opts)) {
        return graphics_register_ptr(buf.detachAsData().release());
    }
    return nullptr;
}
KOALA_INTEROP_DIRECT_4(Image_EncodeRgbaToJpeg, KNativePointer, KNativePointer, KInt, KInt, KInt)

KNativePointer impl_Image_MakeShader(KNativePointer imagePtr, KFloat localMatrixArr[9], KInt tmx, KInt tmy, KFloat samplingModePtr[3]) {
    auto localMatrix = graphicsMatrix(localMatrixArr);
    auto shader = graphics_ptr<SkImage>(imagePtr)->makeShader(
        static_cast<SkTileMode>(tmx),
        static_cast<SkTileMode>(tmy),
        graphics::SamplingMode::unpackFromFloatArray(samplingModePtr),
        localMatrix.get());
    return graphics_register_ptr(shader.release());
}
KOALA_INTEROP_5(Image_MakeShader, KNativePointer, KNativePointer, KFloat*, KInt, KInt, KFloat*)

KNativePointer impl_Image_MakeRasterImage(KNativePointer imagePtr) {
    auto raster = graphics_ptr<SkImage>(imagePtr)->makeRasterImage();
    return graphics_register_refptr(raster.release());
}
KOALA_INTEROP_DIRECT_1(Image_MakeRasterImage, KNativePointer, KNativePointer)

KBoolean impl_Image_PeekPixelsToPixmap(KNativePointer imagePtr, KNativePointer pixmapPtr) {
    return graphics_ptr<SkImage>(imagePtr)->peekPixels(graphics_ptr<SkPixmap>(pixmapPtr));
}
KOALA_INTEROP_DIRECT_2(Image_PeekPixelsToPixmap, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Image_ReadPixelsBitmap(KNativePointer imagePtr, KNativePointer contextPtr, KNativePointer bitmapPtr, KInt srcX, KInt srcY, KBoolean cache) {
    auto context = graphics_ptr<GrDirectContext>(contextPtr);
    auto bitmap = graphics_ptr<SkBitmap>(bitmapPtr);
    auto cachingHint = cache ? SkImage::CachingHint::kAllow_CachingHint : SkImage::CachingHint::kDisallow_CachingHint;
    return graphics_ptr<SkImage>(imagePtr)->readPixels(context, bitmap->info(), bitmap->getPixels(), bitmap->pixmap().rowBytes(),
                                              srcX, srcY, cachingHint);
}
KOALA_INTEROP_DIRECT_6(Image_ReadPixelsBitmap, KBoolean, KNativePointer, KNativePointer, KNativePointer, KInt, KInt, KBoolean)

KBoolean impl_Image_ReadPixelsPixmap(KNativePointer imagePtr, KNativePointer pixmapPtr, KInt srcX, KInt srcY, KBoolean cache) {
    auto cachingHint = cache ? SkImage::CachingHint::kAllow_CachingHint : SkImage::CachingHint::kDisallow_CachingHint;
    return graphics_ptr<SkImage>(imagePtr)->readPixels(graphics_ref<SkPixmap>(pixmapPtr), srcX, srcY, cachingHint);
}
KOALA_INTEROP_DIRECT_5(Image_ReadPixelsPixmap, KBoolean, KNativePointer, KNativePointer, KInt, KInt, KBoolean)

KBoolean impl_Image_ScalePixels(KNativePointer imagePtr, KNativePointer pixmapPtr, KFloat samplingOptionsPtr[3], KBoolean cache) {
    auto cachingHint = cache ? SkImage::CachingHint::kAllow_CachingHint : SkImage::CachingHint::kDisallow_CachingHint;
    return graphics_ptr<SkImage>(imagePtr)->scalePixels(graphics_ref<SkPixmap>(pixmapPtr),
                                               graphics::SamplingMode::unpackFromFloatArray(samplingOptionsPtr),
                                               cachingHint);
}
KOALA_INTEROP_4(Image_ScalePixels, KBoolean, KNativePointer, KNativePointer, KFloat*, KBoolean)
