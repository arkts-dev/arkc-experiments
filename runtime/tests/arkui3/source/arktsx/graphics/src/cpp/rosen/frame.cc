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

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <sys/mman.h>

#include "rosen-interop.h"
#include "interop-logging.h"

#include "arktsxcomponent.h"

// Implement the rosenMatrix helper declared in rosen-interop.h.
OH_Drawing_Matrix* rosenMatrix(KFloat* matrixArray) {
    auto* matrix = OH_Drawing_MatrixCreate();
    OH_Drawing_MatrixSetMatrix(matrix,
        matrixArray[0], matrixArray[1], matrixArray[2],
        matrixArray[3], matrixArray[4], matrixArray[5],
        matrixArray[6], matrixArray[7], matrixArray[8]);
    return matrix;
}

// Helper to convert KFloat[4] to a rect
OH_Drawing_Rect* rosenRect(KFloat left, KFloat top, KFloat right, KFloat bottom) {
    return OH_Drawing_RectCreate(left, top, right, bottom);
}

// RedrawerData constructor: creates the Rosen drawing pipeline context.
// Uses OH_Drawing_GpuContext and OH_Drawing_Surface for GPU-accelerated rendering.
RedrawerData::RedrawerData(KFloat scale, RedrawerPeerBase* peer, KNativePointer frame)
    : RedrawerDataBase{peer->getPhysicalWidth ? peer->getPhysicalWidth(peer->engine, frame) : 0,
                       peer->getPhysicalHeight ? peer->getPhysicalHeight(peer->engine, frame) : 0,
                       peer, frame, {}},
      gpuContext(nullptr), surface(nullptr), canvas(nullptr) {
    LOGE("RedrawerData(Rosen): constructor start, scale=%{public}f, peer=%{public}p, frame=%{public}p, w=%{public}d, h=%{public}d\n",
        scale, peer, frame, physicalWidth, physicalHeight);

    bool isHeadless = peer->isHeadless && peer->isHeadless(peer->engine);

    if (isHeadless) {
        // Headless mode: create a GPU context and surface with dummy image info.
        // Rosen NDK does not provide a raster-only surface creation API,
        // so we use the GPU path with a minimal context.
        gpuContext = OH_Drawing_GpuContextCreate();
        if (gpuContext) {
            OH_Drawing_Image_Info imageInfo;
            imageInfo.width = physicalWidth > 0 ? physicalWidth : 1;
            imageInfo.height = physicalHeight > 0 ? physicalHeight : 1;
            imageInfo.colorType = COLOR_FORMAT_RGBA_8888;
            imageInfo.alphaType = ALPHA_FORMAT_OPAQUE;
            surface = OH_Drawing_SurfaceCreateFromGpuContext(gpuContext, true, imageInfo);
            if (surface) {
                canvas = OH_Drawing_SurfaceGetCanvas(surface);
            }
        }
    } else {
        // GPU-accelerated mode: create GPU context and surface
        gpuContext = OH_Drawing_GpuContextCreate();
        if (gpuContext) {
            auto nativeWindow = reinterpret_cast<OHNativeWindow*>(peer->getWindow(peer->engine));
            OH_Drawing_Image_Info imageInfo;
            imageInfo.width = physicalWidth > 0 ? physicalWidth : 1;
            imageInfo.height = physicalHeight > 0 ? physicalHeight : 1;
            imageInfo.colorType = COLOR_FORMAT_RGBA_8888;
            imageInfo.alphaType = ALPHA_FORMAT_OPAQUE;
#ifdef USE_MMAP
            surface = OH_Drawing_SurfaceCreateFromGpuContext(gpuContext, false, imageInfo);
#else
            surface = OH_Drawing_SurfaceCreateOnScreen(gpuContext, imageInfo, nativeWindow);
#endif
            if (surface) {
                canvas = OH_Drawing_SurfaceGetCanvas(surface);
                // Clear the canvas
                OH_Drawing_CanvasClear(canvas, XComponent::engine.clearColor);
#ifdef USE_MMAP
                bitmap = OH_Drawing_BitmapCreate();
                OH_Drawing_BitmapFormat cFormat {COLOR_FORMAT_RGBA_8888, ALPHA_FORMAT_OPAQUE};
                OH_Drawing_BitmapBuild(bitmap, imageInfo.width, imageInfo.height, &cFormat);
#endif
            }
        }

        if (!surface) {
            LOGE("RedrawerData(Rosen): surface creation failed, no rendering available\n");
        }
    }

    // Build scale matrix
    KFloat matrixData[] = { scale, 0,     0,
                            0,     scale, 0,
                            0,     0,     1 };
    scaleMatrix.reset(rosenMatrix(matrixData));

    LOGE("RedrawerData(Rosen): constructor done, surface=%p, canvas=%p\n",
        surface, canvas);
}

RedrawerData::~RedrawerData() {
    abandon();
}

void RedrawerData::abandon() {
    lock();

    canvas = nullptr;

    if (surface) {
        OH_Drawing_SurfaceDestroy(surface);
        surface = nullptr;
    }

    if (gpuContext) {
        OH_Drawing_GpuContextDestroy(gpuContext);
        gpuContext = nullptr;
    }

    scaleMatrix.reset();

    unlock();
}

#ifdef DEBUG_DRAW
OH_Drawing_RecordCmd* debugDraw(OH_Drawing_Canvas* mainCanvas, int width, int height) {

    auto* utils = OH_Drawing_RecordCmdUtilsCreate();

    OH_Drawing_Canvas* canvas = nullptr;
    OH_Drawing_RecordCmdUtilsBeginRecording(utils, width, height, &canvas);
    OH_Drawing_CanvasClipRect(canvas, OH_Drawing_RectCreate(0, 0, width, height),
        OH_Drawing_CanvasClipOp::INTERSECT, false);

    // Clear the canvas
    OH_Drawing_CanvasClear(canvas, OH_Drawing_ColorSetArgb(0xFF, 0x00, 0x00, 0xFF));

    OH_Drawing_Path *cPath = nullptr;
    OH_Drawing_Brush *cBrush = nullptr;
    OH_Drawing_Pen *cPen = nullptr;

    int len = height / 4;
    float aX = width / 2;
    float aY = height / 4;
    float dX = aX - len * std::sin(18.0f);
    float dY = aY + len * std::cos(18.0f);
    float cX = aX + len * std::sin(18.0f);
    float cY = dY;
    float bX = aX + (len / 2.0);
    float bY = aY + std::sqrt((cX - dX) * (cX - dX) + (len / 2.0) * (len / 2.0));
    float eX = aX - (len / 2.0);
    float eY = bY;

    cPath = OH_Drawing_PathCreate();
    OH_Drawing_PathMoveTo(cPath, aX, aY);
    OH_Drawing_PathLineTo(cPath, bX, bY);
    OH_Drawing_PathLineTo(cPath, cX, cY);
    OH_Drawing_PathLineTo(cPath, dX, dY);
    OH_Drawing_PathLineTo(cPath, eX, eY);
    OH_Drawing_PathClose(cPath);

    constexpr float penWidth = 10.0f; // pen width 10
    cPen = OH_Drawing_PenCreate();
    OH_Drawing_PenSetAntiAlias(cPen, true);
    OH_Drawing_PenSetColor(cPen, OH_Drawing_ColorSetArgb(0xFF, 0xFF, 0x00, 0x00));
    OH_Drawing_PenSetWidth(cPen, penWidth);
    OH_Drawing_PenSetJoin(cPen, LINE_ROUND_JOIN);
    OH_Drawing_CanvasAttachPen(canvas, cPen);

    cBrush = OH_Drawing_BrushCreate();
    OH_Drawing_BrushSetColor(cBrush, OH_Drawing_ColorSetArgb(0xFF, 0x00, 0xFF, 0x00));

    OH_Drawing_CanvasAttachBrush(canvas, cBrush);
    OH_Drawing_CanvasDrawPath(canvas, cPath);

    // ###########################################################################################
    OH_Drawing_CanvasDetachPen(canvas);

    OH_Drawing_TypographyStyle *typoStyle = OH_Drawing_CreateTypographyStyle();
    OH_Drawing_SetTypographyTextDirection(typoStyle, TEXT_DIRECTION_LTR);
    OH_Drawing_SetTypographyTextAlign(typoStyle, TEXT_ALIGN_JUSTIFY);

    OH_Drawing_TextStyle *txtStyle = OH_Drawing_CreateTextStyle();
    OH_Drawing_SetTextStyleColor(txtStyle, OH_Drawing_ColorSetArgb(0xFF, 0xFF, 0xFF, 0xFF));
    double fontSize = width / 15;
    OH_Drawing_SetTextStyleFontSize(txtStyle, fontSize);
    OH_Drawing_SetTextStyleFontWeight(txtStyle, FONT_WEIGHT_400);
    OH_Drawing_SetTextStyleBaseLine(txtStyle, TEXT_BASELINE_ALPHABETIC);
    OH_Drawing_SetTextStyleFontHeight(txtStyle, 1);
    const char *fontFamilies[] = {"Roboto"};
    OH_Drawing_SetTextStyleFontFamilies(txtStyle, 1, fontFamilies);
    OH_Drawing_SetTextStyleFontStyle(txtStyle, FONT_STYLE_NORMAL);
    OH_Drawing_SetTextStyleLocale(txtStyle, "en");
    OH_Drawing_TypographyCreate *handler = OH_Drawing_CreateTypographyHandler(typoStyle, OH_Drawing_CreateFontCollection());
    OH_Drawing_TypographyHandlerPushTextStyle(handler, txtStyle);

    const char *text = "Hello World Drawing\n";
    OH_Drawing_TypographyHandlerAddText(handler, text);
    OH_Drawing_TypographyHandlerPopTextStyle(handler);
    OH_Drawing_Typography *typography = OH_Drawing_CreateTypography(handler);

    double maxWidth = width;
    OH_Drawing_TypographyLayout(typography, maxWidth);
    double position[2] = {width / 5.0, height / 2.0};
    OH_Drawing_TypographyPaint(typography, canvas, position[0], position[1]);


    OH_Drawing_RecordCmd* recordCmd = nullptr;
    OH_Drawing_RecordCmdUtilsFinishRecording(utils, &recordCmd);
    return recordCmd;
}
#endif

// Drawing pipeline: replay a recorded command onto the RedrawerData's canvas.
void performDrawOperationSync(RedrawerData* data, OH_Drawing_RecordCmd* recordCmd) {
    if (!data || !recordCmd) return;

    data->lock();

    if (data->gpuContext) {
        auto width = data->peer->getPhysicalWidth(data->peer->engine, nullptr);
        auto height = data->peer->getPhysicalHeight(data->peer->engine, nullptr);

#ifdef USE_MMAP
        int fenceFd = 0;
        NativeWindowBuffer *buffer = nullptr;
        auto nativeWindow = reinterpret_cast<OHNativeWindow*>(data->peer->getWindow(data->peer->engine));
        auto ret = OH_NativeWindow_NativeWindowRequestBuffer(nativeWindow, &buffer, &fenceFd);
        BufferHandle* bufferHandle = OH_NativeWindow_GetBufferHandleFromNative(buffer);
        uint32_t* mappedAddr = static_cast<uint32_t*>(
            mmap(bufferHandle->virAddr, bufferHandle->size, PROT_READ | PROT_WRITE, MAP_SHARED, bufferHandle->fd, 0));
#else
        if (data->surface  == nullptr && data->canvas == nullptr) {
            auto nativeWindow = reinterpret_cast<OHNativeWindow*>(data->peer->getWindow(data->peer->engine));
            OH_Drawing_Image_Info imageInfo;
            imageInfo.width = width;
            imageInfo.height = height;
            imageInfo.colorType = COLOR_FORMAT_RGBA_8888;
            imageInfo.alphaType = ALPHA_FORMAT_OPAQUE;
            data->surface = OH_Drawing_SurfaceCreateOnScreen(data->gpuContext, imageInfo, nativeWindow);
            data->canvas = OH_Drawing_SurfaceGetCanvas(data->surface);
        }
#endif

        if (data->canvas) {
            // Apply scale matrix if present
            if (data->scaleMatrix) {
                OH_Drawing_CanvasSetMatrix(data->canvas, data->scaleMatrix.get());
            }

            // Clear the canvas
            OH_Drawing_CanvasClear(data->canvas, XComponent::engine.clearColor);

            // Draw the recorded command
#ifdef DEBUG_DRAW
            recordCmd = debugDraw(data->canvas, width, height);
#endif

            OH_Drawing_CanvasDrawRecordCmd(data->canvas, recordCmd);
            if (data->surface) {
                OH_Drawing_ErrorCode ret = OH_Drawing_SurfaceFlush(data->surface);
                if (ret != OH_DRAWING_SUCCESS) {
                    LOGE("ROSEN_DRAWING: SurfaceFlush failed with code: %{public}d", ret);
                }
            }
#ifndef USE_MMAP
            data->canvas = nullptr;
            data->surface = nullptr;
            OH_Drawing_SurfaceDestroy(data->surface);
#endif
        }

#ifdef USE_MMAP
        OH_Drawing_CanvasReadPixelsToBitmap(data->canvas, data->bitmap, 0, 0);
        void *bitmapAddr = OH_Drawing_BitmapGetPixels(data->bitmap);
        auto *value = static_cast<uint32_t*>(bitmapAddr);
        if (value == nullptr) {
            goto lUnlock;
        }

        auto *pixel = static_cast<uint32_t*>(mappedAddr);
        if (pixel == nullptr) {
            goto lUnlock;
        }

        // Copy image from back buffer to surface memory
        auto strideWidth = static_cast<uint32_t>(bufferHandle->stride / 4);
        size_t rowSize = width * sizeof(uint32_t);
        for (uint32_t y = 0; y < height; y++) {
            memcpy(pixel, value, rowSize);
            pixel += strideWidth;
            value += width;
        }

        Region region {nullptr, 0};
        OH_NativeWindow_NativeWindowFlushBuffer(nativeWindow, buffer, fenceFd, region);

        munmap(mappedAddr, bufferHandle->size);
#endif
    }

#ifdef USE_MMAP
lUnlock:
#endif
    data->unlock();
}

// --- Frame management functions (KOALA_INTEROP entry points) ---
// These are the same as in the Skia platform-api.cc but operate on RedrawerData
// using Rosen types.

KNativePointer impl_Graphics_GetFrame(KNativePointer peerPtr, const KStringPtr& titlePtr, int width, int height, int flags, int placement, int x, int y) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    peer->title.assign(titlePtr.c_str());
    return peer->getFrame ? peer->getFrame(peer->engine, peer, width, height, flags, placement, x, y) : peer;
}
KOALA_INTEROP_8(Graphics_GetFrame, KNativePointer, KNativePointer, KStringPtr, KInt, KInt, KInt, KInt, KInt, KInt)

void impl_Graphics_setFrameTitle(KNativePointer peerPtr, KNativePointer frame, const KStringPtr& titlePtr) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->setFrameTitle) peer->setFrameTitle(peer->engine, frame, titlePtr.c_str());
}
KOALA_INTEROP_V3(Graphics_setFrameTitle, KNativePointer, KNativePointer, KStringPtr)

KInt impl_Graphics_getFrameX(KNativePointer peerPtr, KNativePointer frame) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    return peer->getFrameX ? peer->getFrameX(peer->engine, frame) : 0;
}
KOALA_INTEROP_2(Graphics_getFrameX, KInt, KNativePointer, KNativePointer)

KInt impl_Graphics_getFrameY(KNativePointer peerPtr, KNativePointer frame) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    return peer->getFrameY ? peer->getFrameY(peer->engine, frame) : 0;
}
KOALA_INTEROP_2(Graphics_getFrameY, KInt, KNativePointer, KNativePointer)

KInt impl_Graphics_getFrameWidth(KNativePointer peerPtr, KNativePointer frame) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    return peer->getFrameWidth ? peer->getFrameWidth(peer->engine, frame) : 0;
}
KOALA_INTEROP_2(Graphics_getFrameWidth, KInt, KNativePointer, KNativePointer)

KInt impl_Graphics_getFrameHeight(KNativePointer peerPtr, KNativePointer frame) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    return peer->getFrameHeight ? peer->getFrameHeight(peer->engine, frame) : 0;
}
KOALA_INTEROP_2(Graphics_getFrameHeight, KInt, KNativePointer, KNativePointer)

KFloat impl_Graphics_GetContentScale(KNativePointer peerPtr, KNativePointer frame) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    return peer->getContentScale ? peer->getContentScale(peer->engine, frame) : 1.0f;
}
KOALA_INTEROP_DIRECT_2(Graphics_GetContentScale, KFloat, KNativePointer, KNativePointer)

void impl_Graphics_requestHaptic(KNativePointer peerPtr, KInt p1, KInt p2) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->requestHaptic) peer->requestHaptic(peer->engine, p1, p2);
}
KOALA_INTEROP_V3(Graphics_requestHaptic, KNativePointer, KInt, KInt)

KInt impl_Graphics_getOrientation(KNativePointer peerPtr) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    return peer->getOrientation ? peer->getOrientation(peer->engine) : -1;
}
KOALA_INTEROP_1(Graphics_getOrientation, KInt, KNativePointer)

void impl_Graphics_SoftKeyboard(KNativePointer peerPtr, KBoolean show) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->softKeyboard) peer->softKeyboard(peer->engine, show);
}
KOALA_INTEROP_DIRECT_V2(Graphics_SoftKeyboard, KNativePointer, KBoolean)

void impl_Graphics_CommitInput(KNativePointer peerPtr) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->commitInput) peer->commitInput(peer->engine);
}
KOALA_INTEROP_DIRECT_V1(Graphics_CommitInput, KNativePointer)

void impl_Graphics_SendRequest(KNativePointer peerPtr, KNativePointer frame, KInt type, KInt data1, KInt data2) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->sendRequest) peer->sendRequest(peer->engine, frame, type, data1, data2);
}
KOALA_INTEROP_DIRECT_V5(Graphics_SendRequest, KNativePointer, KNativePointer, KInt, KInt, KInt)

void impl_Graphics_SetClearColor(KInt color) {
    XComponent::engine.clearColor = static_cast<uint32_t>(color);
}
KOALA_INTEROP_DIRECT_V1(Graphics_SetClearColor, KInt)

void impl_Graphics_SetCursor(KNativePointer peerPtr, KNativePointer frame, KInt cursor) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->setCursor) peer->setCursor(peer->engine, frame, static_cast<GraphicsCursor>(cursor));
}
KOALA_INTEROP_DIRECT_V3(Graphics_SetCursor, KNativePointer, KNativePointer, KInt)

void impl_Graphics_SetWindowIcon(KNativePointer, KNativePointer, KNativePointer, KInt, KInt) {}
KOALA_INTEROP_DIRECT_V5(Graphics_SetWindowIcon, KNativePointer, KNativePointer, KNativePointer, KInt, KInt)

void impl_Graphics_SetAppId(KNativePointer, const KStringPtr&) {}
KOALA_INTEROP_V2(Graphics_SetAppId, KNativePointer, KStringPtr)

void impl_Graphics_ExitApp(KNativePointer peerPtr, KInt code) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->exitApp) peer->exitApp(peer->engine, code);
}
KOALA_INTEROP_V2(Graphics_ExitApp, KNativePointer, KInt)

void impl_Graphics_CloseFrame(KNativePointer peerPtr, KNativePointer frame) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->closeFrame) peer->closeFrame(peer->engine, frame);
}
KOALA_INTEROP_DIRECT_V2(Graphics_CloseFrame, KNativePointer, KNativePointer)

void impl_Graphics_getGlobalPointer(KNativePointer peerPtr, KInt* pointer) {
    RedrawerPeerBase* peer = reinterpret_cast<RedrawerPeerBase*>(peerPtr);
    if (peer->getGlobalPointer) {
        peer->getGlobalPointer(peerPtr, pointer);
    }
}
KOALA_INTEROP_V2(Graphics_getGlobalPointer, KNativePointer, KInt*)

KStringPtr impl_Graphics_GetClipboardText(KNativePointer dataPtr) {
    auto data = graphics_ptr<RedrawerData>(dataPtr);
    if (!data || !data->peer || !data->peer->readFromClipboard) {
        // todo: return KStringPtr(""), not KStringPtr() — ANI convertTo crashes on null KStringPtr
        return KStringPtr("");
    }
    char* text = data->peer->readFromClipboard(data->peer->engine, data->frame);
    if (!text) {
        // todo: return KStringPtr(""), not KStringPtr() — ANI convertTo crashes on null KStringPtr
        return KStringPtr("");
    }
    KStringPtr result(text);
    return result;
}
KOALA_INTEROP_1(Graphics_GetClipboardText, KStringPtr, KNativePointer)

void impl_Graphics_SetClipboardText(KNativePointer dataPtr, const KStringPtr& text) {
    auto data = graphics_ptr<RedrawerData>(dataPtr);
    if (!data || !data->peer || !data->peer->writeToClipboard) {
        return;
    }
    data->peer->writeToClipboard(data->peer->engine, data->frame, text.c_str());
}
KOALA_INTEROP_V2(Graphics_SetClipboardText, KNativePointer, KStringPtr)

void impl_Graphics_SetClipboardData(KNativePointer dataPtr, KNativePointer bytesPtr, KInt length, const KStringPtr& mimeType) {
    auto data = graphics_ptr<RedrawerData>(dataPtr);
    if (!data || !data->peer || !data->peer->writeClipboardData) {
        return;
    }
    data->peer->writeClipboardData(data->peer->engine, data->frame, reinterpret_cast<const void*>(bytesPtr), length, mimeType.c_str());
}
KOALA_INTEROP_V4(Graphics_SetClipboardData, KNativePointer, KNativePointer, KInt, KStringPtr)

void impl_Graphics_Exit(KInt code) {
    exit(0);
}
KOALA_INTEROP_DIRECT_V1(Graphics_Exit, KInt)
