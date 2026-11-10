/*
 * Copyright (c) 20`-2023 Huawei Device Co., Ltd.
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

#include "SkBitmap.h"
#include "SkPixelRef.h"
#include "SkSamplingOptions.h"
#include "SkShader.h"
#include "SkImage.h"

#include "graphics-interop.h"

static void deleteBitmap(SkBitmap* instance) {
    graphics_unregister_ptr(instance);
    delete instance;
}

KNativePointer impl_Bitmap_GetFinalizer() {
    return fnPtr<SkBitmap>(&deleteBitmap);
}
KOALA_INTEROP_DIRECT_0(Bitmap_GetFinalizer, KNativePointer)

KNativePointer impl_Bitmap_Make() {
    return graphics_register_ptr(new SkBitmap());
}
KOALA_INTEROP_DIRECT_0(Bitmap_Make, KNativePointer)

KNativePointer impl_Bitmap_MakeClone(KNativePointer bitmapPtr) {
    return graphics_register_ptr(new SkBitmap(graphics_ref<SkBitmap>(bitmapPtr)));
}
KOALA_INTEROP_DIRECT_1(Bitmap_MakeClone, KNativePointer, KNativePointer)

void impl_Bitmap_Swap(KNativePointer bitmapPtr, KNativePointer otherPtr) {
    graphics_ptr<SkBitmap>(bitmapPtr)->swap(graphics_ref<SkBitmap>(otherPtr));
}
KOALA_INTEROP_DIRECT_V2(Bitmap_Swap, KNativePointer, KNativePointer)

void impl_Bitmap_GetImageInfo(KNativePointer bitmapPtr, KInt imageInfoResult[6]) {
  auto imageInfo = graphics_ptr<SkBitmap>(bitmapPtr)->info();
  graphics::ImageInfo::writeImageInfoForInterop(imageInfo, imageInfoResult);
}
KOALA_INTEROP_V2(Bitmap_GetImageInfo, KNativePointer, KInt*)

KInt impl_Bitmap_GetRowBytesAsPixels(KNativePointer bitmapPtr) {
    return graphics_ptr<SkBitmap>(bitmapPtr)->rowBytesAsPixels();
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetRowBytesAsPixels, KInt, KNativePointer)

KBoolean impl_Bitmap_GetIsNull(KNativePointer bitmapPtr) {
    return graphics_ptr<SkBitmap>(bitmapPtr)->isNull();
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetIsNull, KBoolean, KNativePointer)

KInt impl_Bitmap_GetRowBytes(KNativePointer bitmapPtr) {
    return static_cast<KInt>(graphics_ptr<SkBitmap>(bitmapPtr)->rowBytes());
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetRowBytes, KInt, KNativePointer)

KBoolean impl_Bitmap_GetIsOpaque(KNativePointer bitmapPtr) {
    return graphics_ptr<SkBitmap>(bitmapPtr)->isOpaque();
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetIsOpaque, KBoolean, KNativePointer)

void impl_Bitmap_GetBounds(KNativePointer bitmapPtr, KInt rectArr[4]) {
    graphics::IRect::toArray(graphics_ptr<SkBitmap>(bitmapPtr)->bounds(), rectArr);
}
KOALA_INTEROP_V2(Bitmap_GetBounds, KNativePointer, KInt*)

KBoolean impl_Bitmap_SetAlphaType(KNativePointer bitmapPtr, KInt alphaType) {
    return graphics_ptr<SkBitmap>(bitmapPtr)->setAlphaType(static_cast<SkAlphaType>(alphaType));
}
KOALA_INTEROP_DIRECT_2(Bitmap_SetAlphaType, KBoolean, KNativePointer, KInt)

KInt impl_Bitmap_ComputeByteSize(KNativePointer bitmapPtr) {
    return static_cast<KInt>(graphics_ptr<SkBitmap>(bitmapPtr)->computeByteSize());
}
KOALA_INTEROP_DIRECT_1(Bitmap_ComputeByteSize, KInt, KNativePointer)

KBoolean impl_Bitmap_GetImmutable(KNativePointer bitmapPtr) {
    return graphics_ptr<SkBitmap>(bitmapPtr)->isImmutable();
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetImmutable, KBoolean, KNativePointer)

void impl_Bitmap_SetImmutable(KNativePointer bitmapPtr) {
    graphics_ptr<SkBitmap>(bitmapPtr)->setImmutable();
}
KOALA_INTEROP_DIRECT_V1(Bitmap_SetImmutable, KNativePointer)

void impl_Bitmap_Reset(KNativePointer bitmapPtr) {
    graphics_ptr<SkBitmap>(bitmapPtr)->reset();
}
KOALA_INTEROP_DIRECT_V1(Bitmap_Reset, KNativePointer)

KBoolean impl_Bitmap_ComputeIsOpaque(KNativePointer bitmapPtr) {
    return SkBitmap::ComputeIsOpaque(graphics_ref<SkBitmap>(bitmapPtr));
}
KOALA_INTEROP_DIRECT_1(Bitmap_ComputeIsOpaque, KBoolean, KNativePointer)

KBoolean impl_Bitmap_SetImageInfo(KNativePointer bitmapPtr, KInt imageInfoData[6], KInt rowBytes) {
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt colorType = imageInfoData[0];
    KInt alphaType = imageInfoData[1];
    KNativePointer colorSpacePtr = graphics_colorSpacePtrFromImageInfo(imageInfoData);
    auto imageInfo = SkImageInfo::Make(width, height,
                                       static_cast<SkColorType>(colorType),
                                       static_cast<SkAlphaType>(alphaType),
                                       sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr)));
    return graphics_ptr<SkBitmap>(bitmapPtr)->setInfo(imageInfo, rowBytes);
}
KOALA_INTEROP_3(Bitmap_SetImageInfo, KBoolean, KNativePointer, KInt*, KInt)

KBoolean impl_Bitmap_AllocPixelsFlags(KNativePointer bitmapPtr, KInt imageInfoData[6], KInt flags) {
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt colorType = imageInfoData[0];
    KInt alphaType = imageInfoData[1];
    KNativePointer colorSpacePtr = graphics_colorSpacePtrFromImageInfo(imageInfoData);
    auto imageInfo = SkImageInfo::Make(width, height,
                                       static_cast<SkColorType>(colorType),
                                       static_cast<SkAlphaType>(alphaType),
                                       sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr)));
    return graphics_ptr<SkBitmap>(bitmapPtr)->tryAllocPixelsFlags(imageInfo, static_cast<uint32_t>(flags));
}
KOALA_INTEROP_3(Bitmap_AllocPixelsFlags, KBoolean, KNativePointer, KInt*, KInt)

KBoolean impl_Bitmap_AllocPixelsRowBytes(KNativePointer bitmapPtr, KInt imageInfoData[6], KInt rowBytes) {
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt colorType = imageInfoData[0];
    KInt alphaType = imageInfoData[1];
    KNativePointer colorSpacePtr = graphics_colorSpacePtrFromImageInfo(imageInfoData);
    auto imageInfo = SkImageInfo::Make(width, height,
                                       static_cast<SkColorType>(colorType),
                                       static_cast<SkAlphaType>(alphaType),
                                       sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr)));
    return graphics_ptr<SkBitmap>(bitmapPtr)->tryAllocPixels(imageInfo, static_cast<size_t>(rowBytes));
}
KOALA_INTEROP_3(Bitmap_AllocPixelsRowBytes, KBoolean, KNativePointer, KInt*, KInt)

KBoolean impl_Bitmap_InstallPixels
  (KNativePointer bitmapPtr, KInt imageInfoData[6], KNativePointer pixelsPtr, KInt rowBytes) {
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt colorType = imageInfoData[0];
    KInt alphaType = imageInfoData[1];
    KNativePointer colorSpacePtr = graphics_colorSpacePtrFromImageInfo(imageInfoData);
    auto imageInfo = SkImageInfo::Make(width, height,
                                     static_cast<SkColorType>(colorType),
                                     static_cast<SkAlphaType>(alphaType),
                                     sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr)));

  return graphics_ptr<SkBitmap>(bitmapPtr)->installPixels(imageInfo, graphics_ptr<SkData>(pixelsPtr)->writable_data(), static_cast<size_t>(rowBytes));
}
KOALA_INTEROP_4(Bitmap_InstallPixels, KBoolean, KNativePointer, KInt*, KNativePointer, KInt)

KBoolean impl_Bitmap_InstallPixmap(KNativePointer bitmapPtr, KNativePointer pixmapPtr) {
  return graphics_ptr<SkBitmap>(bitmapPtr)->installPixels(graphics_ref<SkPixmap>(pixmapPtr));
}
KOALA_INTEROP_DIRECT_2(Bitmap_InstallPixmap, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Bitmap_AllocN32Pixels(KNativePointer bitmapPtr, KInt width, KInt height, KBoolean isOpaque) {
    return graphics_ptr<SkBitmap>(bitmapPtr)->tryAllocN32Pixels(width, height, isOpaque);
}
KOALA_INTEROP_DIRECT_4(Bitmap_AllocN32Pixels, KBoolean, KNativePointer, KInt, KInt, KBoolean)

KBoolean impl_Bitmap_AllocPixels(KNativePointer bitmapPtr) {
    return graphics_ptr<SkBitmap>(bitmapPtr)->tryAllocPixels();
}
KOALA_INTEROP_DIRECT_1(Bitmap_AllocPixels, KBoolean, KNativePointer)

KNativePointer impl_Bitmap_GetPixels(KNativePointer bitmapPtr) {
    auto bitmap = graphics_ptr<SkBitmap>(bitmapPtr);
    auto pixels = bitmap->getPixels();
    if (pixels != nullptr) {
      auto data = SkData::MakeWithoutCopy(bitmap->getPixels(), bitmap->computeByteSize());
      return graphics_register_ptr(data.release());
    } else {
      return nullptr;
    }
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetPixels, KNativePointer, KNativePointer)

void impl_Bitmap_SetPixels(KNativePointer bitmapPtr, KNativePointer dataPtr) {
    graphics_ptr<SkBitmap>(bitmapPtr)->setPixels(dataPtr == nullptr ? nullptr : graphics_ptr<SkData>(dataPtr)->writable_data());
}
KOALA_INTEROP_DIRECT_V2(Bitmap_SetPixels, KNativePointer, KNativePointer)

KNativePointer impl_Bitmap_GetPixelRef(KNativePointer bitmapPtr) {
    auto* pixelRef = graphics_ptr<SkBitmap>(bitmapPtr)->pixelRef();
    if(pixelRef) {
      pixelRef->ref();
    }
    return graphics_register_ptr(pixelRef);
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetPixelRef, KNativePointer, KNativePointer)

void impl_Bitmap_GetPixelRefOrigin(KNativePointer bitmapPtr, KInt packed[2]) {
    auto origin = graphics_ptr<SkBitmap>(bitmapPtr)->pixelRefOrigin();
    graphics::packIPoint(origin, packed);
}
KOALA_INTEROP_V2(Bitmap_GetPixelRefOrigin, KNativePointer, KInt*)

void impl_Bitmap_SetPixelRef(KNativePointer bitmapPtr, KNativePointer pixelRefPtr, KInt dx, KInt dy) {
    graphics_ptr<SkBitmap>(bitmapPtr)->setPixelRef(sk_ref_sp<SkPixelRef>(graphics_ptr<SkPixelRef>(pixelRefPtr)), dx, dy);
}
KOALA_INTEROP_DIRECT_V4(Bitmap_SetPixelRef, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Bitmap_GetIsReadyToDraw(KNativePointer bitmapPtr) {
    return graphics_ptr<SkBitmap>(bitmapPtr)->readyToDraw();
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetIsReadyToDraw, KBoolean, KNativePointer)

KInt impl_Bitmap_GetGenerationId(KNativePointer bitmapPtr) {
    return static_cast<KInt>(graphics_ptr<SkBitmap>(bitmapPtr)->getGenerationID());
}
KOALA_INTEROP_DIRECT_1(Bitmap_GetGenerationId, KInt, KNativePointer)

KNativePointer impl_Bitmap_NotifyPixelsChanged(KNativePointer bitmapPtr) {
    graphics_ptr<SkBitmap>(bitmapPtr)->notifyPixelsChanged();
    return bitmapPtr;
}
KOALA_INTEROP_DIRECT_1(Bitmap_NotifyPixelsChanged, KNativePointer, KNativePointer)

KNativePointer impl_Bitmap_EraseColor(KNativePointer bitmapPtr, KInt color) {
    graphics_ptr<SkBitmap>(bitmapPtr)->eraseColor(static_cast<SkColor>(color));
    return bitmapPtr;
}
KOALA_INTEROP_DIRECT_2(Bitmap_EraseColor, KNativePointer, KNativePointer, KInt)

void impl_Bitmap_Erase(KNativePointer bitmapPtr, KInt color, KInt rectInts[4]) {
    auto rect = graphics::IRect::make(rectInts);
    graphics_ptr<SkBitmap>(bitmapPtr)->erase(static_cast<SkColor>(color), rect);
}
KOALA_INTEROP_V3(Bitmap_Erase, KNativePointer, KInt, KInt*)

KInt impl_Bitmap_GetColor(KNativePointer bitmapPtr, KInt x, KInt y) {
    return graphics_ptr<SkBitmap>(bitmapPtr)->getColor(x, y);
}
KOALA_INTEROP_DIRECT_3(Bitmap_GetColor, KInt, KNativePointer, KInt, KInt)

KFloat impl_Bitmap_GetAlphaf(KNativePointer bitmapPtr, KInt x, KInt y) {
    return graphics_ptr<SkBitmap>(bitmapPtr)->getAlphaf(x, y);
}
KOALA_INTEROP_DIRECT_3(Bitmap_GetAlphaf, KFloat, KNativePointer, KInt, KInt)

KBoolean impl_Bitmap_ExtractSubset(KNativePointer bitmapPtr, KNativePointer dstPtr, KInt rectInts[4]) {
    auto rect = graphics::IRect::make(rectInts);
    return graphics_ptr<SkBitmap>(bitmapPtr)->extractSubset(graphics_ptr<SkBitmap>(dstPtr), rect);
}
KOALA_INTEROP_3(Bitmap_ExtractSubset, KBoolean, KNativePointer, KNativePointer, KInt*)

KBoolean impl_Bitmap_ReadPixelsToData(KNativePointer bitmapPtr, KInt imageInfoData[6], KInt rowBytes,
                                                KInt srcX, KInt srcY, KNativePointer resultPtr) {
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt colorType = imageInfoData[0];
    KInt alphaType = imageInfoData[1];
    KNativePointer colorSpacePtr = graphics_colorSpacePtrFromImageInfo(imageInfoData);
    auto imageInfo = SkImageInfo::Make(width,
                                              height,
                                              static_cast<SkColorType>(colorType),
                                              static_cast<SkAlphaType>(alphaType),
                                              sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr)));
    return graphics_ptr<SkBitmap>(bitmapPtr)->readPixels(imageInfo, graphics_ptr<SkData>(resultPtr)->writable_data(), rowBytes, srcX, srcY);
}
KOALA_INTEROP_6(Bitmap_ReadPixelsToData, KBoolean, KNativePointer, KInt*, KInt, KInt, KInt, KNativePointer)

KBoolean impl_Bitmap_ReadPixels(KNativePointer bitmapPtr, KNativePointer pixmapPtr, KInt srcX, KInt srcY) {
    return graphics_ptr<SkBitmap>(bitmapPtr)->readPixels(graphics_ref<SkPixmap>(pixmapPtr), srcX, srcY);
}
KOALA_INTEROP_DIRECT_4(Bitmap_ReadPixels, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Bitmap_WritePixels(KNativePointer bitmapPtr, KNativePointer pixmapPtr, KInt dstX, KInt dstY) {
    return graphics_ptr<SkBitmap>(bitmapPtr)->writePixels(graphics_ref<SkPixmap>(pixmapPtr), dstX, dstY);
}
KOALA_INTEROP_DIRECT_4(Bitmap_WritePixels, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Bitmap_ExtractAlpha(KNativePointer bitmapPtr, KNativePointer dstPtr, KNativePointer paintPtr, KInt result[2]) {
  SkIPoint offset;
  if (graphics_ptr<SkBitmap>(bitmapPtr)->extractAlpha(graphics_ptr<SkBitmap>(dstPtr), graphics_ptr<SkPaint>(paintPtr), &offset)) {
      result[0] = offset.fX;
      result[1] = offset.fY;
      return true;
  } else {
     return false;
  }
}
KOALA_INTEROP_4(Bitmap_ExtractAlpha, KBoolean, KNativePointer, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_Bitmap_PeekPixels(KNativePointer bitmapPtr) {
    auto* pixmap = new SkPixmap();
    if (graphics_ptr<SkBitmap>(bitmapPtr)->peekPixels(pixmap)) {
        return graphics_register_ptr(pixmap);
    } else {
        delete pixmap;
        return nullptr;
    }
}
KOALA_INTEROP_DIRECT_1(Bitmap_PeekPixels, KNativePointer, KNativePointer)

KNativePointer impl_Bitmap_MakeShader(KNativePointer bitmapPtr, KInt tmx, KInt tmy,
                                               KFloat* samplingModePtr, KFloat* localMatrixArr) {
    auto localMatrix = graphicsMatrix(localMatrixArr);
    auto shader = graphics_ptr<SkBitmap>(bitmapPtr)->makeShader(
        static_cast<SkTileMode>(tmx),
        static_cast<SkTileMode>(tmy),
        graphics::SamplingMode::unpackFromFloatArray(samplingModePtr),
        localMatrix.get()
    );
    return graphics_register_ptr(shader.release());
}
KOALA_INTEROP_5(Bitmap_MakeShader, KNativePointer, KNativePointer, KInt, KInt, KFloat*, KFloat*)

KNativePointer impl_Bitmap_MakeImage(KNativePointer bitmapPtr) {
    auto image = graphics_ptr<SkBitmap>(bitmapPtr)->asImage();
    return graphics_register_ptr(image.release());
}
KOALA_INTEROP_DIRECT_1(Bitmap_MakeImage, KNativePointer, KNativePointer)
