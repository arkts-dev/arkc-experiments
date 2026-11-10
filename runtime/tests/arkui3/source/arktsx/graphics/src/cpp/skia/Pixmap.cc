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

#include "SkPixmap.h"

#include "graphics-interop.h"

static void deletePixmap(SkPixmap *pixmap) {
    graphics_unregister_ptr(pixmap);
    delete pixmap;
}

KNativePointer impl_Pixmap_GetFinalizer() {
    return fnPtr<SkPixmap>(&deletePixmap);
}
KOALA_INTEROP_DIRECT_0(Pixmap_GetFinalizer, KNativePointer)

KNativePointer impl_Pixmap_MakeNull() {
    return graphics_register_ptr(new SkPixmap());
}
KOALA_INTEROP_DIRECT_0(Pixmap_MakeNull, KNativePointer)

KNativePointer impl_Pixmap_Make(KInt width, KInt height, KInt colorType,
                                          KInt alphaType, KNativePointer colorSpacePtr,
                                          KInteropBuffer dataPtr, KInt rowBytes) {
    auto ct = static_cast<SkColorType>(colorType);
    auto imageInfo = SkImageInfo::Make(width, height, ct,
                                       static_cast<SkAlphaType>(alphaType),
                                       sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr)));
    auto pm = new SkPixmap(imageInfo, dataPtr.data, rowBytes);
    return graphics_register_ptr(pm);
}
KOALA_INTEROP_7(Pixmap_Make, KNativePointer, KInt, KInt, KInt, KInt, KNativePointer, KInteropBuffer, KInt)

void impl_Pixmap_Reset(KNativePointer pixmapPtr) {
    graphics_ptr<SkPixmap>(pixmapPtr)->reset();
}
KOALA_INTEROP_DIRECT_V1(Pixmap_Reset, KNativePointer)

void impl_Pixmap_ResetWithInfo(KNativePointer pixmapPtr, KInt imageInfoInts[6], KInteropBuffer pixelsBuffer, KInt rowBytes) {
    auto imageInfo = graphics::ImageInfo::readImageInfoForInterop(imageInfoInts);
    graphics_ptr<SkPixmap>(pixmapPtr)->reset(imageInfo, reinterpret_cast<void*>(pixelsBuffer.data), rowBytes);
}
KOALA_INTEROP_V4(Pixmap_ResetWithInfo, KNativePointer, KInt*, KInteropBuffer, KInt)

void impl_Pixmap_SetColorSpace(KNativePointer pixmapPtr, KNativePointer colorSpacePtr) {
    graphics_ptr<SkPixmap>(pixmapPtr)->setColorSpace(sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr)));
}
KOALA_INTEROP_DIRECT_V2(Pixmap_SetColorSpace, KNativePointer, KNativePointer)

KBoolean impl_Pixmap_ExtractSubset(KNativePointer pixmapPtr, KNativePointer subsetPtr, KInt rectInts[4]) {
    SkPixmap* pixmap = graphics_ptr<SkPixmap>(pixmapPtr);
    SkPixmap* subset = graphics_ptr<SkPixmap>(subsetPtr);
    SkIRect rect = graphics::IRect::make(rectInts);
    return pixmap->extractSubset(subset, rect);
}
KOALA_INTEROP_3(Pixmap_ExtractSubset, KBoolean, KNativePointer, KNativePointer, KInt*)

void impl_Pixmap_GetInfo(KNativePointer pixmapPtr, KInt imageInfoResult[6]) {
    auto imageInfo = graphics_ptr<SkPixmap>(pixmapPtr)->info();
    graphics::ImageInfo::writeImageInfoForInterop(imageInfo, imageInfoResult);
}
KOALA_INTEROP_V2(Pixmap_GetInfo, KNativePointer, KInt*)

KInt impl_Pixmap_GetRowBytes(KNativePointer pixmapPtr) {
    return static_cast<KInt>(graphics_ptr<SkPixmap>(pixmapPtr)->rowBytes());
}
KOALA_INTEROP_DIRECT_1(Pixmap_GetRowBytes, KInt, KNativePointer)

KNativePointer impl_Pixmap_GetAddr(KNativePointer pixmapPtr) {
    return const_cast<void*>(graphics_ptr<SkPixmap>(pixmapPtr)->addr());
}
KOALA_INTEROP_DIRECT_1(Pixmap_GetAddr, KNativePointer, KNativePointer)

KInt impl_Pixmap_GetRowBytesAsPixels(KNativePointer pixmapPtr) {
    return static_cast<KInt>(graphics_ptr<SkPixmap>(pixmapPtr)->rowBytesAsPixels());
}
KOALA_INTEROP_DIRECT_1(Pixmap_GetRowBytesAsPixels, KInt, KNativePointer)

KInt impl_Pixmap_ComputeByteSize(KNativePointer pixmapPtr) {
    return static_cast<KInt>(graphics_ptr<SkPixmap>(pixmapPtr)->computeByteSize());
}
KOALA_INTEROP_DIRECT_1(Pixmap_ComputeByteSize, KInt, KNativePointer)

KBoolean impl_Pixmap_ComputeIsOpaque(KNativePointer pixmapPtr) {
    return graphics_ptr<SkPixmap>(pixmapPtr)->computeIsOpaque();
}
KOALA_INTEROP_DIRECT_1(Pixmap_ComputeIsOpaque, KBoolean, KNativePointer)

KInt impl_Pixmap_GetColor(KNativePointer pixmapPtr, KInt x, KInt y) {
    return static_cast<KInt>(graphics_ptr<SkPixmap>(pixmapPtr)->getColor(x, y));
}
KOALA_INTEROP_DIRECT_3(Pixmap_GetColor, KInt, KNativePointer, KInt, KInt)

KFloat impl_Pixmap_GetAlphaF(KNativePointer pixmapPtr, KInt x, KInt y) {
    return static_cast<KFloat>(graphics_ptr<SkPixmap>(pixmapPtr)->getAlphaf(x, y));
}
KOALA_INTEROP_DIRECT_3(Pixmap_GetAlphaF, KFloat, KNativePointer, KInt, KInt)

KNativePointer impl_Pixmap_GetAddrAt(KNativePointer pixmapPtr, KInt x, KInt y) {
    return const_cast<KNativePointer>(graphics_ptr<SkPixmap>(pixmapPtr)->addr(x, y));
}
KOALA_INTEROP_DIRECT_3(Pixmap_GetAddrAt, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Pixmap_ReadPixels(KNativePointer pixmapPtr, KInt imageInfoInts[6],
                                KInteropBuffer dstPixelsBuffer, KInt rowBytes) {
    auto pixmap = graphics_ptr<SkPixmap>(pixmapPtr);
    auto imageInfo = graphics::ImageInfo::readImageInfoForInterop(imageInfoInts);
    auto dstPixels = ptr<void>(dstPixelsBuffer.data);
    return pixmap->readPixels(imageInfo, dstPixels, rowBytes);
}
KOALA_INTEROP_4(Pixmap_ReadPixels, KBoolean, KNativePointer, KInt*, KInteropBuffer, KInt)

KBoolean impl_Pixmap_ReadPixelsFromPoint(KNativePointer pixmapPtr, KInt imageInfoInts[6],
                                         KInteropBuffer dstPixelsBuffer, KInt rowBytes, KInt srcX, KInt srcY) {
    auto pixmap = graphics_ptr<SkPixmap>(pixmapPtr);
    auto imageInfo = graphics::ImageInfo::readImageInfoForInterop(imageInfoInts);
    auto dstPixels = ptr<void>(dstPixelsBuffer.data);
    return pixmap->readPixels(imageInfo, dstPixels, rowBytes, srcX, srcY);
}
KOALA_INTEROP_6(Pixmap_ReadPixelsFromPoint, KBoolean, KNativePointer, KInt*, KInteropBuffer, KInt, KInt, KInt)

KBoolean impl_Pixmap_ReadPixelsToPixmap(KNativePointer pixmapPtr, KNativePointer dstPixmapPtr) {
    auto pixmap = graphics_ptr<SkPixmap>(pixmapPtr);
    auto dstPixmap = graphics_ref<SkPixmap>(dstPixmapPtr);
    return pixmap->readPixels(dstPixmap);
}
KOALA_INTEROP_DIRECT_2(Pixmap_ReadPixelsToPixmap, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Pixmap_ReadPixelsToPixmapFromPoint(KNativePointer pixmapPtr, KNativePointer dstPixmapPtr, KInt srcX, KInt srcY) {
    auto pixmap = graphics_ptr<SkPixmap>(pixmapPtr);
    auto dstPixmap = graphics_ref<SkPixmap>(dstPixmapPtr);
    return pixmap->readPixels(dstPixmap, srcX, srcY);
}
KOALA_INTEROP_DIRECT_4(Pixmap_ReadPixelsToPixmapFromPoint, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Pixmap_ScalePixels(KNativePointer pixmapPtr, KNativePointer dstPixmapPtr, KFloat samplingOptionsFloats[3]) {
    auto pixmap = graphics_ptr<SkPixmap>(pixmapPtr);
    auto dstPixmap = graphics_ref<SkPixmap>(dstPixmapPtr);
    auto samplingOptions = graphics::SamplingMode::unpackFromFloatArray(samplingOptionsFloats);
    return pixmap->scalePixels(dstPixmap, samplingOptions);
}
KOALA_INTEROP_3(Pixmap_ScalePixels, KBoolean, KNativePointer, KNativePointer, KFloat*)

KBoolean impl_Pixmap_Erase(KNativePointer pixmapPtr, KInt color) {
    auto pixmap = graphics_ptr<SkPixmap>(pixmapPtr);
    return pixmap->erase(static_cast<uint32_t>(color));
}
KOALA_INTEROP_DIRECT_2(Pixmap_Erase, KBoolean, KNativePointer, KInt)

KBoolean impl_Pixmap_EraseSubset(KNativePointer pixmapPtr, KInt color, KInt rectInts[4]) {
    auto pixmap = graphics_ptr<SkPixmap>(pixmapPtr);
    auto rect = graphics::IRect::make(rectInts);
    return pixmap->erase(color, rect);
}
KOALA_INTEROP_3(Pixmap_EraseSubset, KBoolean, KNativePointer, KInt, KInt*)
