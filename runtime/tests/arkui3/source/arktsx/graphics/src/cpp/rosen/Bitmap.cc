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

#include <cstring>

// Rosen uses OH_Drawing_Bitmap instead of SkBitmap.
// We map Skia bitmap functions to Rosen OH_Drawing_Bitmap APIs.
//
// Actual NDK API (drawing_bitmap.h):
//   OH_Drawing_BitmapCreate / Destroy
//   OH_Drawing_BitmapBuild(bitmap, width, height, &OH_Drawing_BitmapFormat)
//   OH_Drawing_BitmapGetColorFormat / GetAlphaFormat
//   OH_Drawing_BitmapGetWidth / GetHeight / GetPixels
//   OH_Drawing_BitmapGetImageInfo(bitmap, &imageInfo)
//   OH_Drawing_BitmapReadPixels(bitmap, &dstInfo, dstPixels, dstRowBytes, srcX, srcY)
//   OH_Drawing_BitmapCreateFromPixels(&imageInfo, pixels, rowBytes)
//
// NOTE: OH_Drawing_BitmapBuild takes a POINTER to OH_Drawing_BitmapFormat struct,
//       not individual colorFormat/alphaFormat args.
//
// For complex Skia-specific functions (ExtractAlpha, PeekPixels, ReadPixelsToData,
// MakeShader with bitmap, GetColor), we implement stubs returning false/nullptr.

// Helper: compute bytes per pixel from OH_Drawing_ColorFormat.
static int bytesPerPixel(OH_Drawing_ColorFormat format) {
    switch (format) {
        case COLOR_FORMAT_ALPHA_8:   return 1;
        case COLOR_FORMAT_RGB_565:   return 2;
        case COLOR_FORMAT_ARGB_4444: return 2;
        case COLOR_FORMAT_RGBA_8888: return 4;
        case COLOR_FORMAT_BGRA_8888: return 4;
        default:                     return 4;
    }
}

// Helper: map Skia colorType index to OH_Drawing_ColorFormat.
// Skia colorType: 0=Unknown, 1=Alpha8, 2=RGB565, 3=ARGB4444, 4=RGBA8888, 5=BGRA8888
static OH_Drawing_ColorFormat skiaColorTypeToRosen(KInt colorType) {
    switch (colorType) {
        case 1: return COLOR_FORMAT_ALPHA_8;
        case 2: return COLOR_FORMAT_RGB_565;
        case 3: return COLOR_FORMAT_ARGB_4444;
        case 4: return COLOR_FORMAT_RGBA_8888;
        case 5: return COLOR_FORMAT_BGRA_8888;
        default: return COLOR_FORMAT_RGBA_8888;
    }
}

// Helper: map Rosen colorFormat back to approximate Skia colorType index.
static KInt rosenToSkiaColorType(OH_Drawing_ColorFormat format) {
    switch (format) {
        case COLOR_FORMAT_ALPHA_8:   return 1;
        case COLOR_FORMAT_RGB_565:   return 2;
        case COLOR_FORMAT_ARGB_4444: return 3;
        case COLOR_FORMAT_RGBA_8888: return 4;
        case COLOR_FORMAT_BGRA_8888: return 5;
        default:                     return 4;
    }
}

static void deleteBitmap(OH_Drawing_Bitmap* instance) {
    graphics_unregister_ptr(instance);
    OH_Drawing_BitmapDestroy(instance);
}

KNativePointer impl_Bitmap_GetFinalizer() {
    return fnPtr<OH_Drawing_Bitmap>(&deleteBitmap);
}
KOALA_INTEROP_DIRECT_0(Bitmap_GetFinalizer, KNativePointer)

KNativePointer impl_Bitmap_Make() {
    auto* bitmap = OH_Drawing_BitmapCreate();
    return graphics_register_ptr(bitmap);
}
KOALA_INTEROP_DIRECT_0(Bitmap_Make, KNativePointer)

KNativePointer impl_Bitmap_MakeClone(KNativePointer bitmapPtr) {
    auto* src = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    auto* bitmap = OH_Drawing_BitmapCreate();
    // Build with same dimensions and format
    OH_Drawing_BitmapFormat format;
    format.colorFormat = OH_Drawing_BitmapGetColorFormat(src);
    format.alphaFormat = OH_Drawing_BitmapGetAlphaFormat(src);
    OH_Drawing_BitmapBuild(bitmap,
        OH_Drawing_BitmapGetWidth(src),
        OH_Drawing_BitmapGetHeight(src),
        &format);
    // Copy pixel data
    void* dstPixels = OH_Drawing_BitmapGetPixels(bitmap);
    const void* srcPixels = OH_Drawing_BitmapGetPixels(src);
    if (dstPixels && srcPixels) {
        uint32_t w = OH_Drawing_BitmapGetWidth(src);
        uint32_t h = OH_Drawing_BitmapGetHeight(src);
        int bpp = bytesPerPixel(format.colorFormat);
        size_t rowBytes = w * bpp;
        memcpy(dstPixels, srcPixels, h * rowBytes);
    }
    return graphics_register_ptr(bitmap);
}
KOALA_INTEROP_DIRECT_1(Bitmap_MakeClone, KNativePointer, KNativePointer)

void impl_Bitmap_Swap(KNativePointer bitmapPtr, KNativePointer otherPtr) {
    // Rosen bitmap is an opaque pointer type; swap is not directly supported.
    // Deep-copy swap would be lossy; no-op is safest.
}
KOALA_INTEROP_DIRECT_V2(Bitmap_Swap, KNativePointer, KNativePointer)

void impl_Bitmap_GetImageInfo(KNativePointer bitmapPtr, KInt imageInfoResult[6]) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    if (imageInfoResult) {
        // ImageInfo: [colorType, alphaType, colorSpacePtr_low, colorSpacePtr_high, width, height]
        OH_Drawing_ColorFormat colorFormat = OH_Drawing_BitmapGetColorFormat(bitmap);
        OH_Drawing_AlphaFormat alphaFormat = OH_Drawing_BitmapGetAlphaFormat(bitmap);

        imageInfoResult[0] = rosenToSkiaColorType(colorFormat);

        // Map Rosen alpha format to Skia alphaType: 0=Unknown, 1=Opaque, 2=Premul, 3=Unpremul
        KInt alphaType = 2; // default Premul
        switch (alphaFormat) {
            case ALPHA_FORMAT_OPAQUE:   alphaType = 1; break;
            case ALPHA_FORMAT_PREMUL:   alphaType = 2; break;
            case ALPHA_FORMAT_UNPREMUL: alphaType = 3; break;
            default:                    alphaType = 2; break;
        }
        imageInfoResult[1] = alphaType;
        imageInfoResult[2] = 0; // colorSpace ptr low
        imageInfoResult[3] = 0; // colorSpace ptr high
        imageInfoResult[4] = static_cast<KInt>(OH_Drawing_BitmapGetWidth(bitmap));
        imageInfoResult[5] = static_cast<KInt>(OH_Drawing_BitmapGetHeight(bitmap));
    }
}
KOALA_INTEROP_V2(Bitmap_GetImageInfo, KNativePointer, KInt*)

KInt impl_Bitmap_GetRowBytesAsPixels(KNativePointer bitmapPtr) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    int width = OH_Drawing_BitmapGetWidth(bitmap);
    OH_Drawing_ColorFormat format = OH_Drawing_BitmapGetColorFormat(bitmap);
    int bpp = bytesPerPixel(format);
    return width * bpp;
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetRowBytesAsPixels, KInt, KNativePointer)

KBoolean impl_Bitmap_GetIsNull(KNativePointer bitmapPtr) {
    if (bitmapPtr == nullptr) return true;
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    return OH_Drawing_BitmapGetPixels(bitmap) == nullptr;
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetIsNull, KBoolean, KNativePointer)

KInt impl_Bitmap_GetRowBytes(KNativePointer bitmapPtr) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    int width = OH_Drawing_BitmapGetWidth(bitmap);
    OH_Drawing_ColorFormat format = OH_Drawing_BitmapGetColorFormat(bitmap);
    int bpp = bytesPerPixel(format);
    return width * bpp;
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetRowBytes, KInt, KNativePointer)

KBoolean impl_Bitmap_GetIsOpaque(KNativePointer bitmapPtr) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    OH_Drawing_ColorFormat format = OH_Drawing_BitmapGetColorFormat(bitmap);
    return format == COLOR_FORMAT_RGB_565;
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetIsOpaque, KBoolean, KNativePointer)

void impl_Bitmap_GetBounds(KNativePointer bitmapPtr, KInt rectArr[4]) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    if (rectArr) {
        rectArr[0] = 0; // left
        rectArr[1] = 0; // top
        rectArr[2] = static_cast<KInt>(OH_Drawing_BitmapGetWidth(bitmap));  // right
        rectArr[3] = static_cast<KInt>(OH_Drawing_BitmapGetHeight(bitmap)); // bottom
    }
}
KOALA_INTEROP_V2(Bitmap_GetBounds, KNativePointer, KInt*)

KBoolean impl_Bitmap_SetAlphaType(KNativePointer bitmapPtr, KInt alphaType) {
    // Rosen does not support changing alpha type after construction.
    return true;
}
KOALA_INTEROP_DIRECT_2(Bitmap_SetAlphaType, KBoolean, KNativePointer, KInt)

KInt impl_Bitmap_ComputeByteSize(KNativePointer bitmapPtr) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    int width = OH_Drawing_BitmapGetWidth(bitmap);
    int height = OH_Drawing_BitmapGetHeight(bitmap);
    OH_Drawing_ColorFormat format = OH_Drawing_BitmapGetColorFormat(bitmap);
    int bpp = bytesPerPixel(format);
    return width * height * bpp;
}
KOALA_INTEROP_DIRECT_1(Bitmap_ComputeByteSize, KInt, KNativePointer)

KBoolean impl_Bitmap_GetImmutable(KNativePointer bitmapPtr) {
    // Rosen does not have immutable bitmap concept.
    return false;
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetImmutable, KBoolean, KNativePointer)

void impl_Bitmap_SetImmutable(KNativePointer bitmapPtr) {
    // Rosen does not have immutable bitmap concept. No-op.
}
KOALA_INTEROP_DIRECT_V1(Bitmap_SetImmutable, KNativePointer)

void impl_Bitmap_Reset(KNativePointer bitmapPtr) {
    // Rosen bitmap is an opaque type; cannot truly reset in place.
    // The caller should create a new bitmap instead.
}
KOALA_INTEROP_DIRECT_V1(Bitmap_Reset, KNativePointer)

KBoolean impl_Bitmap_ComputeIsOpaque(KNativePointer bitmapPtr) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    OH_Drawing_ColorFormat format = OH_Drawing_BitmapGetColorFormat(bitmap);
    return format == COLOR_FORMAT_RGB_565;
}
KOALA_INTEROP_DIRECT_1(Bitmap_ComputeIsOpaque, KBoolean, KNativePointer)

KBoolean impl_Bitmap_SetImageInfo(KNativePointer bitmapPtr, KInt imageInfoData[6], KInt rowBytes) {
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt colorType = imageInfoData[0];
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    OH_Drawing_BitmapFormat format;
    format.colorFormat = skiaColorTypeToRosen(colorType);
    format.alphaFormat = ALPHA_FORMAT_PREMUL;
    OH_Drawing_BitmapBuild(bitmap, width, height, &format);
    return true;
}
KOALA_INTEROP_3(Bitmap_SetImageInfo, KBoolean, KNativePointer, KInt*, KInt)

KBoolean impl_Bitmap_AllocPixelsFlags(KNativePointer bitmapPtr, KInt imageInfoData[6], KInt flags) {
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt colorType = imageInfoData[0];
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    OH_Drawing_BitmapFormat format;
    format.colorFormat = skiaColorTypeToRosen(colorType);
    format.alphaFormat = ALPHA_FORMAT_PREMUL;
    OH_Drawing_BitmapBuild(bitmap, width, height, &format);
    return true;
}
KOALA_INTEROP_3(Bitmap_AllocPixelsFlags, KBoolean, KNativePointer, KInt*, KInt)

KBoolean impl_Bitmap_AllocPixelsRowBytes(KNativePointer bitmapPtr, KInt imageInfoData[6], KInt rowBytes) {
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt colorType = imageInfoData[0];
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    OH_Drawing_BitmapFormat format;
    format.colorFormat = skiaColorTypeToRosen(colorType);
    format.alphaFormat = ALPHA_FORMAT_PREMUL;
    OH_Drawing_BitmapBuild(bitmap, width, height, &format);
    return true;
}
KOALA_INTEROP_3(Bitmap_AllocPixelsRowBytes, KBoolean, KNativePointer, KInt*, KInt)

KBoolean impl_Bitmap_InstallPixels
  (KNativePointer bitmapPtr, KInt imageInfoData[6], KNativePointer pixelsPtr, KInt rowBytes) {
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt colorType = imageInfoData[0];
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    OH_Drawing_BitmapFormat format;
    format.colorFormat = skiaColorTypeToRosen(colorType);
    format.alphaFormat = ALPHA_FORMAT_PREMUL;
    OH_Drawing_BitmapBuild(bitmap, width, height, &format);

    // Copy pixel data into the newly allocated bitmap
    void* dstPixels = OH_Drawing_BitmapGetPixels(bitmap);
    if (dstPixels && pixelsPtr) {
        size_t copySize = height * rowBytes;
        memcpy(dstPixels, reinterpret_cast<const void*>(pixelsPtr), copySize);
    }
    return true;
}
KOALA_INTEROP_4(Bitmap_InstallPixels, KBoolean, KNativePointer, KInt*, KNativePointer, KInt)

KBoolean impl_Bitmap_InstallPixmap(KNativePointer bitmapPtr, KNativePointer pixmapPtr) {
    // Rosen does not have a direct pixmap concept.
    return false;
}
KOALA_INTEROP_DIRECT_2(Bitmap_InstallPixmap, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Bitmap_AllocN32Pixels(KNativePointer bitmapPtr, KInt width, KInt height, KBoolean isOpaque) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    OH_Drawing_BitmapFormat format;
    format.colorFormat = COLOR_FORMAT_RGBA_8888;
    format.alphaFormat = isOpaque ? ALPHA_FORMAT_OPAQUE : ALPHA_FORMAT_PREMUL;
    OH_Drawing_BitmapBuild(bitmap, width, height, &format);
    return true;
}
KOALA_INTEROP_DIRECT_4(Bitmap_AllocN32Pixels, KBoolean, KNativePointer, KInt, KInt, KBoolean)

KBoolean impl_Bitmap_AllocPixels(KNativePointer bitmapPtr) {
    // Pixels are already allocated during BitmapBuild.
    // If the bitmap hasn't been built yet, this is a no-op returning true.
    return true;
}
KOALA_INTEROP_DIRECT_1(Bitmap_AllocPixels, KBoolean, KNativePointer)

KNativePointer impl_Bitmap_GetPixels(KNativePointer bitmapPtr) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    auto* pixels = OH_Drawing_BitmapGetPixels(bitmap);
    if (pixels != nullptr) {
        // Return the raw pixel pointer directly (matches Skia behavior where
        // GetPixels returns a SkData wrapping the pixel memory).
        return reinterpret_cast<KNativePointer>(pixels);
    } else {
        return nullptr;
    }
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetPixels, KNativePointer, KNativePointer)

void impl_Bitmap_SetPixels(KNativePointer bitmapPtr, KNativePointer dataPtr) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    if (dataPtr == nullptr) return;
    // dataPtr is a raw pointer to pixel data; copy it into the bitmap
    void* dstPixels = OH_Drawing_BitmapGetPixels(bitmap);
    if (dstPixels) {
        OH_Drawing_ColorFormat format = OH_Drawing_BitmapGetColorFormat(bitmap);
        int bpp = bytesPerPixel(format);
        size_t byteSize = OH_Drawing_BitmapGetWidth(bitmap) * OH_Drawing_BitmapGetHeight(bitmap) * bpp;
        memcpy(dstPixels, reinterpret_cast<const void*>(dataPtr), byteSize);
    }
}
KOALA_INTEROP_DIRECT_V2(Bitmap_SetPixels, KNativePointer, KNativePointer)

KNativePointer impl_Bitmap_GetPixelRef(KNativePointer bitmapPtr) {
    // Rosen does not have a PixelRef concept.
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetPixelRef, KNativePointer, KNativePointer)

void impl_Bitmap_GetPixelRefOrigin(KNativePointer bitmapPtr, KInt packed[2]) {
    if (packed) {
        packed[0] = 0;
        packed[1] = 0;
    }
}
KOALA_INTEROP_V2(Bitmap_GetPixelRefOrigin, KNativePointer, KInt*)

void impl_Bitmap_SetPixelRef(KNativePointer bitmapPtr, KNativePointer pixelRefPtr, KInt dx, KInt dy) {
    // Rosen does not have a PixelRef concept. No-op.
}
KOALA_INTEROP_DIRECT_V4(Bitmap_SetPixelRef, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Bitmap_GetIsReadyToDraw(KNativePointer bitmapPtr) {
    if (bitmapPtr == nullptr) return false;
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    return OH_Drawing_BitmapGetPixels(bitmap) != nullptr;
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetIsReadyToDraw, KBoolean, KNativePointer)

KInt impl_Bitmap_GetGenerationId(KNativePointer bitmapPtr) {
    // Rosen does not expose generation ID.
    return 0;
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetGenerationId, KInt, KNativePointer)

KNativePointer impl_Bitmap_NotifyPixelsChanged(KNativePointer bitmapPtr) {
    // Rosen does not have notifyPixelsChanged. Return the bitmap pointer as-is.
    return bitmapPtr;
}
KOALA_INTEROP_DIRECT_1(Bitmap_NotifyPixelsChanged, KNativePointer, KNativePointer)

KNativePointer impl_Bitmap_EraseColor(KNativePointer bitmapPtr, KInt color) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    // Fill entire bitmap with the given color using a canvas
    auto* canvas = OH_Drawing_CanvasCreate();
    OH_Drawing_CanvasBind(canvas, bitmap);
    auto* brush = OH_Drawing_BrushCreate();
    OH_Drawing_BrushSetColor(brush, static_cast<uint32_t>(color));
    OH_Drawing_CanvasAttachBrush(canvas, brush);
    auto* rect = OH_Drawing_RectCreate(0, 0,
        static_cast<float>(OH_Drawing_BitmapGetWidth(bitmap)),
        static_cast<float>(OH_Drawing_BitmapGetHeight(bitmap)));
    OH_Drawing_CanvasDrawRect(canvas, rect);
    OH_Drawing_CanvasDetachBrush(canvas);
    OH_Drawing_BrushDestroy(brush);
    OH_Drawing_RectDestroy(rect);
    OH_Drawing_CanvasDestroy(canvas);
    return bitmapPtr;
}
KOALA_INTEROP_DIRECT_2(Bitmap_EraseColor, KNativePointer, KNativePointer, KInt)

void impl_Bitmap_Erase(KNativePointer bitmapPtr, KInt color, KInt rectInts[4]) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    auto* canvas = OH_Drawing_CanvasCreate();
    OH_Drawing_CanvasBind(canvas, bitmap);
    auto* brush = OH_Drawing_BrushCreate();
    OH_Drawing_BrushSetColor(brush, static_cast<uint32_t>(color));
    OH_Drawing_CanvasAttachBrush(canvas, brush);
    auto* rect = OH_Drawing_RectCreate(
        static_cast<float>(rectInts[0]),
        static_cast<float>(rectInts[1]),
        static_cast<float>(rectInts[2]),
        static_cast<float>(rectInts[3]));
    OH_Drawing_CanvasDrawRect(canvas, rect);
    OH_Drawing_CanvasDetachBrush(canvas);
    OH_Drawing_BrushDestroy(brush);
    OH_Drawing_RectDestroy(rect);
    OH_Drawing_CanvasDestroy(canvas);
}
KOALA_INTEROP_V3(Bitmap_Erase, KNativePointer, KInt, KInt*)

KInt impl_Bitmap_GetColor(KNativePointer bitmapPtr, KInt x, KInt y) {
    // OH_Drawing_BitmapGetColor does not exist in the NDK.
    // Read the pixel manually from the pixel buffer.
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    uint32_t width = OH_Drawing_BitmapGetWidth(bitmap);
    uint32_t height = OH_Drawing_BitmapGetHeight(bitmap);
    if (x < 0 || y < 0 || static_cast<uint32_t>(x) >= width || static_cast<uint32_t>(y) >= height) {
        return 0;
    }
    OH_Drawing_ColorFormat format = OH_Drawing_BitmapGetColorFormat(bitmap);
    int bpp = bytesPerPixel(format);
    void* pixels = OH_Drawing_BitmapGetPixels(bitmap);
    if (!pixels) return 0;

    uint8_t* row = static_cast<uint8_t*>(pixels) + y * (width * bpp);
    switch (format) {
        case COLOR_FORMAT_RGBA_8888: {
            uint32_t pixel = *reinterpret_cast<uint32_t*>(row + x * 4);
            return static_cast<KInt>(pixel);
        }
        case COLOR_FORMAT_BGRA_8888: {
            uint8_t b = row[x * 4];
            uint8_t g = row[x * 4 + 1];
            uint8_t r = row[x * 4 + 2];
            uint8_t a = row[x * 4 + 3];
            return static_cast<KInt>((a << 24) | (r << 16) | (g << 8) | b);
        }
        case COLOR_FORMAT_RGB_565: {
            uint16_t pixel = *reinterpret_cast<uint16_t*>(row + x * 2);
            uint8_t r = ((pixel >> 11) & 0x1F) * 255 / 31;
            uint8_t g = ((pixel >> 5) & 0x3F) * 255 / 63;
            uint8_t b = (pixel & 0x1F) * 255 / 31;
            return static_cast<KInt>((0xFF << 24) | (r << 16) | (g << 8) | b);
        }
        case COLOR_FORMAT_ALPHA_8: {
            uint8_t a = row[x];
            return static_cast<KInt>((a << 24) | (a << 16) | (a << 8) | a);
        }
        default:
            return 0;
    }
}
KOALA_INTEROP_DIRECT_3(Bitmap_GetColor, KInt, KNativePointer, KInt, KInt)

KFloat impl_Bitmap_GetAlphaf(KNativePointer bitmapPtr, KInt x, KInt y) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    uint32_t width = OH_Drawing_BitmapGetWidth(bitmap);
    uint32_t height = OH_Drawing_BitmapGetHeight(bitmap);
    if (x < 0 || y < 0 || static_cast<uint32_t>(x) >= width || static_cast<uint32_t>(y) >= height) {
        return 0.0f;
    }
    OH_Drawing_ColorFormat format = OH_Drawing_BitmapGetColorFormat(bitmap);
    int bpp = bytesPerPixel(format);
    void* pixels = OH_Drawing_BitmapGetPixels(bitmap);
    if (!pixels) return 0.0f;

    uint8_t* row = static_cast<uint8_t*>(pixels) + y * (width * bpp);
    switch (format) {
        case COLOR_FORMAT_RGBA_8888: {
            uint8_t a = row[x * 4 + 3];
            return a / 255.0f;
        }
        case COLOR_FORMAT_BGRA_8888: {
            uint8_t a = row[x * 4 + 3];
            return a / 255.0f;
        }
        case COLOR_FORMAT_ALPHA_8: {
            uint8_t a = row[x];
            return a / 255.0f;
        }
        case COLOR_FORMAT_RGB_565:
            // No alpha channel; fully opaque
            return 1.0f;
        default:
            return 0.0f;
    }
}
KOALA_INTEROP_DIRECT_3(Bitmap_GetAlphaf, KFloat, KNativePointer, KInt, KInt)

KBoolean impl_Bitmap_ExtractSubset(KNativePointer bitmapPtr, KNativePointer dstPtr, KInt rectInts[4]) {
    // Rosen does not have ExtractSubset. Return false.
    return false;
}
KOALA_INTEROP_3(Bitmap_ExtractSubset, KBoolean, KNativePointer, KNativePointer, KInt*)

KBoolean impl_Bitmap_ReadPixelsToData(KNativePointer bitmapPtr, KInt imageInfoData[6], KInt rowBytes,
                                                KInt srcX, KInt srcY, KNativePointer resultPtr) {
    // Use OH_Drawing_BitmapReadPixels if possible.
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    if (!bitmap || !resultPtr) return false;

    KInt dstWidth = imageInfoData[4];
    KInt dstHeight = imageInfoData[5];
    KInt colorType = imageInfoData[0];

    OH_Drawing_Image_Info dstInfo;
    dstInfo.width = dstWidth;
    dstInfo.height = dstHeight;
    dstInfo.colorType = skiaColorTypeToRosen(colorType);
    dstInfo.alphaType = ALPHA_FORMAT_PREMUL;

    void* dstPixels = reinterpret_cast<void*>(resultPtr);
    return OH_Drawing_BitmapReadPixels(bitmap, &dstInfo, dstPixels,
        static_cast<size_t>(rowBytes), srcX, srcY);
}
KOALA_INTEROP_6(Bitmap_ReadPixelsToData, KBoolean, KNativePointer, KInt*, KInt, KInt, KInt, KNativePointer)

KBoolean impl_Bitmap_ReadPixels(KNativePointer bitmapPtr, KNativePointer pixmapPtr, KInt srcX, KInt srcY) {
    // Rosen does not support ReadPixels with pixmap directly.
    return false;
}
KOALA_INTEROP_DIRECT_4(Bitmap_ReadPixels, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Bitmap_WritePixels(KNativePointer bitmapPtr, KNativePointer pixmapPtr, KInt dstX, KInt dstY) {
    // Rosen does not support WritePixels with pixmap directly.
    return false;
}
KOALA_INTEROP_DIRECT_4(Bitmap_WritePixels, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Bitmap_ExtractAlpha(KNativePointer bitmapPtr, KNativePointer dstPtr, KNativePointer paintPtr, KInt result[2]) {
    // Rosen does not have ExtractAlpha. Return false.
    if (result) {
        result[0] = 0;
        result[1] = 0;
    }
    return false;
}
KOALA_INTEROP_4(Bitmap_ExtractAlpha, KBoolean, KNativePointer, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_Bitmap_PeekPixels(KNativePointer bitmapPtr) {
    // Rosen does not support PeekPixels (returns a Pixmap).
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Bitmap_PeekPixels, KNativePointer, KNativePointer)

KNativePointer impl_Bitmap_MakeShader(KNativePointer bitmapPtr, KInt tmx, KInt tmy,
                                               KFloat* samplingModePtr, KFloat* localMatrixArr) {
    // OH_Drawing_ShaderEffectCreateBitmapShader does not exist in the NDK.
    // Stub: return nullptr.
    return nullptr;
}
KOALA_INTEROP_5(Bitmap_MakeShader, KNativePointer, KNativePointer, KInt, KInt, KFloat*, KFloat*)

KNativePointer impl_Bitmap_MakeImage(KNativePointer bitmapPtr) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    ImagePtr* image = new ImagePtr(OH_Drawing_ImageCreate(), ImageDeleter());
    OH_Drawing_ImageBuildFromBitmap(image->get(), bitmap);
    return graphics_register_ptr(image);
}
KOALA_INTEROP_DIRECT_1(Bitmap_MakeImage, KNativePointer, KNativePointer)
