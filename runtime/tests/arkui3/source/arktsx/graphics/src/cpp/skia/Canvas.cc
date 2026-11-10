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

#include <iostream>
#include "SkCanvas.h"
#include "SkRRect.h"
#include "SkTextBlob.h"
#include "SkVertices.h"

#include "graphics-interop.h"

static void deleteCanvas(SkCanvas* canvas) {
    graphics_unregister_ptr(canvas);
    delete canvas;
}

KNativePointer impl_CanvasBase_GetFinalizer() {
    return fnPtr<SkCanvas>(&deleteCanvas);
}
KOALA_INTEROP_DIRECT_0(CanvasBase_GetFinalizer, KNativePointer)

KNativePointer impl_CanvasBase_MakeFromBitmap(
  KNativePointer bitmapPtr, KInt surfacePropsInts[2]) {
    auto surfaceProps = graphics::SurfaceProps::toSkSurfaceProps(surfacePropsInts);
    return graphics_register_ptr(new SkCanvas(graphics_ref<SkBitmap>(bitmapPtr), *(surfaceProps.get())));
}
KOALA_INTEROP_2(CanvasBase_MakeFromBitmap, KNativePointer, KNativePointer, KInt*)

void impl_CanvasBase_DrawPoint(
  KNativePointer canvasPtr, KFloat x, KFloat y, KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawPoint(x, y, graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V4(CanvasBase_DrawPoint, KNativePointer, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawPoints(KNativePointer canvasPtr, KInt mode, KFloat* coords, KNativePointer paintPtr) {
    KInt count = static_cast<KInt>(coords[0]);
    coords = coords + 1;
    std::vector<SkPoint> points(count);
    for (int i = 0; i < count; i++) {
        points[i].set(coords[2 * i], coords[2 * i + 1]);
    }
    auto skMode = static_cast<SkCanvas::PointMode>(mode);
    graphics_ptr<SkCanvas>(canvasPtr)->drawPoints(skMode, SkSpan<const SkPoint>{points.data(), static_cast<size_t>(count)}, graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_V4(CanvasBase_DrawPoints, KNativePointer, KInt, KFloat*, KNativePointer)

void impl_CanvasBase_DrawLine(KNativePointer canvasPtr, KFloat x0, KFloat y0, KFloat x1, KFloat y1, KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawLine(x0, y0, x1, y1, graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V6(CanvasBase_DrawLine, KNativePointer, KFloat, KFloat, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawArc(KNativePointer canvasPtr, KFloat left, KFloat top, KFloat right, KFloat bottom,
                                   KFloat startAngle, KFloat sweepAngle, KBoolean includeCenter, KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawArc({left, top, right, bottom}, startAngle, sweepAngle, includeCenter, graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V9(CanvasBase_DrawArc, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KBoolean, KNativePointer)

void impl_CanvasBase_DrawRect(KNativePointer canvasPtr, KFloat left, KFloat top, KFloat right, KFloat bottom, KNativePointer paintPtr) {
    // fprintf(stderr, "DrawRect %p %p\n", canvasPtr, paintPtr);
    graphics_ptr<SkCanvas>(canvasPtr)->drawRect({left, top, right, bottom}, graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V6(CanvasBase_DrawRect, KNativePointer, KFloat, KFloat, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawOval(KNativePointer canvasPtr, KFloat left, KFloat top, KFloat right, KFloat bottom, KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawOval({left, top, right, bottom}, graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V6(CanvasBase_DrawOval, KNativePointer, KFloat, KFloat, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawCircle(KNativePointer canvasPtr, KFloat x, KFloat y, KFloat radius, KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawCircle(x, y, radius, graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V5(CanvasBase_DrawCircle, KNativePointer, KFloat, KFloat, KFloat, KNativePointer)

void impl_CanvasBase_DrawRRect(KNativePointer canvasPtr, KFloat rrect[12], KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawRRect(graphics::RRect::toSkRRect(rrect[0], rrect[1], rrect[2], rrect[3], rrect + 4, 8),
                                             graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_V3(CanvasBase_DrawRRect, KNativePointer, KFloat*, KNativePointer)

void impl_CanvasBase_DrawDRRect(KNativePointer canvasPtr,
                                      KFloat orrect[12],
                                      KFloat irrect[12],
                                      KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawDRRect(graphics::RRect::toSkRRect(orrect[0], orrect[1], orrect[2],orrect[3], orrect + 4, 8),
    graphics::RRect::toSkRRect(irrect[0], irrect[1], irrect[2], irrect[3], irrect + 4, 8), graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_V4(CanvasBase_DrawDRRect, KNativePointer, KFloat*, KFloat*, KNativePointer)

void impl_CanvasBase_DrawPath(KNativePointer canvasPtr, KNativePointer pathPtr, KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawPath(graphics_ref<SkPath>(pathPtr), graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_DrawPath, KNativePointer, KNativePointer, KNativePointer)

void impl_CanvasBase_DrawImageRect(KNativePointer canvasPtr, KNativePointer imagePtr,
                                         KFloat srect[4], KFloat drect[4],
                                         KFloat samplingModePtr[3], KNativePointer paintPtr, KBoolean strict) {
    SkRect src {srect[0], srect[1], srect[2], srect[3]};
    SkRect dst {drect[0], drect[1], drect[2], drect[3]};

    auto constraint = strict ?
          SkCanvas::SrcRectConstraint::kStrict_SrcRectConstraint :
          SkCanvas::SrcRectConstraint::kFast_SrcRectConstraint;

    graphics_ptr<SkCanvas>(canvasPtr)->drawImageRect(graphics_ptr<SkImage>(imagePtr),
                                                 src, dst,
                                                 graphics::SamplingMode::unpackFromFloatArray(samplingModePtr),
                                                 graphics_ptr<SkPaint>(paintPtr),
                                                 constraint);
}
KOALA_INTEROP_V7(CanvasBase_DrawImageRect, KNativePointer, KNativePointer, KFloat*, KFloat*, KFloat*, KNativePointer, KBoolean)

void impl_CanvasBase_DrawImageNine(KNativePointer canvasPtr, KNativePointer imagePtr,
                                         KInt crBuf[4], KFloat dsBuf[4],
                                         KInt filterMode, KNativePointer paintPtr) {
    auto center = graphics::IRect::make(crBuf);
    auto dst = graphics::skrect::make(dsBuf);
    graphics_ptr<SkCanvas>(canvasPtr)->drawImageNine(graphics_ptr<SkImage>(imagePtr),
                                            center,
                                            dst,
                                            static_cast<SkFilterMode>(filterMode),
                                            graphics_ptr<SkPaint>(paintPtr));
}
KOALA_INTEROP_V6(CanvasBase_DrawImageNine, KNativePointer, KNativePointer, KInt*, KFloat*, KInt, KNativePointer)

void impl_CanvasBase_DrawRegion(KNativePointer canvasPtr, KNativePointer regionPtr, KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawRegion(graphics_ref<SkRegion>(regionPtr), graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_DrawRegion, KNativePointer, KNativePointer, KNativePointer)

void impl_CanvasBase_DrawString(KNativePointer canvasPtr, const KStringPtr& string,
                                      KFloat x, KFloat y, KNativePointer skFontPtr, KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawString(string.c_str(), x, y, graphics_ref<SkFont>(skFontPtr), graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_V6(CanvasBase_DrawString, KNativePointer, KStringPtr, KFloat, KFloat, KNativePointer, KNativePointer)

void impl_CanvasBase_DrawTextBlob(KNativePointer canvasPtr, KNativePointer blobPtr,
                                        KFloat x, KFloat y, KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawTextBlob(graphics_ptr<SkTextBlob>(blobPtr), x, y, graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V5(CanvasBase_DrawTextBlob, KNativePointer, KNativePointer, KFloat, KFloat, KNativePointer)


void impl_CanvasBase_DrawPicture(KNativePointer canvasPtr, KNativePointer picturePtr,
                                       KFloat* matrixArr, KFloat scale, KNativePointer paintPtr) {
    auto* canvas = graphics_ptr<SkCanvas>(canvasPtr);
    auto picture = graphics_ptr<SkPicture>(picturePtr);
    auto matrix = graphicsMatrix(matrixArr);
    SkPaint* paint = graphics_ptr<SkPaint>(paintPtr);
    if (scale > 0.f && scale != 1.f) {
        // The canvas CTM carries the density (a Concat op recorded when the
        // recording canvas was density-scaled) and the picture's geometry is
        // already device-resolution, positioned by a logical translate. Replay
        // under a scale-neutral CTM: the density leaves the CTM (where it
        // would degrade image-filter layers -- SkRuntimeImageFilter is
        // translate-only, skbug.com/40044507, and rasterizes filtered layers
        // at logical resolution under a scaled CTM, the "soapy" fx defect)
        // and the device-resolution content lands 1:1.
        canvas->save();
        canvas->scale(1.f / scale, 1.f / scale);
        canvas->drawPicture(picture, matrix.get(), paint);
        canvas->restore();
    } else {
        canvas->drawPicture(picture, matrix.get(), paint);
    }
}
KOALA_INTEROP_V5(CanvasBase_DrawPicture, KNativePointer, KNativePointer, KFloat*, KFloat, KNativePointer)

void impl_CanvasBase_DrawVertices(KNativePointer canvasPtr, KInt verticesMode, KInt vertexCount,
                                        KFloat* positionsArr, KInt* colorsArr, KFloat* texCoordsArr,
                                        KInt indexCount, KUShort* indexArr, KInt blendMode, KNativePointer paintPtr) {
    auto vertices = SkVertices::MakeCopy(
        static_cast<SkVertices::VertexMode>(verticesMode),
        vertexCount,
        reinterpret_cast<SkPoint*>(positionsArr),
        reinterpret_cast<SkPoint*>(texCoordsArr),
        reinterpret_cast<SkColor*>(colorsArr),
        indexCount,
        reinterpret_cast<const uint16_t*>(indexArr));
    graphics_ptr<SkCanvas>(canvasPtr)->drawVertices(vertices, static_cast<SkBlendMode>(blendMode), graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_V10(CanvasBase_DrawVertices, KNativePointer, KInt, KInt, KFloat*, KInt*, KFloat*, KInt, KUShort*, KInt, KNativePointer)

void impl_CanvasBase_DrawPatch(KNativePointer canvasPtr, KFloat cubicsArr[24],
                                     KInt colorsArr[4], KFloat texCoordsArr[8], KInt blendMode, KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawPatch(
        reinterpret_cast<SkPoint*>(cubicsArr),
        reinterpret_cast<SkColor*>(colorsArr),
        reinterpret_cast<SkPoint*>(texCoordsArr),
        static_cast<SkBlendMode>(blendMode),
        graphics_ref<SkPaint>(paintPtr)
    );
}
KOALA_INTEROP_V6(CanvasBase_DrawPatch, KNativePointer, KFloat*, KInt*, KFloat*, KInt, KNativePointer)

void impl_CanvasBase_DrawDrawable(KNativePointer canvasPtr, KNativePointer drawablePtr, KFloat matrixArr[9], KFloat scale) {
    auto matrix = graphicsMatrix(matrixArr);
    graphics_ptr<SkCanvas>(canvasPtr)->drawDrawable(graphics_ptr<SkDrawable>(drawablePtr), matrix.get());
}
KOALA_INTEROP_V4(CanvasBase_DrawDrawable, KNativePointer, KNativePointer, KFloat*, KFloat)

void impl_CanvasBase_Clear(KNativePointer canvasPtr, KInt color) {
    graphics_ptr<SkCanvas>(canvasPtr)->clear(color);
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_Clear, KNativePointer, KInt)

void impl_CanvasBase_DrawPaint(KNativePointer canvasPtr, KNativePointer paintPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawPaint(graphics_ref<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_DrawPaint, KNativePointer, KNativePointer)

void impl_CanvasBase_DrawColor(KNativePointer canvasPtr, KInt color) {
    graphics_ptr<SkCanvas>(canvasPtr)->drawColor(color);
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_DrawColor, KNativePointer, KInt)

void impl_CanvasBase_SetMatrix(KNativePointer canvasPtr, KFloat matrixArr[9]) {
    auto matrix = graphicsMatrix(matrixArr);
    graphics_ptr<SkCanvas>(canvasPtr)->setMatrix(*matrix);
}
KOALA_INTEROP_V2(CanvasBase_SetMatrix, KNativePointer, KFloat*)

void impl_CanvasBase_ResetMatrix(KNativePointer canvasPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->resetMatrix();
}
KOALA_INTEROP_DIRECT_V1(CanvasBase_ResetMatrix, KNativePointer)


void impl_CanvasBase_GetLocalToDevice(KNativePointer canvasPtr, KFloat resultingFloats[16]) {
    SkM44 matrix = graphics_ptr<SkCanvas>(canvasPtr)->getLocalToDevice();
    matrix.getRowMajor(resultingFloats);
}
KOALA_INTEROP_V2(CanvasBase_GetLocalToDevice, KNativePointer, KFloat*)

void impl_CanvasBase_ClipRect(KNativePointer canvasPtr,
                                    KFloat left, KFloat top, KFloat right, KFloat bottom,
                                    KInt mode, KBoolean antiAlias, KBoolean toLocal) {
    graphics_ptr<SkCanvas>(canvasPtr)->clipRect({left, top, right, bottom}, static_cast<SkClipOp>(mode), antiAlias);
}
KOALA_INTEROP_DIRECT_V8(CanvasBase_ClipRect, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInt, KBoolean, KBoolean)

void impl_CanvasBase_ClipRRect(KNativePointer canvasPtr,
                                     KFloat rect[12], KInt mode, KBoolean antiAlias, KBoolean toLocal) {
    graphics_ptr<SkCanvas>(canvasPtr)->clipRRect(graphics::RRect::toSkRRect(rect[0], rect[1], rect[2], rect[3], rect + 4, 8), static_cast<SkClipOp>(mode), antiAlias);
}
KOALA_INTEROP_V5(CanvasBase_ClipRRect, KNativePointer, KFloat*, KInt, KBoolean, KBoolean)

void impl_CanvasBase_ClipPath(KNativePointer canvasPtr, KNativePointer pathPtr, KInt mode, KBoolean antiAlias, KBoolean toLocal) {
    graphics_ptr<SkCanvas>(canvasPtr)->clipPath(graphics_ref<SkPath>(pathPtr), static_cast<SkClipOp>(mode), antiAlias);
}
KOALA_INTEROP_DIRECT_V5(CanvasBase_ClipPath, KNativePointer, KNativePointer, KInt, KBoolean, KBoolean)

void impl_CanvasBase_ClipRegion(KNativePointer canvasPtr, KNativePointer regionPtr, KInt mode, KBoolean toLocal) {
    graphics_ptr<SkCanvas>(canvasPtr)->clipRegion(graphics_ref<SkRegion>(regionPtr), static_cast<SkClipOp>(mode));
}
KOALA_INTEROP_DIRECT_V4(CanvasBase_ClipRegion, KNativePointer, KNativePointer, KInt, KBoolean)

void impl_CanvasBase_Concat(KNativePointer canvasPtr, KFloat matrixArr[9]) {
    auto matrix = graphicsMatrix(matrixArr);
    graphics_ptr<SkCanvas>(canvasPtr)->concat(*matrix);
}
KOALA_INTEROP_V2(CanvasBase_Concat, KNativePointer, KFloat*)

void impl_CanvasBase_Concat44(KNativePointer canvasPtr, KFloat matrixArr[16]) {
    auto m44 = graphicsM44(matrixArr);
    graphics_ptr<SkCanvas>(canvasPtr)->concat(*m44);
}
KOALA_INTEROP_V2(CanvasBase_Concat44, KNativePointer, KFloat*)

void impl_CanvasBase_Scale(KNativePointer canvasPtr, KFloat dx, KFloat dy) {
    graphics_ptr<SkCanvas>(canvasPtr)->scale(dx, dy);
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_Scale, KNativePointer, KFloat, KFloat)

void impl_CanvasBase_Translate(KNativePointer canvasPtr, KFloat dx, KFloat dy) {
    graphics_ptr<SkCanvas>(canvasPtr)->translate(dx, dy);
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_Translate, KNativePointer, KFloat, KFloat)

void impl_CanvasBase_Rotate(KNativePointer canvasPtr, KFloat deg) {
    graphics_ptr<SkCanvas>(canvasPtr)->rotate(deg);
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_Rotate, KNativePointer, KFloat)

void impl_CanvasBase_RotatePivot(KNativePointer canvasPtr, KFloat deg, KFloat pivotX, KFloat pivotY) {
    graphics_ptr<SkCanvas>(canvasPtr)->rotate(deg, pivotX, pivotY);
}
KOALA_INTEROP_DIRECT_V4(CanvasBase_RotatePivot, KNativePointer, KFloat, KFloat, KFloat)

void impl_CanvasBase_Skew(KNativePointer canvasPtr, KFloat sx, KFloat sy) {
    graphics_ptr<SkCanvas>(canvasPtr)->skew(sx, sy);
}
KOALA_INTEROP_DIRECT_V3(CanvasBase_Skew, KNativePointer, KFloat, KFloat)

KInt impl_CanvasBase_ReadPixels(KNativePointer canvasPtr, KNativePointer bitmapPtr, KInt srcX, KInt srcY) {
    return graphics_ptr<SkCanvas>(canvasPtr)->readPixels(graphics_ref<SkBitmap>(bitmapPtr), srcX, srcY);
}
KOALA_INTEROP_DIRECT_4(CanvasBase_ReadPixels, KInt, KNativePointer, KNativePointer, KInt, KInt)

KInt impl_CanvasBase_WritePixels(KNativePointer canvasPtr, KNativePointer bitmapPtr, KInt x, KInt y) {
    return graphics_ptr<SkCanvas>(canvasPtr)->writePixels(graphics_ref<SkBitmap>(bitmapPtr), x, y);
}
KOALA_INTEROP_DIRECT_4(CanvasBase_WritePixels, KInt, KNativePointer, KNativePointer, KInt, KInt)

KInt impl_CanvasBase_Save(KNativePointer canvasPtr) {
    return graphics_ptr<SkCanvas>(canvasPtr)->save();
}
KOALA_INTEROP_DIRECT_1(CanvasBase_Save, KInt, KNativePointer)

KInt impl_CanvasBase_SaveLayer(KNativePointer canvasPtr, KNativePointer paintPtr) {
    return graphics_ptr<SkCanvas>(canvasPtr)->saveLayer(nullptr, graphics_ptr<SkPaint>(paintPtr));
}
KOALA_INTEROP_DIRECT_2(CanvasBase_SaveLayer, KInt, KNativePointer, KNativePointer)

KInt impl_CanvasBase_SaveLayerRect(KNativePointer canvasPtr,
                                         KFloat rect[4],
                                         KNativePointer paintPtr, KInt flag) {
    SkRect bounds {rect[0], rect[1], rect[2], rect[3]};
    SkCanvas::SaveLayerRec slr(&bounds, graphics_ptr<SkPaint>(paintPtr), flag);
    return graphics_ptr<SkCanvas>(canvasPtr)->saveLayer(slr);
}
KOALA_INTEROP_4(CanvasBase_SaveLayerRect, KInt, KNativePointer, KFloat*, KNativePointer, KInt)

KInt impl_CanvasBase_GetSaveCount(KNativePointer canvasPtr) {
    return graphics_ptr<SkCanvas>(canvasPtr)->getSaveCount();
}
KOALA_INTEROP_DIRECT_1(CanvasBase_GetSaveCount, KInt, KNativePointer)

void impl_CanvasBase_Restore(KNativePointer canvasPtr) {
    graphics_ptr<SkCanvas>(canvasPtr)->restore();
}
KOALA_INTEROP_DIRECT_V1(CanvasBase_Restore, KNativePointer)

void impl_CanvasBase_RestoreToCount(KNativePointer canvasPtr, KInt saveCount) {
    graphics_ptr<SkCanvas>(canvasPtr)->restoreToCount(saveCount);
}
KOALA_INTEROP_DIRECT_V2(CanvasBase_RestoreToCount, KNativePointer, KInt)
