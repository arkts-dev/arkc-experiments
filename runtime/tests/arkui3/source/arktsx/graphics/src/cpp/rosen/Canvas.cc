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
#include "interop-logging.h"

static inline OH_Drawing_Canvas* toCanvas(KNativePointer ptr) {
    return graphics_ptr<OH_Drawing_Canvas>(ptr);
}

// Helper: attach pen and/or brush from a RosenPaint to the canvas, depending on style.
// Returns what was attached so the caller can detach afterwards.
static int attachPaint(OH_Drawing_Canvas* canvas, RosenPaint* paint) {
    int attached = 0; // bit 0=brush, bit 1=pen
    if (paint->style == 0) {
        // fill only
        OH_Drawing_CanvasAttachBrush(canvas, paint->brush);
        attached = 1;
    } else if (paint->style == 1) {
        // stroke only
        OH_Drawing_CanvasAttachPen(canvas, paint->pen);
        attached = 2;
    } else {
        // stroke and fill
        OH_Drawing_CanvasAttachBrush(canvas, paint->brush);
        OH_Drawing_CanvasAttachPen(canvas, paint->pen);
        attached = 3;
    }
    return attached;
}

// Helper: detach pen and/or brush from canvas.
static void detachPaint(OH_Drawing_Canvas* canvas, int attached) {
    if (attached & 1) OH_Drawing_CanvasDetachBrush(canvas);
    if (attached & 2) OH_Drawing_CanvasDetachPen(canvas);
}

static void deleteCanvas(OH_Drawing_Canvas* canvas) {
    graphics_unregister_ptr(canvas);
    // Rosen canvas is typically owned by the surface; do not destroy here.
}

KNativePointer impl_CanvasBase_GetFinalizer() {
    return fnPtr<OH_Drawing_Canvas>(&deleteCanvas);
}
KOALA_INTEROP_DIRECT_0(CanvasBase_GetFinalizer, KNativePointer)

KNativePointer impl_CanvasBase_MakeFromBitmap(
  KNativePointer bitmapPtr, KInt surfacePropsInts[2]) {
    auto* bitmap = graphics_ptr<OH_Drawing_Bitmap>(bitmapPtr);
    auto* canvas = OH_Drawing_CanvasCreate();
    OH_Drawing_CanvasBind(canvas, bitmap);
    return graphics_register_ptr(canvas);
}
KOALA_INTEROP_2(CanvasBase_MakeFromBitmap, KNativePointer, KNativePointer, KInt*)

void impl_CanvasBase_DrawPoint(
  KNativePointer canvasPtr, KFloat x, KFloat y, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);
    // OH_Drawing_CanvasDrawPoint(canvas, {x, y}); // original - initializer list not accepted
    OH_Drawing_Point2D p = {x, y};
    OH_Drawing_CanvasDrawPoint(canvas, &p);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_DIRECT_V4(CanvasBase_DrawPoint, KNativePointer, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawPoints(KNativePointer canvasPtr, KInt mode, KFloat* coords, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);

    KInt count = static_cast<KInt>(coords[0]);
    coords = coords + 1;
    OH_Drawing_Point2D* points = new OH_Drawing_Point2D[count];
    for (int i = 0; i < count; i++) {
        points[i] = {coords[2 * i], coords[2 * i + 1]};
    }
    OH_Drawing_CanvasDrawPoints(canvas, static_cast<OH_Drawing_PointMode>(mode), count, points);
    delete[] points;

    detachPaint(canvas, attached);
}
KOALA_INTEROP_V4(CanvasBase_DrawPoints, KNativePointer, KInt, KFloat*, KNativePointer)

void impl_CanvasBase_DrawLine(KNativePointer canvasPtr, KFloat x0, KFloat y0, KFloat x1, KFloat y1, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);
    OH_Drawing_CanvasDrawLine(canvas, x0, y0, x1, y1);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_DIRECT_V6(CanvasBase_DrawLine, KNativePointer, KFloat, KFloat, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawArc(KNativePointer canvasPtr, KFloat left, KFloat top, KFloat right, KFloat bottom,
                                   KFloat startAngle, KFloat sweepAngle, KBoolean includeCenter, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);
    OH_Drawing_Rect* rect = OH_Drawing_RectCreate(left, top, right, bottom);
    OH_Drawing_CanvasDrawArc(canvas, rect, startAngle, sweepAngle);
    OH_Drawing_RectDestroy(rect);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_DIRECT_V9(CanvasBase_DrawArc, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KBoolean, KNativePointer)

void impl_CanvasBase_DrawRect(KNativePointer canvasPtr, KFloat left, KFloat top, KFloat right, KFloat bottom, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);
    OH_Drawing_Rect* rect = OH_Drawing_RectCreate(left, top, right, bottom);
    OH_Drawing_CanvasDrawRect(canvas, rect);
    OH_Drawing_RectDestroy(rect);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_DIRECT_V6(CanvasBase_DrawRect, KNativePointer, KFloat, KFloat, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawOval(KNativePointer canvasPtr, KFloat left, KFloat top, KFloat right, KFloat bottom, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);
    OH_Drawing_Rect* rect = OH_Drawing_RectCreate(left, top, right, bottom);
    OH_Drawing_CanvasDrawOval(canvas, rect);
    OH_Drawing_RectDestroy(rect);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_DIRECT_V6(CanvasBase_DrawOval, KNativePointer, KFloat, KFloat, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawCircle(KNativePointer canvasPtr, KFloat x, KFloat y, KFloat radius, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);
    OH_Drawing_Point* point = OH_Drawing_PointCreate(x, y);
    OH_Drawing_CanvasDrawCircle(canvas, point, radius);
    OH_Drawing_PointDestroy(point);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_DIRECT_V5(CanvasBase_DrawCircle, KNativePointer, KFloat, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawRRect(KNativePointer canvasPtr, KFloat rrect[12], KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);
    OH_Drawing_Rect* rect = OH_Drawing_RectCreate(rrect[0], rrect[1], rrect[2], rrect[3]);
    OH_Drawing_RoundRect* roundRect = OH_Drawing_RoundRectCreate(rect, rrect[4], rrect[5]);
    OH_Drawing_RoundRectSetCorner(roundRect, CORNER_POS_TOP_LEFT, {rrect[4], rrect[5]});
    OH_Drawing_RoundRectSetCorner(roundRect, CORNER_POS_TOP_RIGHT, {rrect[6], rrect[7]});
    OH_Drawing_RoundRectSetCorner(roundRect, CORNER_POS_BOTTOM_RIGHT, {rrect[8], rrect[9]});
    OH_Drawing_RoundRectSetCorner(roundRect, CORNER_POS_BOTTOM_LEFT, {rrect[10], rrect[11]});
    OH_Drawing_CanvasDrawRoundRect(canvas, roundRect);
    OH_Drawing_RoundRectDestroy(roundRect);
    OH_Drawing_RectDestroy(rect);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_V3(CanvasBase_DrawRRect, KNativePointer, KFloat*, KNativePointer)

void impl_CanvasBase_DrawDRRect(KNativePointer canvasPtr,
                                      KFloat orrect[12],
                                      KFloat irrect[12],
                                      KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);

    // Outer round rect
    OH_Drawing_Rect* outerRect = OH_Drawing_RectCreate(orrect[0], orrect[1], orrect[2], orrect[3]);
    OH_Drawing_RoundRect* outerRR = OH_Drawing_RoundRectCreate(outerRect, orrect[4], orrect[5]);
    OH_Drawing_RoundRectSetCorner(outerRR, CORNER_POS_TOP_LEFT, {orrect[4], orrect[5]});
    OH_Drawing_RoundRectSetCorner(outerRR, CORNER_POS_TOP_RIGHT, {orrect[6], orrect[7]});
    OH_Drawing_RoundRectSetCorner(outerRR, CORNER_POS_BOTTOM_RIGHT, {orrect[8], orrect[9]});
    OH_Drawing_RoundRectSetCorner(outerRR, CORNER_POS_BOTTOM_LEFT, {orrect[10], orrect[11]});

    // Inner round rect
    OH_Drawing_Rect* innerRect = OH_Drawing_RectCreate(irrect[0], irrect[1], irrect[2], irrect[3]);
    OH_Drawing_RoundRect* innerRR = OH_Drawing_RoundRectCreate(innerRect, irrect[4], irrect[5]);
    OH_Drawing_RoundRectSetCorner(innerRR, CORNER_POS_TOP_LEFT, {irrect[4], irrect[5]});
    OH_Drawing_RoundRectSetCorner(innerRR, CORNER_POS_TOP_RIGHT, {irrect[6], irrect[7]});
    OH_Drawing_RoundRectSetCorner(innerRR, CORNER_POS_BOTTOM_RIGHT, {irrect[8], irrect[9]});
    OH_Drawing_RoundRectSetCorner(innerRR, CORNER_POS_BOTTOM_LEFT, {irrect[10], irrect[11]});

    // Drawing
    OH_Drawing_CanvasDrawNestedRoundRect(canvas, outerRR, innerRR);

    OH_Drawing_RoundRectDestroy(innerRR);
    OH_Drawing_RectDestroy(innerRect);
    OH_Drawing_RoundRectDestroy(outerRR);
    OH_Drawing_RectDestroy(outerRect);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_V4(CanvasBase_DrawDRRect, KNativePointer, KFloat*, KFloat*, KNativePointer)

void impl_CanvasBase_DrawPath(KNativePointer canvasPtr, KNativePointer pathPtr, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);
    OH_Drawing_CanvasDrawPath(canvas, graphics_ptr<OH_Drawing_Path>(pathPtr));
    detachPaint(canvas, attached);
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_DrawPath, KNativePointer, KNativePointer, KNativePointer)

void impl_CanvasBase_DrawImageRect(KNativePointer canvasPtr, KNativePointer imagePtr,
                                         KFloat srect[4], KFloat drect[4],
                                         KFloat samplingModePtr[3], KNativePointer paintPtr, KBoolean strict) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = 0;
    if (paint) attached = attachPaint(canvas, paint);

    OH_Drawing_Rect* dst = OH_Drawing_RectCreate(drect[0], drect[1], drect[2], drect[3]);
    auto* image = graphics_ptr<ImagePtr>(imagePtr);
    OH_Drawing_SamplingOptions* sampling = OH_Drawing_SamplingOptionsCreate(
        OH_Drawing_FilterMode::FILTER_MODE_LINEAR,
        OH_Drawing_MipmapMode::MIPMAP_MODE_NONE);
    OH_Drawing_CanvasDrawImageRect(canvas, image->get(), dst, sampling);

    OH_Drawing_SamplingOptionsDestroy(sampling);
    OH_Drawing_RectDestroy(dst);
    if (paint) detachPaint(canvas, attached);
}
KOALA_INTEROP_V7(CanvasBase_DrawImageRect, KNativePointer, KNativePointer, KFloat*, KFloat*, KFloat*, KNativePointer, KBoolean)

void impl_CanvasBase_DrawImageNine(KNativePointer canvasPtr, KNativePointer imagePtr,
                                         KInt crBuf[4], KFloat dsBuf[4],
                                         KInt filterMode, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);

    OH_Drawing_Rect* dst = OH_Drawing_RectCreate(dsBuf[0], dsBuf[1], dsBuf[2], dsBuf[3]);
    auto* image = graphics_ptr<ImagePtr>(imagePtr);
    OH_Drawing_SamplingOptions* sampling = OH_Drawing_SamplingOptionsCreate(
        static_cast<OH_Drawing_FilterMode>(filterMode),
        OH_Drawing_MipmapMode::MIPMAP_MODE_NONE);
    OH_Drawing_CanvasDrawImageRect(canvas, image->get(), dst, sampling);

    OH_Drawing_SamplingOptionsDestroy(sampling);
    OH_Drawing_RectDestroy(dst);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_V6(CanvasBase_DrawImageNine, KNativePointer, KNativePointer, KInt*, KFloat*, KInt, KNativePointer)

void impl_CanvasBase_DrawRegion(KNativePointer canvasPtr, KNativePointer regionPtr, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);
    // Rosen has no direct DrawRegion; draw as path approximation
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    auto* path = OH_Drawing_PathCreate();
    // OH_Drawing_RegionGetPath(region, path); // original - NDK function doesn't exist
    // TODO: implement Region-to-Path conversion when NDK supports it
    OH_Drawing_CanvasDrawPath(canvas, path);
    OH_Drawing_PathDestroy(path);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_DrawRegion, KNativePointer, KNativePointer, KNativePointer)

void impl_CanvasBase_DrawString(KNativePointer canvasPtr, const KStringPtr& string,
                                      KFloat x, KFloat y, KNativePointer skFontPtr, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    auto* font = graphics_ptr<OH_Drawing_Font>(skFontPtr);
    int attached = attachPaint(canvas, paint);
    // OH_Drawing_CanvasDrawTextBlob(canvas, OH_Drawing_CreateTextBlobFromString(string.c_str(), strlen(string.c_str()), font, OH_Drawing_TextEncoding::TEXT_ENCODING_UTF8), x, y); // original - wrong function name
    OH_Drawing_CanvasDrawTextBlob(canvas, OH_Drawing_TextBlobCreateFromString(string.c_str(), font, OH_Drawing_TextEncoding::TEXT_ENCODING_UTF8), x, y);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_V6(CanvasBase_DrawString, KNativePointer, KStringPtr, KFloat, KFloat, KNativePointer, KNativePointer)

void impl_CanvasBase_DrawTextBlob(KNativePointer canvasPtr, KNativePointer blobPtr,
                                        KFloat x, KFloat y, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    int attached = attachPaint(canvas, paint);
    OH_Drawing_CanvasDrawTextBlob(canvas, graphics_ptr<OH_Drawing_TextBlob>(blobPtr), x, y);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_DIRECT_V5(CanvasBase_DrawTextBlob, KNativePointer, KNativePointer, KFloat, KFloat, KNativePointer)


void impl_CanvasBase_DrawPicture(KNativePointer canvasPtr, KNativePointer picturePtr,
                                       KFloat* matrixArr, KFloat scale, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* recordCmd = graphics_ptr<OH_Drawing_RecordCmd>(picturePtr);
    OH_Drawing_Matrix* translateMat = rosenMatrix(matrixArr);

    auto count = OH_Drawing_CanvasGetSaveCount(canvas);
    OH_Drawing_CanvasSave(canvas);
    OH_Drawing_CanvasConcatMatrix(canvas, translateMat);
    OH_Drawing_CanvasDrawRecordCmdNesting(canvas, recordCmd);
    OH_Drawing_CanvasRestoreToCount(canvas, count);
    OH_Drawing_MatrixDestroy(translateMat);
}
KOALA_INTEROP_V5(CanvasBase_DrawPicture, KNativePointer, KNativePointer, KFloat*, KFloat, KNativePointer)

void impl_CanvasBase_DrawVertices(KNativePointer canvasPtr, KInt verticesMode, KInt vertexCount,
                                        KFloat* positionsArr, KInt* colorsArr, KFloat* texCoordsArr,
                                        KInt indexCount, KUShort* indexArr, KInt blendMode, KNativePointer paintPtr) {
    // Rosen NDK does not have a direct DrawVertices equivalent.
}
KOALA_INTEROP_V10(CanvasBase_DrawVertices, KNativePointer, KInt, KInt, KFloat*, KInt*, KFloat*, KInt, KUShort*, KInt, KNativePointer)

void impl_CanvasBase_DrawPatch(KNativePointer canvasPtr, KFloat cubicsArr[24],
                                     KInt colorsArr[4], KFloat texCoordsArr[8], KInt blendMode, KNativePointer paintPtr) {
    // Rosen NDK does not have a direct DrawPatch equivalent.
}
KOALA_INTEROP_V6(CanvasBase_DrawPatch, KNativePointer, KFloat*, KInt*, KFloat*, KInt, KNativePointer)

void impl_CanvasBase_DrawDrawable(KNativePointer canvasPtr, KNativePointer drawablePtr, KFloat matrixArr[9], KFloat scale) {
    impl_CanvasBase_DrawPicture(canvasPtr, drawablePtr, matrixArr, scale, 0);
}
KOALA_INTEROP_V4(CanvasBase_DrawDrawable, KNativePointer, KNativePointer, KFloat*, KFloat)

void impl_CanvasBase_Clear(KNativePointer canvasPtr, KInt color) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_CanvasClear(canvas, static_cast<uint32_t>(color));
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_Clear, KNativePointer, KInt)

void impl_CanvasBase_DrawPaint(KNativePointer canvasPtr, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    // DrawPaint fills the entire canvas with the paint's color
    int attached = attachPaint(canvas, paint);
    // Use DrawColor as a fallback to fill the canvas
    uint32_t color = OH_Drawing_BrushGetColor(paint->brush);
    OH_Drawing_CanvasDrawColor(canvas, color, BLEND_MODE_SRC_OVER);
    detachPaint(canvas, attached);
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_DrawPaint, KNativePointer, KNativePointer)

void impl_CanvasBase_DrawColor(KNativePointer canvasPtr, KInt color) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_CanvasDrawColor(canvas, static_cast<uint32_t>(color), BLEND_MODE_SRC_OVER);
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_DrawColor, KNativePointer, KInt)

void impl_CanvasBase_SetMatrix(KNativePointer canvasPtr, KFloat matrixArr[9]) {
    auto* canvas = toCanvas(canvasPtr);
    // auto matrix = rosenMatrix(matrixArr); // original - used .get() on raw pointer
    // OH_Drawing_CanvasSetMatrix(canvas, matrix.get());
    OH_Drawing_Matrix* matrix = rosenMatrix(matrixArr);
    OH_Drawing_CanvasSetMatrix(canvas, matrix);
    OH_Drawing_MatrixDestroy(matrix);
}
KOALA_INTEROP_V2(CanvasBase_SetMatrix, KNativePointer, KFloat*)

void impl_CanvasBase_ResetMatrix(KNativePointer canvasPtr) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_CanvasResetMatrix(canvas);
}
KOALA_INTEROP_DIRECT_V1(CanvasBase_ResetMatrix, KNativePointer)


void impl_CanvasBase_GetLocalToDevice(KNativePointer canvasPtr, KFloat resultingFloats[16]) {
    // Rosen NDK does not expose getLocalToDevice (4x4 matrix) directly.
    // Fill with identity matrix.
    for (int i = 0; i < 16; i++) resultingFloats[i] = 0.0f;
    resultingFloats[0] = 1.0f;
    resultingFloats[5] = 1.0f;
    resultingFloats[10] = 1.0f;
    resultingFloats[15] = 1.0f;
}
KOALA_INTEROP_V2(CanvasBase_GetLocalToDevice, KNativePointer, KFloat*)

void impl_CanvasBase_ClipRect(KNativePointer canvasPtr,
                                    KFloat left, KFloat top, KFloat right, KFloat bottom,
                                    KInt mode, KBoolean antiAlias, KBoolean toLocal) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_Rect* rect = (toLocal == true)
        ? OH_Drawing_RectCreate(0, 0, right - left, bottom - top)
        : OH_Drawing_RectCreate(left, top, right, bottom);
    OH_Drawing_CanvasClipRect(canvas, rect, static_cast<OH_Drawing_CanvasClipOp>(mode), antiAlias);
    OH_Drawing_RectDestroy(rect);
}
KOALA_INTEROP_DIRECT_V8(CanvasBase_ClipRect, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInt, KBoolean, KBoolean)

void impl_CanvasBase_ClipRRect(KNativePointer canvasPtr,
                                     KFloat rect[12], KInt mode, KBoolean antiAlias, KBoolean toLocal) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_Rect* rr = (toLocal == true)
        ? OH_Drawing_RectCreate(0, 0, rect[2] - rect[0], rect[3] - rect[1])
        : OH_Drawing_RectCreate(rect[0], rect[1], rect[2], rect[3]);
    OH_Drawing_RoundRect* roundRect = OH_Drawing_RoundRectCreate(rr, rect[4], rect[5]);
    OH_Drawing_RoundRectSetCorner(roundRect, CORNER_POS_TOP_LEFT, {rect[4], rect[5]});
    OH_Drawing_RoundRectSetCorner(roundRect, CORNER_POS_TOP_RIGHT, {rect[6], rect[7]});
    OH_Drawing_RoundRectSetCorner(roundRect, CORNER_POS_BOTTOM_RIGHT, {rect[8], rect[9]});
    OH_Drawing_RoundRectSetCorner(roundRect, CORNER_POS_BOTTOM_LEFT, {rect[10], rect[11]});
    OH_Drawing_CanvasClipRoundRect(canvas, roundRect, static_cast<OH_Drawing_CanvasClipOp>(mode), antiAlias);
    OH_Drawing_RoundRectDestroy(roundRect);
    OH_Drawing_RectDestroy(rr);
}
KOALA_INTEROP_V5(CanvasBase_ClipRRect, KNativePointer, KFloat*, KInt, KBoolean, KBoolean)

void impl_CanvasBase_ClipPath(KNativePointer canvasPtr, KNativePointer pathPtr, KInt mode, KBoolean antiAlias, KBoolean toLocal) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_CanvasClipPath(canvas, graphics_ptr<OH_Drawing_Path>(pathPtr), static_cast<OH_Drawing_CanvasClipOp>(mode), antiAlias);
}
KOALA_INTEROP_DIRECT_V5(CanvasBase_ClipPath, KNativePointer, KNativePointer, KInt, KBoolean, KBoolean)

void impl_CanvasBase_ClipRegion(KNativePointer canvasPtr, KNativePointer regionPtr, KInt mode, KBoolean toLocal) {
    auto* canvas = toCanvas(canvasPtr);
    // Rosen NDK does not have a direct ClipRegion; approximate with path
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    auto* path = OH_Drawing_PathCreate();
    // OH_Drawing_RegionGetPath(region, path); // original - NDK function doesn't exist
    // TODO: implement Region-to-Path conversion when NDK supports it
    OH_Drawing_CanvasClipPath(canvas, path, static_cast<OH_Drawing_CanvasClipOp>(mode), false);
    OH_Drawing_PathDestroy(path);
}
KOALA_INTEROP_DIRECT_V4(CanvasBase_ClipRegion, KNativePointer, KNativePointer, KInt, KBoolean)

void impl_CanvasBase_Concat(KNativePointer canvasPtr, KFloat matrixArr[9]) {
    auto* canvas = toCanvas(canvasPtr);
    // auto matrix = rosenMatrix(matrixArr); // original - used .get() on raw pointer
    // OH_Drawing_CanvasConcatMatrix(canvas, matrix.get());
    OH_Drawing_Matrix* matrix = rosenMatrix(matrixArr);
    OH_Drawing_CanvasConcatMatrix(canvas, matrix);
    OH_Drawing_MatrixDestroy(matrix);
}
KOALA_INTEROP_V2(CanvasBase_Concat, KNativePointer, KFloat*)

void impl_CanvasBase_Concat44(KNativePointer canvasPtr, KFloat matrixArr[16]) {
    // Rosen NDK uses 3x3 matrix; 4x4 is not directly supported.
    // Apply the upper-left 3x3 portion as a 3x3 matrix.
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_Matrix* matrix = OH_Drawing_MatrixCreate();
    // Extract 3x3 from 4x4 row-major: elements [0][0],[0][1],[1][0],[1][1],[3][0],[3][1]
    OH_Drawing_MatrixSetMatrix(matrix,
        matrixArr[0], matrixArr[1], matrixArr[3],
        matrixArr[4], matrixArr[5], matrixArr[7],
        matrixArr[12], matrixArr[13], matrixArr[15]);
    OH_Drawing_CanvasConcatMatrix(canvas, matrix);
    OH_Drawing_MatrixDestroy(matrix);
}
KOALA_INTEROP_V2(CanvasBase_Concat44, KNativePointer, KFloat*)

void impl_CanvasBase_Scale(KNativePointer canvasPtr, KFloat dx, KFloat dy) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_CanvasScale(canvas, dx, dy);
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_Scale, KNativePointer, KFloat, KFloat)

void impl_CanvasBase_Translate(KNativePointer canvasPtr, KFloat dx, KFloat dy) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_CanvasTranslate(canvas, dx, dy);
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_Translate, KNativePointer, KFloat, KFloat)

void impl_CanvasBase_Rotate(KNativePointer canvasPtr, KFloat deg) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_CanvasRotate(canvas, deg, 0.0f, 0.0f);
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_Rotate, KNativePointer, KFloat)

void impl_CanvasBase_RotatePivot(KNativePointer canvasPtr, KFloat deg, KFloat pivotX, KFloat pivotY) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_CanvasRotate(canvas, deg, pivotX, pivotY);
}
KOALA_INTEROP_DIRECT_V4(CanvasBase_RotatePivot, KNativePointer, KFloat, KFloat, KFloat)

void impl_CanvasBase_Skew(KNativePointer canvasPtr, KFloat sx, KFloat sy) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_CanvasSkew(canvas, sx, sy);
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_Skew, KNativePointer, KFloat, KFloat)

KInt impl_CanvasBase_ReadPixels(KNativePointer canvasPtr, KNativePointer bitmapPtr, KInt srcX, KInt srcY) {
    // Rosen NDK does not have a direct ReadPixels on canvas.
    return 0;
}
KOALA_INTEROP_DIRECT_4(CanvasBase_ReadPixels, KInt, KNativePointer, KNativePointer, KInt, KInt)

KInt impl_CanvasBase_WritePixels(KNativePointer canvasPtr, KNativePointer bitmapPtr, KInt x, KInt y) {
    // Rosen NDK does not have a direct WritePixels on canvas.
    return 0;
}
KOALA_INTEROP_DIRECT_4(CanvasBase_WritePixels, KInt, KNativePointer, KNativePointer, KInt, KInt)

KInt impl_CanvasBase_Save(KNativePointer canvasPtr) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_CanvasSave(canvas);
    return OH_Drawing_CanvasGetSaveCount(canvas) - 1;
}
KOALA_INTEROP_DIRECT_1(CanvasBase_Save, KInt, KNativePointer)

KInt impl_CanvasBase_SaveLayer(KNativePointer canvasPtr, KNativePointer paintPtr) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    auto count = OH_Drawing_CanvasGetSaveCount(canvas);
    auto width = OH_Drawing_CanvasGetWidth(canvas);
    auto height = OH_Drawing_CanvasGetHeight(canvas);
    OH_Drawing_Matrix* matrix = OH_Drawing_MatrixCreate();
    OH_Drawing_CanvasGetTotalMatrix(canvas, matrix);
    auto scale = OH_Drawing_MatrixGetValue(matrix, 0);
    OH_Drawing_Rect* bounds = OH_Drawing_RectCreate(0, 0, width * scale, height * scale);
    OH_Drawing_CanvasSaveLayer(canvas, bounds, paint->brush);
    OH_Drawing_RectDestroy(bounds);
    return count;
}
KOALA_INTEROP_DIRECT_2(CanvasBase_SaveLayer, KInt, KNativePointer, KNativePointer)

KInt impl_CanvasBase_SaveLayerRect(KNativePointer canvasPtr,
                                         KFloat rect[4],
                                         KNativePointer paintPtr, KInt flag) {
    auto* canvas = toCanvas(canvasPtr);
    auto* paint = toRosenPaint(paintPtr);
    auto count = OH_Drawing_CanvasGetSaveCount(canvas);
    OH_Drawing_Rect* bounds = OH_Drawing_RectCreate(rect[0], rect[1], rect[2], rect[3]);
    bool success = false;
    if (flag) {
        // TODO: implement rasterization of current canvas state
    }
    OH_Drawing_CanvasSaveLayer(canvas, bounds, paint->brush);
    OH_Drawing_RectDestroy(bounds);
    if (success) {
        // TODO: draw rasterization result as background for blur glass
    }
    return count;
}
KOALA_INTEROP_4(CanvasBase_SaveLayerRect, KInt, KNativePointer, KFloat*, KNativePointer, KInt)

KInt impl_CanvasBase_GetSaveCount(KNativePointer canvasPtr) {
    auto* canvas = toCanvas(canvasPtr);
    return OH_Drawing_CanvasGetSaveCount(canvas);
}
KOALA_INTEROP_DIRECT_1(CanvasBase_GetSaveCount, KInt, KNativePointer)

void impl_CanvasBase_Restore(KNativePointer canvasPtr) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_CanvasRestore(canvas);
}
KOALA_INTEROP_DIRECT_V1(CanvasBase_Restore, KNativePointer)

void impl_CanvasBase_RestoreToCount(KNativePointer canvasPtr, KInt saveCount) {
    auto* canvas = toCanvas(canvasPtr);
    OH_Drawing_CanvasRestoreToCount(canvas, saveCount);
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_RestoreToCount, KNativePointer, KInt)
