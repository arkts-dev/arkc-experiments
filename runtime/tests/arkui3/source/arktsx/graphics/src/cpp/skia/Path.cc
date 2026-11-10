#include "include/core/SkPathBuilder.h"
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

#include <algorithm>
#include <cfloat>
#include <vector>
#include <limits>

#include "SkPath.h"
#include "SkPathOps.h"
#include "include/utils/SkParsePath.h"
#include "graphics-interop.h"

static void deletePath(SkPath* path) {
    graphics_unregister_ptr(path);
    delete path;
}

KNativePointer impl_Path_GetFinalizer() {
    return fnPtr<SkPath>(&deletePath);
}
KOALA_INTEROP_DIRECT_0(Path_GetFinalizer, KNativePointer)

KNativePointer impl_Path_Make() {
    return graphics_register_ptr(new SkPath());
}
KOALA_INTEROP_DIRECT_0(Path_Make, KNativePointer)

KNativePointer impl_Path_MakeFromSVGString(const KStringPtr& svgString) {
    // Skia m152 returns a valid empty SkPath (not nullopt) for empty or no-op
    // path data, which would surface as a non-null Path. Reject an empty result
    // so invalid input still maps to undefined.
    auto parsed = SkParsePath::FromSVGString(svgString.c_str());
    if (!parsed || parsed->isEmpty()) {
        return nullptr;
    }
    return graphics_register_ptr(new SkPath(*parsed));
}
KOALA_INTEROP_1(Path_MakeFromSVGString, KNativePointer, KStringPtr)

KBoolean impl_Path_Equals(KNativePointer aPtr, KNativePointer bPtr) {
    return graphics_ref<SkPath>(aPtr) == graphics_ref<SkPath>(bPtr);
}
KOALA_INTEROP_DIRECT_2(Path_Equals, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Path_IsInterpolatable(KNativePointer pathPtr, KNativePointer comparePtr) {
    return graphics_ptr<SkPath>(pathPtr)->isInterpolatable(graphics_ref<SkPath>(comparePtr));
}
KOALA_INTEROP_DIRECT_2(Path_IsInterpolatable, KBoolean, KNativePointer, KNativePointer)

KNativePointer impl_Path_MakeLerp(KNativePointer pathPtr, KNativePointer endingPtr, KFloat weight) {
    SkPath* result = new SkPath();
    if (graphics_ptr<SkPath>(pathPtr)->interpolate(graphics_ref<SkPath>(endingPtr), weight, result)) {
        return graphics_register_ptr(result);
    } else {
        delete result;
        return nullptr;
    }
}
KOALA_INTEROP_DIRECT_3(Path_MakeLerp, KNativePointer, KNativePointer, KNativePointer, KFloat)

KInt impl_Path_GetFillMode(KNativePointer pathPtr) {
    return static_cast<KInt>(graphics_ptr<SkPath>(pathPtr)->getFillType());
}
KOALA_INTEROP_DIRECT_1(Path_GetFillMode, KInt, KNativePointer)

void impl_Path_SetFillMode(KNativePointer pathPtr, KInt fillMode) {
    graphics_ptr<SkPath>(pathPtr)->setFillType(static_cast<SkPathFillType>(fillMode));
}
KOALA_INTEROP_DIRECT_V2(Path_SetFillMode, KNativePointer, KInt)

KBoolean impl_Path_GetConvex(KNativePointer pathPtr) {
    return graphics_ptr<SkPath>(pathPtr)->isConvex();
}
KOALA_INTEROP_DIRECT_1(Path_GetConvex, KBoolean, KNativePointer)

KBoolean impl_Path_IsOval(KNativePointer pathPtr, KFloat resultArray[4]) {
    SkRect bounds;
    if (graphics_ptr<SkPath>(pathPtr)->isOval(&bounds)) {
        graphics::Rect::copyToInterop(bounds, resultArray);
        return true;
    } else {
        return false;
    }
}
KOALA_INTEROP_2(Path_IsOval, KBoolean, KNativePointer, KFloat*)

KBoolean impl_Path_IsRRect(KNativePointer pathPtr, KFloat resultArray[12]) {
    SkRRect rrect;
    if (graphics_ptr<SkPath>(pathPtr)->isRRect(&rrect)) {
        graphics::RRect::copyToInterop(rrect, resultArray);
        return true;
    } else {
        return false;
    }
}
KOALA_INTEROP_2(Path_IsRRect, KBoolean, KNativePointer, KFloat*)


void impl_Path_Reset(KNativePointer pathPtr) {
    graphics_ptr<SkPath>(pathPtr)->reset();
}
KOALA_INTEROP_DIRECT_V1(Path_Reset, KNativePointer)

void impl_Path_Rewind(KNativePointer pathPtr) {
      *graphics_ptr<SkPath>(pathPtr) = SkPath();
}
KOALA_INTEROP_DIRECT_V1(Path_Rewind, KNativePointer)

KBoolean impl_Path_GetEmpty(KNativePointer pathPtr) {
    return graphics_ptr<SkPath>(pathPtr)->isEmpty();
}
KOALA_INTEROP_DIRECT_1(Path_GetEmpty, KBoolean, KNativePointer)

KBoolean impl_Path_GetLastContourClosed(KNativePointer pathPtr) {
    return graphics_ptr<SkPath>(pathPtr)->isLastContourClosed();
}
KOALA_INTEROP_DIRECT_1(Path_GetLastContourClosed, KBoolean, KNativePointer)

KBoolean impl_Path_GetFinite(KNativePointer pathPtr) {
    return graphics_ptr<SkPath>(pathPtr)->isFinite();
}
KOALA_INTEROP_DIRECT_1(Path_GetFinite, KBoolean, KNativePointer)

KBoolean impl_Path_GetVolatile(KNativePointer pathPtr) {
    return graphics_ptr<SkPath>(pathPtr)->isVolatile();
}
KOALA_INTEROP_DIRECT_1(Path_GetVolatile, KBoolean, KNativePointer)

void impl_Path_SetVolatile(KNativePointer pathPtr, KBoolean isVolatile) {
    graphics_ptr<SkPath>(pathPtr)->setIsVolatile(isVolatile);
}
KOALA_INTEROP_DIRECT_V2(Path_SetVolatile, KNativePointer, KBoolean)

KBoolean impl_Path_IsLineDegenerate(KFloat p0[2], KFloat p1[2], KBoolean exact) {
    return SkPath::IsLineDegenerate({p0[0], p0[1]}, {p1[0], p1[1]}, exact);
}
KOALA_INTEROP_3(Path_IsLineDegenerate, KBoolean, KFloat*, KFloat*, KBoolean)

KBoolean impl_Path_IsQuadDegenerate(KFloat p0[2], KFloat p1[2], KFloat p2[2], KBoolean exact) {
    return SkPath::IsQuadDegenerate({p0[0], p0[1]}, {p1[0], p1[1]}, {p2[0], p2[1]}, exact);
}
KOALA_INTEROP_4(Path_IsQuadDegenerate, KBoolean, KFloat*, KFloat*, KFloat*, KBoolean)

KBoolean impl_Path_IsCubicDegenerate(KFloat p0[2], KFloat p1[2], KFloat p2[2], KFloat p3[2], KBoolean exact) {
    return SkPath::IsCubicDegenerate({p0[0], p0[1]}, {p1[0], p1[1]}, {p2[0], p2[1]}, {p3[0], p3[1]}, exact);
}
KOALA_INTEROP_5(Path_IsCubicDegenerate, KBoolean, KFloat*, KFloat*, KFloat*, KFloat*, KBoolean)

KBoolean impl_Path_MaybeGetAsLine(KNativePointer pathPtr, KFloat resultArray[4]) {
    SkPoint line[2];
    if (graphics_ptr<SkPath>(pathPtr)->isLine(line)) {
        auto rect = SkRect::MakeLTRB(line[0].x(), line[0].y(), line[1].x(), line[1].y());
        graphics::Rect::copyToInterop(rect, resultArray);
        return true;
    } else {
        return false;
    }
}
KOALA_INTEROP_2(Path_MaybeGetAsLine, KBoolean, KNativePointer, KFloat*)

KInt impl_Path_GetPointsCount(KNativePointer pathPtr) {
    return graphics_ptr<SkPath>(pathPtr)->countPoints();
}
KOALA_INTEROP_DIRECT_1(Path_GetPointsCount, KInt, KNativePointer)

void impl_Path_GetPoint(KNativePointer pathPtr, KInt index, KFloat resultArray[2]) {
    graphics::Point::copyToInterop(graphics_ptr<SkPath>(pathPtr)->getPoint(index), resultArray);
}
KOALA_INTEROP_V3(Path_GetPoint, KNativePointer, KInt, KFloat*)

KReturnArray<KFloat> impl_Path_GetPoints(KNativePointer pathPtr, KInt max) {
    SkPoint* points = new SkPoint[max];
    int rv = graphics_ptr<SkPath>(pathPtr)->getPoints(SkSpan<SkPoint>{points, static_cast<size_t>(max)});
    rv = std::min(static_cast<size_t>(rv), static_cast<size_t>(max));
    size_t length = 2 * rv + 1;
    KFloat* pointsArray = new KFloat[length];
    pointsArray += 1;
    for (int i = 0; i < rv; i++) {
        pointsArray[2*i] = points[i].x();
        pointsArray[2*i + 1] = points[i].y();
    }
    delete [] points;
    pointsArray -= 1;
    pointsArray[0] = static_cast<KFloat>(rv);
    return { pointsArray, length, [](auto* ptr) { delete[] ptr; } };
}
KOALA_INTEROP_2(Path_GetPoints, KReturnArray<KFloat>, KNativePointer, KInt)

KInt impl_Path_GetCountVerbs(KNativePointer pathPtr) {
    return graphics_ptr<SkPath>(pathPtr)->countVerbs();
}
KOALA_INTEROP_DIRECT_1(Path_GetCountVerbs, KInt, KNativePointer)

KInteropBuffer impl_Path_GetVerbs(KNativePointer pathPtr, KInt max) {
    uint8_t* verbsArray = new uint8_t[max];
    auto realSize = graphics_ptr<SkPath>(pathPtr)->getVerbs(SkSpan<uint8_t>{verbsArray, static_cast<size_t>(max)});
    return { static_cast<KLong>(std::min(static_cast<size_t>(max), realSize)), verbsArray, 0, nullptr }; // TODO: fix memory leak
}
KOALA_INTEROP_2(Path_GetVerbs, KInteropBuffer, KNativePointer, KInt)

KInt impl_Path_ApproximateBytesUsed(KNativePointer pathPtr) {
    return (KInt) graphics_ptr<SkPath>(pathPtr)->approximateBytesUsed();
}
KOALA_INTEROP_DIRECT_1(Path_ApproximateBytesUsed, KInt, KNativePointer)

void impl_Path_Swap(KNativePointer pathPtr, KNativePointer otherPtr) {
    graphics_ptr<SkPath>(pathPtr)->swap(graphics_ref<SkPath>(otherPtr));
}
KOALA_INTEROP_DIRECT_V2(Path_Swap, KNativePointer, KNativePointer)

void impl_Path_GetBounds(KNativePointer pathPtr, KFloat resultArray[4]) {
    graphics::Rect::copyToInterop(graphics_ptr<SkPath>(pathPtr)->getBounds(), resultArray);
}
KOALA_INTEROP_V2(Path_GetBounds, KNativePointer, KFloat*)

void impl_Path_UpdateBoundsCache(KNativePointer pathPtr) {
      // updateBoundsCache removed in m152
}
KOALA_INTEROP_DIRECT_V1(Path_UpdateBoundsCache, KNativePointer)

void impl_Path_ComputeTightBounds(KNativePointer pathPtr, KFloat resultArray[4]) {
    graphics::Rect::copyToInterop(graphics_ptr<SkPath>(pathPtr)->computeTightBounds(), resultArray);
}
KOALA_INTEROP_V2(Path_ComputeTightBounds, KNativePointer, KFloat*)

KBoolean impl_Path_ConservativelyContainsRect(KNativePointer pathPtr, KFloat rectBuf[4]) {
    auto rect = graphics::skrect::make(rectBuf);
    return graphics_ptr<SkPath>(pathPtr)->conservativelyContainsRect(rect);
}
KOALA_INTEROP_2(Path_ConservativelyContainsRect, KBoolean, KNativePointer, KFloat*)

void impl_Path_IncReserve(KNativePointer pathPtr, KInt extraPtCount) {
      // incReserve removed in m152
}
KOALA_INTEROP_DIRECT_V2(Path_IncReserve, KNativePointer, KInt)

void impl_Path_MoveTo(KNativePointer pathPtr, KFloat x, KFloat y) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.moveTo(x, y); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V3(Path_MoveTo, KNativePointer, KFloat, KFloat)

void impl_Path_RMoveTo(KNativePointer pathPtr, KFloat dx, KFloat dy) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.rMoveTo(dx, dy); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V3(Path_RMoveTo, KNativePointer, KFloat, KFloat)

void impl_Path_LineTo(KNativePointer pathPtr, KFloat x, KFloat y) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.lineTo(x, y); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V3(Path_LineTo, KNativePointer, KFloat, KFloat)

void impl_Path_RLineTo(KNativePointer pathPtr, KFloat dx, KFloat dy) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.rLineTo(dx, dy); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V3(Path_RLineTo, KNativePointer, KFloat, KFloat)

void impl_Path_QuadTo(KNativePointer pathPtr, KFloat x1, KFloat y1, KFloat x2, KFloat y2) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.quadTo(x1, y1, x2, y2); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V5(Path_QuadTo, KNativePointer, KFloat, KFloat, KFloat, KFloat)

void impl_Path_RQuadTo(KNativePointer pathPtr, KFloat dx1, KFloat dy1, KFloat dx2, KFloat dy2) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.rQuadTo(dx1, dy1, dx2, dy2); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V5(Path_RQuadTo, KNativePointer, KFloat, KFloat, KFloat, KFloat)

void impl_Path_ConicTo(KNativePointer pathPtr, KFloat x1, KFloat y1, KFloat x2, KFloat y2, KFloat w) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.conicTo(x1, y1, x2, y2, w); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V6(Path_ConicTo, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat)

void impl_Path_RConicTo(KNativePointer pathPtr, KFloat dx1, KFloat dy1, KFloat dx2, KFloat dy2, KFloat w) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.rConicTo(dx1, dy1, dx2, dy2, w); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V6(Path_RConicTo, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat)

void impl_Path_CubicTo(KNativePointer pathPtr, KFloat p1[2], KFloat p2[2], KFloat p3[2]) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.cubicTo(p1[0], p1[1], p2[0], p2[1], p3[0], p3[1]); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_V4(Path_CubicTo, KNativePointer, KFloat*, KFloat*, KFloat*)

void impl_Path_RCubicTo(KNativePointer pathPtr, KFloat dx1, KFloat dy1, KFloat dx2, KFloat dy2, KFloat dx3, KFloat dy3) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.rCubicTo(dx1, dy1, dx2, dy2, dx3, dy3); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V7(Path_RCubicTo, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat)

void impl_Path_ArcTo(KNativePointer pathPtr, KFloat rect[4],
                               KFloat startAngle, KFloat sweepAngle, KBoolean forceMoveTo) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.arcTo(SkRect::MakeLTRB(rect[0], rect[1], rect[2], rect[3]), startAngle, sweepAngle, forceMoveTo); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_V5(Path_ArcTo, KNativePointer, KFloat*, KFloat, KFloat, KBoolean)

void impl_Path_TangentArcTo(KNativePointer pathPtr, KFloat rect[4], KFloat radius) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.arcTo(SkPoint{rect[0], rect[1]}, SkPoint{rect[2], rect[3]}, radius); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_V3(Path_TangentArcTo, KNativePointer, KFloat*, KFloat)

void impl_Path_EllipticalArcTo(KNativePointer pathPtr, KFloat rx, KFloat ry,
                                         KFloat xAxisRotate, KInt size, KInt direction, KFloat x, KFloat y) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.arcTo(SkPoint{rx, ry}, xAxisRotate, static_cast<SkPathBuilder::ArcSize>(size), static_cast<SkPathDirection>(direction), SkPoint{x, y}); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V8(Path_EllipticalArcTo, KNativePointer, KFloat, KFloat, KFloat, KInt, KInt, KFloat, KFloat)

void impl_Path_REllipticalArcTo(KNativePointer pathPtr, KFloat rx, KFloat ry,
                                          KFloat xAxisRotate, KInt size, KInt direction,
                                          KFloat dx, KFloat dy) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.rArcTo(SkPoint{rx, ry}, xAxisRotate, static_cast<SkPathBuilder::ArcSize>(size), static_cast<SkPathDirection>(direction), SkPoint{dx, dy}); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V8(Path_REllipticalArcTo, KNativePointer, KFloat, KFloat, KFloat, KInt, KInt, KFloat, KFloat)

void impl_Path_ClosePath(KNativePointer pathPtr) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.close(); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V1(Path_ClosePath, KNativePointer)

KReturnArray<KFloat> impl_Path_ConvertConicToQuads(KFloat p1[2], KFloat p2[2], KFloat p3[2],
                                             KFloat w, KInt pow2) {
    std::vector<SkPoint> resultArray;
    resultArray.reserve(512);
    auto size = SkPath::ConvertConicToQuads({p1[0], p1[1]}, {p2[0], p2[1]}, {p3[0], p3[1]}, w, resultArray.data(), pow2);
    size_t length = size * 2 + 1;
    KFloat* resultData = new KFloat[length];
    resultData += 1;
    for (int i = 0; i < size; ++i) {
        resultData[2 * i] = resultArray[i].x();
        resultData[2 * i + 1] = resultArray[i].y();
    }
    resultData -= 1;
    resultData[0] = static_cast<KFloat>(size);
    return (KReturnArray<KFloat>) { resultData, length, [](auto* ref) { delete[] ref; } };
}
KOALA_INTEROP_5(Path_ConvertConicToQuads, KReturnArray<KFloat>, KFloat*, KFloat*, KFloat*, KFloat, KInt)

KBoolean impl_Path_IsRect(KNativePointer pathPtr, KFloat resultArray[4]) {
    SkRect rect;
    if (graphics_ptr<SkPath>(pathPtr)->isRect(&rect)) {
        graphics::Rect::copyToInterop(rect, resultArray);
        return true;
    } else {
        return false;
    }
}
KOALA_INTEROP_2(Path_IsRect, KBoolean, KNativePointer, KFloat*)

void impl_Path_AddRect(KNativePointer pathPtr, KFloat rect[4], KInt dirInt, KInt start) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.addRect({rect[0], rect[1], rect[2], rect[3]}, static_cast<SkPathDirection>(dirInt), start); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_V4(Path_AddRect, KNativePointer, KFloat*, KInt, KInt)

void impl_Path_AddOval(KNativePointer pathPtr, KFloat rect[4], KInt dirInt, KInt start) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.addOval({rect[0], rect[1], rect[2], rect[3]}, static_cast<SkPathDirection>(dirInt), start); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_V4(Path_AddOval, KNativePointer, KFloat*, KInt, KInt)

void impl_Path_AddCircle(KNativePointer pathPtr, KFloat x, KFloat y, KFloat r, KInt dirInt) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.addCircle(x, y, r, static_cast<SkPathDirection>(dirInt)); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V5(Path_AddCircle, KNativePointer, KFloat, KFloat, KFloat, KInt)

void impl_Path_AddArc(KNativePointer pathPtr, KFloat rect[4],
                                KFloat startAngle, KFloat sweepAngle) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.addArc({rect[0], rect[1], rect[2], rect[3]}, startAngle, sweepAngle); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_V4(Path_AddArc, KNativePointer, KFloat*, KFloat, KFloat)

void impl_Path_AddRRect(KNativePointer pathPtr, KFloat rrectData[12], KInt dirInt, KInt start) {
    auto rrect = graphics::RRect::toSkRRect(rrectData[0], rrectData[1], rrectData[2], rrectData[3], rrectData + 4, 8);
    auto dir = static_cast<SkPathDirection>(dirInt);
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.addRRect(rrect, dir, start); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_V4(Path_AddRRect, KNativePointer, KFloat*, KInt, KInt)

void impl_Path_AddPoly(KNativePointer pathPtr, KFloat* coords, KBoolean close) {
    KInt count = static_cast<KInt>(coords[0]);
    SkPoint* points = new SkPoint[count];
    coords += 1;
    for (int i = 0; i < count; i++) {
        points[i].fX = coords[2 * i];
        points[i].fY = coords[2 * i + 1];
    }
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.addPolygon(SkSpan<const SkPoint>{points, static_cast<size_t>(count)}, close); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
    delete[] points;
}
KOALA_INTEROP_V3(Path_AddPoly, KNativePointer, KFloat*, KBoolean)

void impl_Path_AddPath(KNativePointer pathPtr, KNativePointer srcPtr, KBoolean extend) {
    auto mode = extend ? SkPath::AddPathMode::kExtend_AddPathMode : SkPath::AddPathMode::kAppend_AddPathMode;
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.addPath(graphics_ref<SkPath>(srcPtr), mode); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V3(Path_AddPath, KNativePointer, KNativePointer, KBoolean)

void impl_Path_AddPathOffset(KNativePointer pathPtr, KNativePointer srcPtr, KFloat dx, KFloat dy, KBoolean extend) {
    auto mode = extend ? SkPath::AddPathMode::kExtend_AddPathMode : SkPath::AddPathMode::kAppend_AddPathMode;
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.addPath(graphics_ref<SkPath>(srcPtr), dx, dy, mode); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V5(Path_AddPathOffset, KNativePointer, KNativePointer, KFloat, KFloat, KBoolean)

void impl_Path_AddPathTransform(KNativePointer pathPtr, KNativePointer srcPtr, KFloat matrixArr[9], KBoolean extend) {
    auto matrix = graphicsMatrix(matrixArr);
    auto mode = extend ? SkPath::AddPathMode::kExtend_AddPathMode : SkPath::AddPathMode::kAppend_AddPathMode;
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.addPath(graphics_ref<SkPath>(srcPtr), *matrix, mode); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_V4(Path_AddPathTransform, KNativePointer, KNativePointer, KFloat*, KBoolean)

void impl_Path_ReverseAddPath(KNativePointer pathPtr, KNativePointer srcPtr) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.addPath(graphics_ref<SkPath>(srcPtr)); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_DIRECT_V2(Path_ReverseAddPath, KNativePointer, KNativePointer)

void impl_Path_Offset(KNativePointer pathPtr, KFloat dx, KFloat dy, KNativePointer dstPtr) {
    SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr));
    _b.offset(dx, dy);
    *graphics_ptr<SkPath>(dstPtr) = _b.detach();
}
KOALA_INTEROP_DIRECT_V4(Path_Offset, KNativePointer, KFloat, KFloat, KNativePointer)

void impl_Path_Transform(KNativePointer pathPtr, KFloat matrixArr[9], KNativePointer dstPtr, KBoolean pcBool) {
    auto matrix = graphicsMatrix(matrixArr);
    (void)pcBool; // SkApplyPerspectiveClip removed in m152
    *graphics_ptr<SkPath>(dstPtr) = graphics_ptr<SkPath>(pathPtr)->makeTransform(*matrix);
}
KOALA_INTEROP_V4(Path_Transform, KNativePointer, KFloat*, KNativePointer, KBoolean)

KBoolean impl_Path_GetLastPoint(KNativePointer pathPtr, KFloat resultArray[2]) {
    SkPoint result;
    if (graphics_ptr<SkPath>(pathPtr)->getLastPt(&result)) {
        graphics::Point::copyToInterop(result, resultArray);
        return true;
    } else {
        return false;
    }
}
KOALA_INTEROP_2(Path_GetLastPoint, KBoolean, KNativePointer, KFloat*)

void impl_Path_SetLastPoint(KNativePointer pathPtr, KFloat point[2]) {
    { SkPathBuilder _b(*graphics_ptr<SkPath>(pathPtr)); _b.setLastPt(point[0], point[1]); *graphics_ptr<SkPath>(pathPtr) = _b.detach(); }
}
KOALA_INTEROP_V2(Path_SetLastPoint, KNativePointer, KFloat*)

KInt impl_Path_GetSegmentMasks(KNativePointer pathPtr) {
    return graphics_ptr<SkPath>(pathPtr)->getSegmentMasks();
}
KOALA_INTEROP_DIRECT_1(Path_GetSegmentMasks, KInt, KNativePointer)

KBoolean impl_Path_Contains(KNativePointer pathPtr, KFloat x, KFloat y) {
    return graphics_ptr<SkPath>(pathPtr)->contains(x, y);
}
KOALA_INTEROP_DIRECT_3(Path_Contains, KBoolean, KNativePointer, KFloat, KFloat)

void impl_Path_Dump(KNativePointer pathPtr) {
    graphics_ptr<SkPath>(pathPtr)->dump();
}
KOALA_INTEROP_DIRECT_V1(Path_Dump, KNativePointer)

void impl_Path_DumpHex(KNativePointer pathPtr) {
    graphics_ptr<SkPath>(pathPtr)->dumpHex();
}
KOALA_INTEROP_DIRECT_V1(Path_DumpHex, KNativePointer)

KInteropBuffer impl_Path_SerializeToBytes(KNativePointer pathPtr) {
    auto* path = graphics_ptr<SkPath>(pathPtr);
    size_t count = path->writeToMemory(nullptr);
    auto* memory = new char[count];
    path->writeToMemory(memory);
    // leak, fix me
    return (KInteropBuffer) { static_cast<KLong>(count), memory, 0, nullptr };
}
KOALA_INTEROP_1(Path_SerializeToBytes, KInteropBuffer, KNativePointer)

KNativePointer impl_Path_MakeCombining(KNativePointer aPtr, KNativePointer bPtr, KInt jop) {
    SkPathOp op = static_cast<SkPathOp>(jop);
    auto res = std::make_unique<SkPath>();
    if (Op(graphics_ref<SkPath>(aPtr), graphics_ref<SkPath>(bPtr), op, res.get()))
        return graphics_register_ptr(res.release());
    else
        return nullptr;
}
KOALA_INTEROP_DIRECT_3(Path_MakeCombining, KNativePointer, KNativePointer, KNativePointer, KInt)

KNativePointer impl_Path_MakeFromBytes(KInteropBuffer bytesArray) {
    auto _path = SkPath::ReadFromMemory(bytesArray.data, bytesArray.length);
    if (_path) {
        return graphics_register_ptr(new SkPath(std::move(*_path)));
    } else {
        return nullptr;
    }
}
KOALA_INTEROP_1(Path_MakeFromBytes, KNativePointer, KInteropBuffer)

KInt impl_Path_GetGenerationId(KNativePointer pathPtr) {
    return graphics_ptr<SkPath>(pathPtr)->getGenerationID();
}
KOALA_INTEROP_DIRECT_1(Path_GetGenerationId, KInt, KNativePointer)

KBoolean impl_Path_GetValid(KNativePointer pathPtr) {
    // A null path is what MakeFromSVGString returns on a parse failure — report
    // it as invalid instead of dereferencing nullptr (which aborts the process).
    if (pathPtr == nullptr) return false;
    return graphics_ptr<SkPath>(pathPtr)->isValid();
}
KOALA_INTEROP_DIRECT_1(Path_GetValid, KBoolean, KNativePointer)
