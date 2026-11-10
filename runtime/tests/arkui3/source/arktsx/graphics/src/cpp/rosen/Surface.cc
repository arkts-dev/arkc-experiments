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

// Rosen OH_Drawing_Surface NDK API:
//   OH_Drawing_SurfaceCreateFromGpuContext(gpuContext, flag, imageInfo) — GPU surface
//   OH_Drawing_SurfaceCreateOnScreen(gpuContext, imageInfo, window)    — on-screen surface (API 16+)
//   OH_Drawing_SurfaceGetCanvas(surface)
//   OH_Drawing_SurfaceFlush(surface)                                   — API 16+
//   OH_Drawing_SurfaceDestroy(surface)
//
// OH_Drawing_Image_Info = { width, height, colorType, alphaType }
//
// NOTE: There is no OH_Drawing_SurfaceCreate(width, height, colorFormat, alphaFormat).
// Functions that need a CPU raster surface without a GPU context return nullptr.

// Wrapper to track surface dimensions alongside the surface pointer,
// since Rosen doesn't expose width/height queries on OH_Drawing_Surface.
struct RosenSurfaceWrapper {
    OH_Drawing_Surface* surface;
    int width;
    int height;

    RosenSurfaceWrapper(OH_Drawing_Surface* s, int w, int h)
        : surface(s), width(w), height(h) {}
};

static inline RosenSurfaceWrapper* toSurfaceWrapper(KNativePointer ptr) {
    return reinterpret_cast<RosenSurfaceWrapper*>(ptr);
}

static void deleteSurfaceWrapper(RosenSurfaceWrapper* wrapper) {
    graphics_unregister_ptr(wrapper);
    if (wrapper->surface) {
        OH_Drawing_SurfaceDestroy(wrapper->surface);
    }
    delete wrapper;
}

// Surface finalizer: use the generic Rosen object finalizer from RefCnt.cc.
// impl_RefCnt_getFinalizer() is declared in RefCnt.h.
KNativePointer impl_Surface_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(Surface_GetFinalizer, KNativePointer)

KNativePointer impl_Surface_MakeRasterDirect(KInt imageInfoData[6], KNativePointer pixelsPtr, KInt rowBytes, KInt surfacePropsInts[2])
{
    // Rosen does not support creating a surface directly from a pixel buffer.
    return nullptr;
}
KOALA_INTEROP_4(Surface_MakeRasterDirect, KNativePointer, KInt*, KNativePointer, KInt, KInt*)

KNativePointer impl_Surface_MakeRasterDirectWithPixmap(KNativePointer pixmapPtr, KInt surfacePropsInts[2])
{
    // Rosen does not support creating a surface from a pixmap directly.
    return nullptr;
}
KOALA_INTEROP_2(Surface_MakeRasterDirectWithPixmap, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_Surface_MakeRaster(KInt imageInfoData[6], KInt rowBytes, KInt surfacePropsInts[2])
{
    // There is no OH_Drawing_SurfaceCreate() for CPU raster surfaces.
    // Without a GPU context, we cannot create a surface.
    return nullptr;
}
KOALA_INTEROP_3(Surface_MakeRaster, KNativePointer, KInt*, KInt, KInt*)

KNativePointer impl_Surface_MakeRasterN32Premul(KInt width, KInt height)
{
    // There is no OH_Drawing_SurfaceCreate() for CPU raster surfaces.
    // Without a GPU context, we cannot create a surface.
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(Surface_MakeRasterN32Premul, KNativePointer, KInt, KInt)

KNativePointer impl_Surface_MakeFromBackendRenderTarget(KNativePointer contextPtr, KNativePointer pBackendRenderTarget,
                                                                  KInt surfaceOrigin, KInt colorType, KNativePointer colorSpacePtr, KInt surfacePropsObj[2])
{
    // Rosen does not support creating a surface from a backend render target directly.
    return nullptr;
}
KOALA_INTEROP_6(Surface_MakeFromBackendRenderTarget, KNativePointer, KNativePointer, KNativePointer, KInt, KInt, KNativePointer, KInt*)

KNativePointer impl_Surface_MakeFromMTKView(KNativePointer contextPtr, KNativePointer mtkViewPtr, KInt surfaceOrigin,
                                                      KInt sampleCount, KInt colorType, KNativePointer colorSpacePtr, KInt surfacePropsObj[2])
{
    // Metal is not supported in Rosen backend.
    return static_cast<KNativePointer>(nullptr);
}
KOALA_INTEROP_7(Surface_MakeFromMTKView, KNativePointer, KNativePointer, KNativePointer, KInt, KInt, KInt, KNativePointer, KInt*)

KNativePointer impl_Surface_MakeRenderTarget(KNativePointer contextPtr, KBoolean budgeted,
                                                       KInt imageInfoData[6],
                                                       KInt sampleCount, KInt surfaceOrigin, KInt surfacePropsObj[2], KBoolean shouldCreateWithMips)
{
    KInt width = imageInfoData[4];
    KInt height = imageInfoData[5];

    if (contextPtr != nullptr) {
        auto* gpuContext = graphics_ptr<OH_Drawing_GpuContext>(contextPtr);

        OH_Drawing_Image_Info imageInfo;
        imageInfo.width = width;
        imageInfo.height = height;
        imageInfo.colorType = OH_Drawing_ColorFormat::COLOR_FORMAT_RGBA_8888;
        imageInfo.alphaType = OH_Drawing_AlphaFormat::ALPHA_FORMAT_PREMUL;

        OH_Drawing_Surface* surface = OH_Drawing_SurfaceCreateFromGpuContext(
            gpuContext, budgeted, imageInfo);
        if (surface) {
            auto* wrapper = new RosenSurfaceWrapper(surface, width, height);
            return graphics_register_ptr(wrapper);
        }
    }

    // Fallback: no GPU context available and no CPU raster creation API exists.
    return nullptr;
}
KOALA_INTEROP_7(Surface_MakeRenderTarget, KNativePointer, KNativePointer, KBoolean, KInt*, KInt, KInt, KInt*, KBoolean)

KNativePointer impl_Surface_MakeNull(KInt width, KInt height) {
    // There is no OH_Drawing_SurfaceCreate() for CPU surfaces.
    // Cannot create a null/placeholder surface without a GPU context.
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(Surface_MakeNull, KNativePointer, KInt, KInt)

KNativePointer impl_Surface_GetCanvas(KNativePointer surfacePtr) {
    auto* wrapper = toSurfaceWrapper(surfacePtr);
    if (!wrapper || !wrapper->surface) return nullptr;
    auto* canvas = OH_Drawing_SurfaceGetCanvas(wrapper->surface);
    return graphics_register_ptr(canvas);
}
KOALA_INTEROP_DIRECT_1(Surface_GetCanvas, KNativePointer, KNativePointer)

KInt impl_Surface_GetWidth(KNativePointer surfacePtr) {
    auto* wrapper = toSurfaceWrapper(surfacePtr);
    return wrapper ? wrapper->width : 0;
}
KOALA_INTEROP_DIRECT_1(Surface_GetWidth, KInt, KNativePointer)

KInt impl_Surface_GetHeight(KNativePointer surfacePtr) {
    auto* wrapper = toSurfaceWrapper(surfacePtr);
    return wrapper ? wrapper->height : 0;
}
KOALA_INTEROP_DIRECT_1(Surface_GetHeight, KInt, KNativePointer)

KNativePointer impl_Surface_MakeImageSnapshot(KNativePointer surfacePtr) {
    // Rosen does not have a direct makeImageSnapshot equivalent.
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Surface_MakeImageSnapshot, KNativePointer, KNativePointer)

KNativePointer impl_Surface_MakeImageSnapshotR(KNativePointer surfacePtr, KInt rectInts[4]) {
    // Rosen does not support sub-rect snapshots.
    return nullptr;
}
KOALA_INTEROP_2(Surface_MakeImageSnapshotR, KNativePointer, KNativePointer, KInt*)

KInt impl_Surface_GenerationId(KNativePointer surfacePtr) {
    // Rosen does not expose generation ID.
    return 0;
}
KOALA_INTEROP_DIRECT_1(Surface_GenerationId, KInt, KNativePointer)

KBoolean impl_Surface_ReadPixelsToPixmap(KNativePointer surfacePtr, KNativePointer pixmapPtr, KInt srcX, KInt srcY) {
    // Rosen does not support ReadPixelsToPixmap directly.
    return false;
}
KOALA_INTEROP_DIRECT_4(Surface_ReadPixelsToPixmap, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Surface_ReadPixels(KNativePointer surfacePtr, KNativePointer bitmapPtr, KInt srcX, KInt srcY) {
    // Rosen does not support ReadPixels from surface to bitmap directly.
    return false;
}
KOALA_INTEROP_DIRECT_4(Surface_ReadPixels, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

void impl_Surface_WritePixelsFromPixmap(KNativePointer surfacePtr, KNativePointer pixmapPtr, KInt x, KInt y) {
    // Rosen does not support WritePixelsFromPixmap directly.
}
KOALA_INTEROP_DIRECT_V4(Surface_WritePixelsFromPixmap, KNativePointer, KNativePointer, KInt, KInt)

void impl_Surface_WritePixels(KNativePointer surfacePtr, KNativePointer bitmapPtr, KInt x, KInt y) {
    // Rosen does not support WritePixels directly.
}
KOALA_INTEROP_DIRECT_V4(Surface_WritePixels, KNativePointer, KNativePointer, KInt, KInt)

void impl_Surface_FlushAndSubmit(KNativePointer surfacePtr, KBoolean syncCpu) {
    auto* wrapper = toSurfaceWrapper(surfacePtr);
    if (!wrapper || !wrapper->surface) return;
    OH_Drawing_SurfaceFlush(wrapper->surface);
}
KOALA_INTEROP_DIRECT_V2(Surface_FlushAndSubmit, KNativePointer, KBoolean)

void impl_Surface_Flush(KNativePointer surfacePtr) {
    auto* wrapper = toSurfaceWrapper(surfacePtr);
    if (!wrapper || !wrapper->surface) return;
    OH_Drawing_SurfaceFlush(wrapper->surface);
}
KOALA_INTEROP_DIRECT_V1(Surface_Flush, KNativePointer)

KBoolean impl_Surface_GetUnique(KNativePointer surfacePtr) {
    // Rosen does not expose reference count uniqueness.
    return true;
}
KOALA_INTEROP_DIRECT_1(Surface_GetUnique, KBoolean, KNativePointer)

void impl_Surface_GetImageInfo(KNativePointer surfacePtr, KInt imageInfoResult[6]) {
    auto* wrapper = toSurfaceWrapper(surfacePtr);
    // ImageInfo: [colorType, alphaType, colorSpacePtr_low, colorSpacePtr_high, width, height]
    // colorType = 4 (RGBA_8888), alphaType = 2 (Premul)
    if (imageInfoResult) {
        imageInfoResult[0] = 4; // colorType: RGBA_8888
        imageInfoResult[1] = 2; // alphaType: Premul
        imageInfoResult[2] = 0; // colorSpace ptr low
        imageInfoResult[3] = 0; // colorSpace ptr high
        imageInfoResult[4] = wrapper ? wrapper->width : 0;
        imageInfoResult[5] = wrapper ? wrapper->height : 0;
    }
}
KOALA_INTEROP_V2(Surface_GetImageInfo, KNativePointer, KInt*)

KNativePointer impl_Surface_MakeSurface(KNativePointer surfacePtr, KInt width, KInt height) {
    // There is no OH_Drawing_SurfaceCreate() for CPU surfaces.
    // Cannot create a new surface without a GPU context.
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(Surface_MakeSurface, KNativePointer, KNativePointer, KInt, KInt)

KNativePointer impl_Surface_MakeSurfaceI(KNativePointer surfacePtr, KInt imageInfoData[6]) {
    // There is no OH_Drawing_SurfaceCreate() for CPU surfaces.
    // Cannot create a new surface without a GPU context.
    return nullptr;
}
KOALA_INTEROP_2(Surface_MakeSurfaceI, KNativePointer, KNativePointer, KInt*)

void impl_Surface_Draw(KNativePointer surfacePtr, KNativePointer canvasPtr, KFloat x, KFloat y, KNativePointer paintPtr) {
    // Rosen does not have a direct Surface::Draw equivalent.
}
KOALA_INTEROP_DIRECT_V5(Surface_Draw, KNativePointer, KNativePointer, KFloat, KFloat, KNativePointer)

KNativePointer impl_Surface_PeekPixels(KNativePointer surfacePtr) {
    // Rosen does not support PeekPixels directly.
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Surface_PeekPixels, KNativePointer, KNativePointer)

void impl_Surface_NotifyContentWillChange(KNativePointer surfacePtr, KInt mode) {
    // Rosen does not have notifyContentWillChange.
}
KOALA_INTEROP_DIRECT_V2(Surface_NotifyContentWillChange, KNativePointer, KInt)

KNativePointer impl_Surface_GetRecordingContext(KNativePointer surfacePtr) {
    // Rosen does not expose recording context from surface.
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Surface_GetRecordingContext, KNativePointer, KNativePointer)
