/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

#include "include/gpu/ganesh/GrDirectContext.h"
#include "SkImageInfo.h"
#include "SkSurface.h"

#include "graphics-interop.h"
#include "ganesh/SkSurfaceGanesh.h"

#ifdef SK_METAL
#include "include/gpu/ganesh/mtl/GrMtlTypes.h"
#include "include/gpu/ganesh/mtl/SkSurfaceMetal.h"
#endif

#include "RefCnt.h"

KNativePointer impl_Surface_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(Surface_GetFinalizer, KNativePointer)

KNativePointer impl_Surface_MakeRasterDirect(KInt imageInfoData[6], KNativePointer pixelsPtr, KInt rowBytes, KInt surfacePropsInts[2])
{
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt colorType = imageInfoData[0];
    KInt alphaType = imageInfoData[1];
    KNativePointer colorSpacePtr = graphics_colorSpacePtrFromImageInfo(imageInfoData);
    auto imageInfo = SkImageInfo::Make(width, height,
                                       static_cast<SkColorType>(colorType),
                                       static_cast<SkAlphaType>(alphaType),
                                       sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr)));
    auto surfaceProps = graphics::SurfaceProps::toSkSurfaceProps(surfacePropsInts);
    auto pixels = graphics_ptr<SkData>(pixelsPtr);

    auto instance = SkSurfaces::WrapPixels(imageInfo, pixels->writable_data(), static_cast<size_t>(rowBytes), surfaceProps.get());
    return graphics_register_existing_refptr(instance.release());
}
KOALA_INTEROP_4(Surface_MakeRasterDirect, KNativePointer, KInt*, KNativePointer, KInt, KInt*)

KNativePointer impl_Surface_MakeRasterDirectWithPixmap(KNativePointer pixmapPtr, KInt surfacePropsInts[2])
{
    auto surfaceProps = graphics::SurfaceProps::toSkSurfaceProps(surfacePropsInts);
    auto instance = SkSurfaces::WrapPixels(graphics_ref<SkPixmap>(pixmapPtr), surfaceProps.get());
    return graphics_register_existing_refptr(instance.release());
}
KOALA_INTEROP_2(Surface_MakeRasterDirectWithPixmap, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_Surface_MakeRaster(KInt imageInfoData[6], KInt rowBytes, KInt surfacePropsInts[2])
{
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt colorType = imageInfoData[0];
    KInt alphaType = imageInfoData[1];
    KNativePointer colorSpacePtr = graphics_colorSpacePtrFromImageInfo(imageInfoData);
    auto imageInfo = SkImageInfo::Make(width, height,
                                       static_cast<SkColorType>(colorType),
                                       static_cast<SkAlphaType>(alphaType),
                                       sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr)));
    if (surfacePropsInts) {
        auto surfaceProps = graphics::SurfaceProps::toSkSurfaceProps(surfacePropsInts);
        auto instance = SkSurfaces::Raster(imageInfo, rowBytes, surfaceProps.get());
        return graphics_register_existing_refptr(instance.release());
    } else {
        auto instance = SkSurfaces::Raster(imageInfo, rowBytes, nullptr);
        return graphics_register_existing_refptr(instance.release());
    }
}
KOALA_INTEROP_3(Surface_MakeRaster, KNativePointer, KInt*, KInt, KInt*)

KNativePointer impl_Surface_MakeRasterN32Premul(KInt width, KInt height)
{
    auto imageInfo = SkImageInfo::MakeN32Premul(width, height);
    return graphics_register_refptr(SkSurfaces::Raster(imageInfo, nullptr).release());
}
KOALA_INTEROP_DIRECT_2(Surface_MakeRasterN32Premul, KNativePointer, KInt, KInt)

KNativePointer impl_Surface_MakeFromBackendRenderTarget(KNativePointer contextPtr, KNativePointer pBackendRenderTarget,
                                                                  KInt surfaceOrigin, KInt colorType, KNativePointer colorSpacePtr, KInt surfacePropsObj[2])
{
    auto context = graphics_ptr<GrDirectContext>(contextPtr);
    auto grSurfaceOrigin = static_cast<GrSurfaceOrigin>(surfaceOrigin);
    auto skColorType = static_cast<SkColorType>(colorType);
    auto colorSpace = sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr));
    auto surfaceProps = graphics::SurfaceProps::toSkSurfaceProps(surfacePropsObj);

    auto surface = SkSurfaces::WrapBackendRenderTarget(
        static_cast<GrRecordingContext*>(context),
        graphics_ref<GrBackendRenderTarget>(pBackendRenderTarget),
        grSurfaceOrigin,
        skColorType,
        colorSpace,
        surfaceProps.get(),
        /* RenderTargetReleaseProc */ nullptr,
        /* ReleaseContext */ nullptr
    );
    return graphics_register_existing_refptr(surface.release());
}
KOALA_INTEROP_6(Surface_MakeFromBackendRenderTarget, KNativePointer, KNativePointer, KNativePointer, KInt, KInt, KNativePointer, KInt*)

KNativePointer impl_Surface_MakeFromMTKView(KNativePointer contextPtr, KNativePointer mtkViewPtr, KInt surfaceOrigin,
                                                      KInt sampleCount, KInt colorType, KNativePointer colorSpacePtr, KInt surfacePropsObj[2])
{
#ifdef SK_METAL
    auto context = graphics_ptr<GrDirectContext>(contextPtr);
    auto mtkView = graphics_ptr<GrMTLHandle>(mtkViewPtr);
    auto grSurfaceOrigin = static_cast<GrSurfaceOrigin>(surfaceOrigin);
    auto skColorType = static_cast<SkColorType>(colorType);
    auto colorSpace = sk_ref_sp<SkColorSpace>(reinterpret_cast<SkColorSpace*>(colorSpacePtr));
    auto surfaceProps = graphics::SurfaceProps::toSkSurfaceProps(surfacePropsObj);

    auto surface = SkSurfaces::WrapMTKView(
        static_cast<GrRecordingContext*>(context),
        mtkView,
        grSurfaceOrigin,
        sampleCount,
        skColorType,
        colorSpace,
        surfaceProps.get());
    return graphics_register_existing_refptr(surface.release());
#else // SK_METAL
    return static_cast<KNativePointer>(nullptr);
#endif // SK_METAL
}
KOALA_INTEROP_7(Surface_MakeFromMTKView, KNativePointer, KNativePointer, KNativePointer, KInt, KInt, KInt, KNativePointer, KInt*)

KNativePointer impl_Surface_MakeRenderTarget(KNativePointer contextPtr, KBoolean budgeted,
                                                       KInt imageInfoData[6],
                                                       KInt sampleCount, KInt surfaceOrigin, KInt surfacePropsObj[2], KBoolean shouldCreateWithMips)
{
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt colorType = imageInfoData[0];
    KInt alphaType = imageInfoData[1];
    KNativePointer colorSpacePtr = graphics_colorSpacePtrFromImageInfo(imageInfoData);
    auto context = graphics_ptr<GrDirectContext>(contextPtr);
    auto imageInfo = SkImageInfo::Make(width, height,
                                       static_cast<SkColorType>(colorType),
                                       static_cast<SkAlphaType>(alphaType),
                                       sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr)));
    auto surfaceProps = graphics::SurfaceProps::toSkSurfaceProps(surfacePropsObj);

    auto instance = SkSurfaces::RenderTarget(
      context, budgeted ? skgpu::Budgeted::kYes : skgpu::Budgeted::kNo,
      imageInfo,
      sampleCount, static_cast<GrSurfaceOrigin>(surfaceOrigin),
      surfaceProps.get(),
      shouldCreateWithMips);
    return graphics_register_existing_refptr(instance.release());
}
KOALA_INTEROP_7(Surface_MakeRenderTarget, KNativePointer, KNativePointer, KBoolean, KInt*, KInt, KInt, KInt*, KBoolean)

KNativePointer impl_Surface_MakeNull(KInt width, KInt height) {
  return graphics_register_existing_refptr(SkSurfaces::Null(width, height).release());
}
KOALA_INTEROP_DIRECT_2(Surface_MakeNull, KNativePointer, KInt, KInt)

KNativePointer impl_Surface_GetCanvas(KNativePointer surfacePtr) {
    return graphics_register_ptr(graphics_ptr<SkSurface>(surfacePtr)->getCanvas());
}
KOALA_INTEROP_DIRECT_1(Surface_GetCanvas, KNativePointer, KNativePointer)

KInt impl_Surface_GetWidth(KNativePointer surfacePtr) {
    return graphics_ptr<SkSurface>(surfacePtr)->width();
}
KOALA_INTEROP_DIRECT_1(Surface_GetWidth, KInt, KNativePointer)

KInt impl_Surface_GetHeight(KNativePointer surfacePtr) {
    return graphics_ptr<SkSurface>(surfacePtr)->height();
}
KOALA_INTEROP_DIRECT_1(Surface_GetHeight, KInt, KNativePointer)

KNativePointer impl_Surface_MakeImageSnapshot(KNativePointer surfacePtr) {
    return graphics_register_refptr(graphics_ptr<SkSurface>(surfacePtr)->makeImageSnapshot().release());
}
KOALA_INTEROP_DIRECT_1(Surface_MakeImageSnapshot, KNativePointer, KNativePointer)

KNativePointer impl_Surface_MakeImageSnapshotR(KNativePointer surfacePtr, KInt rectInts[4]) {
    auto rect = graphics::IRect::make(rectInts);
    return graphics_register_refptr(graphics_ptr<SkSurface>(surfacePtr)->makeImageSnapshot(rect).release());
}
KOALA_INTEROP_2(Surface_MakeImageSnapshotR, KNativePointer, KNativePointer, KInt*)

KInt impl_Surface_GenerationId(KNativePointer surfacePtr) {
    return graphics_ptr<SkSurface>(surfacePtr)->generationID();
}
KOALA_INTEROP_DIRECT_1(Surface_GenerationId, KInt, KNativePointer)

KBoolean impl_Surface_ReadPixelsToPixmap(KNativePointer surfacePtr, KNativePointer pixmapPtr, KInt srcX, KInt srcY) {
    return graphics_ptr<SkSurface>(surfacePtr)->readPixels(graphics_ref<SkPixmap>(pixmapPtr), srcX, srcY);
}
KOALA_INTEROP_DIRECT_4(Surface_ReadPixelsToPixmap, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Surface_ReadPixels(KNativePointer surfacePtr, KNativePointer bitmapPtr, KInt srcX, KInt srcY) {
    return graphics_ptr<SkSurface>(surfacePtr)->readPixels(graphics_ref<SkBitmap>(bitmapPtr), srcX, srcY);
}
KOALA_INTEROP_DIRECT_4(Surface_ReadPixels, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

void impl_Surface_WritePixelsFromPixmap(KNativePointer surfacePtr, KNativePointer pixmapPtr, KInt x, KInt y) {
    graphics_ptr<SkSurface>(surfacePtr)->writePixels(graphics_ref<SkPixmap>(pixmapPtr), x, y);
}
KOALA_INTEROP_DIRECT_V4(Surface_WritePixelsFromPixmap, KNativePointer, KNativePointer, KInt, KInt)

void impl_Surface_WritePixels(KNativePointer surfacePtr, KNativePointer bitmapPtr, KInt x, KInt y) {
    graphics_ptr<SkSurface>(surfacePtr)->writePixels(graphics_ref<SkBitmap>(bitmapPtr), x, y);
}
KOALA_INTEROP_DIRECT_V4(Surface_WritePixels, KNativePointer, KNativePointer, KInt, KInt)

void impl_Surface_FlushAndSubmit(KNativePointer surfacePtr, KBoolean syncCpu) {
    if (auto directContext = GrAsDirectContext(graphics_ptr<SkSurface>(surfacePtr)->recordingContext())) {
        directContext->flushAndSubmit(graphics_ptr<SkSurface>(surfacePtr), syncCpu ? GrSyncCpu::kYes : GrSyncCpu::kNo);
    }
}
KOALA_INTEROP_DIRECT_V2(Surface_FlushAndSubmit, KNativePointer, KBoolean)

void impl_Surface_Flush(KNativePointer surfacePtr) {
    if (auto directContext = GrAsDirectContext(graphics_ptr<SkSurface>(surfacePtr)->recordingContext())) {
        directContext->flush();
    }
}
KOALA_INTEROP_DIRECT_V1(Surface_Flush, KNativePointer)

KBoolean impl_Surface_GetUnique(KNativePointer surfacePtr) {
    return graphics_ptr<SkSurface>(surfacePtr)->unique();
}
KOALA_INTEROP_DIRECT_1(Surface_GetUnique, KBoolean, KNativePointer)

void impl_Surface_GetImageInfo(KNativePointer surfacePtr, KInt imageInfoResult[6]) {
  auto imageInfo = graphics_ptr<SkSurface>(surfacePtr)->imageInfo();
  graphics::ImageInfo::writeImageInfoForInterop(imageInfo, imageInfoResult);
}
KOALA_INTEROP_V2(Surface_GetImageInfo, KNativePointer, KInt*)

KNativePointer impl_Surface_MakeSurface(KNativePointer surfacePtr, KInt width, KInt height) {
    auto newSurface = graphics_ptr<SkSurface>(surfacePtr)->makeSurface(width, height);
    return graphics_register_existing_refptr(newSurface.release());
}
KOALA_INTEROP_DIRECT_3(Surface_MakeSurface, KNativePointer, KNativePointer, KInt, KInt)

KNativePointer impl_Surface_MakeSurfaceI(KNativePointer surfacePtr, KInt imageInfoData[6]) {
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];
    KInt alphaType = imageInfoData[1];
    auto src = graphics_ptr<SkSurface>(surfacePtr);
    auto imageInfo = src->imageInfo().makeWH(width, height).makeAlphaType(static_cast<SkAlphaType>(alphaType));
    auto newSurface = src->makeSurface(imageInfo);
    return graphics_register_existing_refptr(newSurface.release());
}
KOALA_INTEROP_2(Surface_MakeSurfaceI, KNativePointer, KNativePointer, KInt*)

void impl_Surface_Draw(KNativePointer surfacePtr, KNativePointer canvasPtr, KFloat x, KFloat y, KNativePointer paintPtr) {
    graphics_ptr<SkSurface>(surfacePtr)->draw(graphics_ptr<SkCanvas>(canvasPtr), x, y, graphics_ptr<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V5(Surface_Draw, KNativePointer, KNativePointer, KFloat, KFloat, KNativePointer)

KNativePointer impl_Surface_PeekPixels(KNativePointer surfacePtr) {
    auto pixmap = new SkPixmap();
    if (graphics_ptr<SkSurface>(surfacePtr)->peekPixels(pixmap)) {
        return graphics_register_ptr(pixmap);
    } else {
        delete pixmap;
        return nullptr;
    }
}
KOALA_INTEROP_DIRECT_1(Surface_PeekPixels, KNativePointer, KNativePointer)

void impl_Surface_NotifyContentWillChange(KNativePointer surfacePtr, KInt mode) {
    graphics_ptr<SkSurface>(surfacePtr)->notifyContentWillChange(static_cast<SkSurface::ContentChangeMode>(mode));
}
KOALA_INTEROP_DIRECT_V2(Surface_NotifyContentWillChange, KNativePointer, KInt)

KNativePointer impl_Surface_GetRecordingContext(KNativePointer surfacePtr) {
    return graphics_register_refptr(graphics_ptr<SkSurface>(surfacePtr)->recordingContext());
}
KOALA_INTEROP_DIRECT_1(Surface_GetRecordingContext, KNativePointer, KNativePointer)
