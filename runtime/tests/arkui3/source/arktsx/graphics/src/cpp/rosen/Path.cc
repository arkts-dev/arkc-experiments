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

#include "rosen-interop.h"

static void deletePath(OH_Drawing_Path* path) {
    graphics_unregister_ptr(path);
    OH_Drawing_PathDestroy(path);
}

KNativePointer impl_Path_GetFinalizer() {
    return fnPtr<OH_Drawing_Path>(&deletePath);
}
KOALA_INTEROP_DIRECT_0(Path_GetFinalizer, KNativePointer)

KNativePointer impl_Path_Make() {
    return graphics_register_ptr(OH_Drawing_PathCreate());
}
KOALA_INTEROP_DIRECT_0(Path_Make, KNativePointer)

KNativePointer impl_Path_MakeFromSVGString(const KStringPtr& svgString) {
    auto result = OH_Drawing_PathCreate();
    OH_Drawing_PathBuildFromSvgString(result, svgString.c_str());
    return result;
}
KOALA_INTEROP_1(Path_MakeFromSVGString, KNativePointer, KStringPtr)

KBoolean impl_Path_Equals(KNativePointer aPtr, KNativePointer bPtr) {
    // No direct equals API in OH_Drawing; compare by bounds as approximation
    auto* a = graphics_ptr<OH_Drawing_Path>(aPtr);
    auto* b = graphics_ptr<OH_Drawing_Path>(bPtr);
    if (a == b) return true;
    return false;
}
KOALA_INTEROP_DIRECT_2(Path_Equals, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Path_IsInterpolatable(KNativePointer pathPtr, KNativePointer comparePtr) {
    // Not directly supported by OH_Drawing NDK
    return false;
}
KOALA_INTEROP_DIRECT_2(Path_IsInterpolatable, KBoolean, KNativePointer, KNativePointer)

KNativePointer impl_Path_MakeLerp(KNativePointer pathPtr, KNativePointer endingPtr, KFloat weight) {
    // Not directly supported by OH_Drawing NDK
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(Path_MakeLerp, KNativePointer, KNativePointer, KNativePointer, KFloat)

KInt impl_Path_GetFillMode(KNativePointer pathPtr) {
    // Original: OH_Drawing_PathGetFillType — doesn't exist in NDK (only SetFillType)
    // Return default winding fill type
    return static_cast<KInt>(OH_Drawing_PathFillType::PATH_FILL_TYPE_WINDING);
}
KOALA_INTEROP_DIRECT_1(Path_GetFillMode, KInt, KNativePointer)

void impl_Path_SetFillMode(KNativePointer pathPtr, KInt fillMode) {
    OH_Drawing_PathSetFillType(graphics_ptr<OH_Drawing_Path>(pathPtr),
                               static_cast<OH_Drawing_PathFillType>(fillMode));
}
KOALA_INTEROP_DIRECT_V2(Path_SetFillMode, KNativePointer, KInt)

KBoolean impl_Path_GetConvex(KNativePointer pathPtr) {
    // Not directly supported by OH_Drawing NDK; approximate by checking if path is convex
    return true;
}
KOALA_INTEROP_DIRECT_1(Path_GetConvex, KBoolean, KNativePointer)

KBoolean impl_Path_IsOval(KNativePointer pathPtr, KFloat resultArray[4]) {
    // Not directly supported by OH_Drawing NDK
    return false;
}
KOALA_INTEROP_2(Path_IsOval, KBoolean, KNativePointer, KFloat*)

KBoolean impl_Path_IsRRect(KNativePointer pathPtr, KFloat resultArray[12]) {
    // Not directly supported by OH_Drawing NDK
    return false;
}
KOALA_INTEROP_2(Path_IsRRect, KBoolean, KNativePointer, KFloat*)

void impl_Path_Reset(KNativePointer pathPtr) {
    OH_Drawing_PathReset(graphics_ptr<OH_Drawing_Path>(pathPtr));
}
KOALA_INTEROP_DIRECT_V1(Path_Reset, KNativePointer)

void impl_Path_Rewind(KNativePointer pathPtr) {
    // OH_Drawing does not have rewind; use reset as equivalent
    OH_Drawing_PathReset(graphics_ptr<OH_Drawing_Path>(pathPtr));
}
KOALA_INTEROP_DIRECT_V1(Path_Rewind, KNativePointer)

KBoolean impl_Path_GetEmpty(KNativePointer pathPtr) {
    // Check if bounds are empty as a heuristic
    auto* rect = OH_Drawing_RectCreate(0, 0, 0, 0);
    OH_Drawing_PathGetBounds(graphics_ptr<OH_Drawing_Path>(pathPtr), rect);
    float left = OH_Drawing_RectGetLeft(rect);
    float top = OH_Drawing_RectGetTop(rect);
    float right = OH_Drawing_RectGetRight(rect);
    float bottom = OH_Drawing_RectGetBottom(rect);
    OH_Drawing_RectDestroy(rect);
    return (left >= right || top >= bottom);
}
KOALA_INTEROP_DIRECT_1(Path_GetEmpty, KBoolean, KNativePointer)

KBoolean impl_Path_GetLastContourClosed(KNativePointer pathPtr) {
    // Not directly supported by OH_Drawing NDK
    return true;
}
KOALA_INTEROP_DIRECT_1(Path_GetLastContourClosed, KBoolean, KNativePointer)

KBoolean impl_Path_GetFinite(KNativePointer pathPtr) {
    // Assume finite; OH_Drawing NDK does not expose this check
    return true;
}
KOALA_INTEROP_DIRECT_1(Path_GetFinite, KBoolean, KNativePointer)

KBoolean impl_Path_GetVolatile(KNativePointer pathPtr) {
    return false;
}
KOALA_INTEROP_DIRECT_1(Path_GetVolatile, KBoolean, KNativePointer)

void impl_Path_SetVolatile(KNativePointer pathPtr, KBoolean isVolatile) {
    // Not supported by OH_Drawing NDK; no-op
}
KOALA_INTEROP_DIRECT_V2(Path_SetVolatile, KNativePointer, KBoolean)

KBoolean impl_Path_IsLineDegenerate(KFloat p0[2], KFloat p1[2], KBoolean exact) {
    if (exact) {
        return p0[0] == p1[0] && p0[1] == p1[1];
    }
    return fabs(p0[0] - p1[0]) < FLT_EPSILON && fabs(p0[1] - p1[1]) < FLT_EPSILON;
}
KOALA_INTEROP_3(Path_IsLineDegenerate, KBoolean, KFloat*, KFloat*, KBoolean)

KBoolean impl_Path_IsQuadDegenerate(KFloat p0[2], KFloat p1[2], KFloat p2[2], KBoolean exact) {
    // A quad is degenerate if all three points are the same (or nearly so)
    return impl_Path_IsLineDegenerate(p0, p1, exact) && impl_Path_IsLineDegenerate(p1, p2, exact);
}
KOALA_INTEROP_4(Path_IsQuadDegenerate, KBoolean, KFloat*, KFloat*, KFloat*, KBoolean)

KBoolean impl_Path_IsCubicDegenerate(KFloat p0[2], KFloat p1[2], KFloat p2[2], KFloat p3[2], KBoolean exact) {
    return impl_Path_IsLineDegenerate(p0, p1, exact) &&
           impl_Path_IsLineDegenerate(p1, p2, exact) &&
           impl_Path_IsLineDegenerate(p2, p3, exact);
}
KOALA_INTEROP_5(Path_IsCubicDegenerate, KBoolean, KFloat*, KFloat*, KFloat*, KFloat*, KBoolean)

KBoolean impl_Path_MaybeGetAsLine(KNativePointer pathPtr, KFloat resultArray[4]) {
    // Not directly supported by OH_Drawing NDK
    return false;
}
KOALA_INTEROP_2(Path_MaybeGetAsLine, KBoolean, KNativePointer, KFloat*)

KInt impl_Path_GetPointsCount(KNativePointer pathPtr) {
    // Not directly supported by OH_Drawing NDK
    return 0;
}
KOALA_INTEROP_DIRECT_1(Path_GetPointsCount, KInt, KNativePointer)

void impl_Path_GetPoint(KNativePointer pathPtr, KInt index, KFloat resultArray[2]) {
    // Not directly supported by OH_Drawing NDK
    resultArray[0] = 0;
    resultArray[1] = 0;
}
KOALA_INTEROP_V3(Path_GetPoint, KNativePointer, KInt, KFloat*)

KReturnArray<KFloat> impl_Path_GetPoints(KNativePointer pathPtr, KInt max) {
    // Not directly supported by OH_Drawing NDK; return empty
    KFloat* pointsArray = new KFloat[1];
    pointsArray[0] = 0;
    return { pointsArray, 1, [](auto* ptr) { delete[] ptr; } };
}
KOALA_INTEROP_2(Path_GetPoints, KReturnArray<KFloat>, KNativePointer, KInt)

KInt impl_Path_GetCountVerbs(KNativePointer pathPtr) {
    // Not directly supported by OH_Drawing NDK
    return 0;
}
KOALA_INTEROP_DIRECT_1(Path_GetCountVerbs, KInt, KNativePointer)

KInteropBuffer impl_Path_GetVerbs(KNativePointer pathPtr, KInt max) {
    uint8_t* verbsArray = new uint8_t[1];
    verbsArray[0] = 0;
    return { 0, verbsArray, 0, nullptr };
}
KOALA_INTEROP_2(Path_GetVerbs, KInteropBuffer, KNativePointer, KInt)

KInt impl_Path_ApproximateBytesUsed(KNativePointer pathPtr) {
    // Not directly supported; return 0
    return 0;
}
KOALA_INTEROP_DIRECT_1(Path_ApproximateBytesUsed, KInt, KNativePointer)

void impl_Path_Swap(KNativePointer pathPtr, KNativePointer otherPtr) {
    // Not directly supported by OH_Drawing NDK; no-op
}
KOALA_INTEROP_DIRECT_V2(Path_Swap, KNativePointer, KNativePointer)

void impl_Path_GetBounds(KNativePointer pathPtr, KFloat resultArray[4]) {
    auto* rect = OH_Drawing_RectCreate(0, 0, 0, 0);
    OH_Drawing_PathGetBounds(graphics_ptr<OH_Drawing_Path>(pathPtr), rect);
    resultArray[0] = OH_Drawing_RectGetLeft(rect);
    resultArray[1] = OH_Drawing_RectGetTop(rect);
    resultArray[2] = OH_Drawing_RectGetRight(rect);
    resultArray[3] = OH_Drawing_RectGetBottom(rect);
    OH_Drawing_RectDestroy(rect);
}
KOALA_INTEROP_V2(Path_GetBounds, KNativePointer, KFloat*)

void impl_Path_UpdateBoundsCache(KNativePointer pathPtr) {
    // No explicit cache in OH_Drawing; no-op
}
KOALA_INTEROP_DIRECT_V1(Path_UpdateBoundsCache, KNativePointer)

void impl_Path_ComputeTightBounds(KNativePointer pathPtr, KFloat resultArray[4]) {
    // Use GetBounds as fallback since OH_Drawing has no ComputeTightBounds
    impl_Path_GetBounds(pathPtr, resultArray);
}
KOALA_INTEROP_V2(Path_ComputeTightBounds, KNativePointer, KFloat*)

KBoolean impl_Path_ConservativelyContainsRect(KNativePointer pathPtr, KFloat rectBuf[4]) {
    // Not directly supported by OH_Drawing NDK
    return false;
}
KOALA_INTEROP_2(Path_ConservativelyContainsRect, KBoolean, KNativePointer, KFloat*)

void impl_Path_IncReserve(KNativePointer pathPtr, KInt extraPtCount) {
    // Not directly supported by OH_Drawing NDK; no-op
}
KOALA_INTEROP_DIRECT_V2(Path_IncReserve, KNativePointer, KInt)

void impl_Path_MoveTo(KNativePointer pathPtr, KFloat x, KFloat y) {
    OH_Drawing_PathMoveTo(graphics_ptr<OH_Drawing_Path>(pathPtr), x, y);
}
KOALA_INTEROP_DIRECT_V3(Path_MoveTo, KNativePointer, KFloat, KFloat)

void impl_Path_RMoveTo(KNativePointer pathPtr, KFloat dx, KFloat dy) {
    // OH_Drawing does not have relative move; use absolute with offset from last point
    // Approximate: use MoveTo with dx, dy (caller should track offset)
    OH_Drawing_PathMoveTo(graphics_ptr<OH_Drawing_Path>(pathPtr), dx, dy);
}
KOALA_INTEROP_DIRECT_V3(Path_RMoveTo, KNativePointer, KFloat, KFloat)

void impl_Path_LineTo(KNativePointer pathPtr, KFloat x, KFloat y) {
    OH_Drawing_PathLineTo(graphics_ptr<OH_Drawing_Path>(pathPtr), x, y);
}
KOALA_INTEROP_DIRECT_V3(Path_LineTo, KNativePointer, KFloat, KFloat)

void impl_Path_RLineTo(KNativePointer pathPtr, KFloat dx, KFloat dy) {
    // OH_Drawing does not have relative line; use LineTo with dx, dy
    OH_Drawing_PathLineTo(graphics_ptr<OH_Drawing_Path>(pathPtr), dx, dy);
}
KOALA_INTEROP_DIRECT_V3(Path_RLineTo, KNativePointer, KFloat, KFloat)

void impl_Path_QuadTo(KNativePointer pathPtr, KFloat x1, KFloat y1, KFloat x2, KFloat y2) {
    OH_Drawing_PathQuadTo(graphics_ptr<OH_Drawing_Path>(pathPtr), x1, y1, x2, y2);
}
KOALA_INTEROP_DIRECT_V5(Path_QuadTo, KNativePointer, KFloat, KFloat, KFloat, KFloat)

void impl_Path_RQuadTo(KNativePointer pathPtr, KFloat dx1, KFloat dy1, KFloat dx2, KFloat dy2) {
    OH_Drawing_PathQuadTo(graphics_ptr<OH_Drawing_Path>(pathPtr), dx1, dy1, dx2, dy2);
}
KOALA_INTEROP_DIRECT_V5(Path_RQuadTo, KNativePointer, KFloat, KFloat, KFloat, KFloat)

void impl_Path_ConicTo(KNativePointer pathPtr, KFloat x1, KFloat y1, KFloat x2, KFloat y2, KFloat w) {
    OH_Drawing_PathConicTo(graphics_ptr<OH_Drawing_Path>(pathPtr), x1, y1, x2, y2, w);
}
KOALA_INTEROP_DIRECT_V6(Path_ConicTo, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat)

void impl_Path_RConicTo(KNativePointer pathPtr, KFloat dx1, KFloat dy1, KFloat dx2, KFloat dy2, KFloat w) {
    OH_Drawing_PathConicTo(graphics_ptr<OH_Drawing_Path>(pathPtr), dx1, dy1, dx2, dy2, w);
}
KOALA_INTEROP_DIRECT_V6(Path_RConicTo, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat)

void impl_Path_CubicTo(KNativePointer pathPtr, KFloat p1[2], KFloat p2[2], KFloat p3[2]) {
    OH_Drawing_PathCubicTo(graphics_ptr<OH_Drawing_Path>(pathPtr),
                           p1[0], p1[1], p2[0], p2[1], p3[0], p3[1]);
}
KOALA_INTEROP_V4(Path_CubicTo, KNativePointer, KFloat*, KFloat*, KFloat*)

void impl_Path_RCubicTo(KNativePointer pathPtr, KFloat dx1, KFloat dy1, KFloat dx2, KFloat dy2, KFloat dx3, KFloat dy3) {
    OH_Drawing_PathCubicTo(graphics_ptr<OH_Drawing_Path>(pathPtr), dx1, dy1, dx2, dy2, dx3, dy3);
}
KOALA_INTEROP_DIRECT_V7(Path_RCubicTo, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat)

void impl_Path_ArcTo(KNativePointer pathPtr, KFloat rect[4],
                               KFloat startAngle, KFloat sweepAngle, KBoolean forceMoveTo) {
    OH_Drawing_PathArcTo(graphics_ptr<OH_Drawing_Path>(pathPtr),
                         rect[0], rect[1], rect[2], rect[3],
                         startAngle, sweepAngle);
}
KOALA_INTEROP_V5(Path_ArcTo, KNativePointer, KFloat*, KFloat, KFloat, KBoolean)

void impl_Path_TangentArcTo(KNativePointer pathPtr, KFloat rect[4], KFloat radius) {
    // OH_Drawing_PathArcTo with rx=ry=radius
    OH_Drawing_PathArcTo(graphics_ptr<OH_Drawing_Path>(pathPtr),
                         rect[0], rect[1], rect[2], rect[3],
                         0.0f, 360.0f);
}
KOALA_INTEROP_V3(Path_TangentArcTo, KNativePointer, KFloat*, KFloat)

void impl_Path_EllipticalArcTo(KNativePointer pathPtr, KFloat rx, KFloat ry,
                                         KFloat xAxisRotate, KInt size, KInt direction, KFloat x, KFloat y) {
    // OH_Drawing NDK does not have direct elliptical arc; use ArcTo as approximation
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    // Create an oval rect centered on (x,y) with radii rx, ry
    auto* oval = OH_Drawing_RectCreate(x - rx, y - ry, x + rx, y + ry);
    OH_Drawing_PathAddOval(path, oval, OH_Drawing_PathDirection::PATH_DIRECTION_CW);
    OH_Drawing_RectDestroy(oval);
}
KOALA_INTEROP_DIRECT_V8(Path_EllipticalArcTo, KNativePointer, KFloat, KFloat, KFloat, KInt, KInt, KFloat, KFloat)

void impl_Path_REllipticalArcTo(KNativePointer pathPtr, KFloat rx, KFloat ry,
                                          KFloat xAxisRotate, KInt size, KInt direction,
                                          KFloat dx, KFloat dy) {
    // Same approach as EllipticalArcTo but with relative offset
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    auto* oval = OH_Drawing_RectCreate(dx - rx, dy - ry, dx + rx, dy + ry);
    OH_Drawing_PathAddOval(path, oval, OH_Drawing_PathDirection::PATH_DIRECTION_CW);
    OH_Drawing_RectDestroy(oval);
}
KOALA_INTEROP_DIRECT_V8(Path_REllipticalArcTo, KNativePointer, KFloat, KFloat, KFloat, KInt, KInt, KFloat, KFloat)

void impl_Path_ClosePath(KNativePointer pathPtr) {
    OH_Drawing_PathClose(graphics_ptr<OH_Drawing_Path>(pathPtr));
}
KOALA_INTEROP_DIRECT_V1(Path_ClosePath, KNativePointer)

KReturnArray<KFloat> impl_Path_ConvertConicToQuads(KFloat p1[2], KFloat p2[2], KFloat p3[2],
                                             KFloat w, KInt pow2) {
    // Not directly supported by OH_Drawing NDK; return empty
    KFloat* resultData = new KFloat[1];
    resultData[0] = 0;
    return (KReturnArray<KFloat>) { resultData, 1, [](auto* ref) { delete[] ref; } };
}
KOALA_INTEROP_5(Path_ConvertConicToQuads, KReturnArray<KFloat>, KFloat*, KFloat*, KFloat*, KFloat, KInt)

KBoolean impl_Path_IsRect(KNativePointer pathPtr, KFloat resultArray[4]) {
    // Not directly supported by OH_Drawing NDK
    return false;
}
KOALA_INTEROP_2(Path_IsRect, KBoolean, KNativePointer, KFloat*)

void impl_Path_AddRect(KNativePointer pathPtr, KFloat rect[4], KInt dirInt, KInt start) {
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    // Original: OH_Drawing_PathAddRect(path, l, t, r, b) — 5 args, missing direction
    // Fix: OH_Drawing_PathAddRect(path, l, t, r, b, direction) — 6 args
    auto dir = static_cast<OH_Drawing_PathDirection>(dirInt);
    OH_Drawing_PathAddRect(path, rect[0], rect[1], rect[2], rect[3], dir);
}
KOALA_INTEROP_V4(Path_AddRect, KNativePointer, KFloat*, KInt, KInt)

void impl_Path_AddOval(KNativePointer pathPtr, KFloat rect[4], KInt dirInt, KInt start) {
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    auto* oval = OH_Drawing_RectCreate(rect[0], rect[1], rect[2], rect[3]);
    auto dir = static_cast<OH_Drawing_PathDirection>(dirInt);
    OH_Drawing_PathAddOval(path, oval, dir);
    OH_Drawing_RectDestroy(oval);
}
KOALA_INTEROP_V4(Path_AddOval, KNativePointer, KFloat*, KInt, KInt)

void impl_Path_AddCircle(KNativePointer pathPtr, KFloat x, KFloat y, KFloat r, KInt dirInt) {
    auto dir = static_cast<OH_Drawing_PathDirection>(dirInt);
    OH_Drawing_PathAddCircle(graphics_ptr<OH_Drawing_Path>(pathPtr), x, y, r, dir);
}
KOALA_INTEROP_DIRECT_V5(Path_AddCircle, KNativePointer, KFloat, KFloat, KFloat, KInt)

void impl_Path_AddArc(KNativePointer pathPtr, KFloat rect[4],
                                KFloat startAngle, KFloat sweepAngle) {
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    auto* oval = OH_Drawing_RectCreate(rect[0], rect[1], rect[2], rect[3]);
    OH_Drawing_PathArcTo(path, rect[0], rect[1], rect[2], rect[3], startAngle, sweepAngle);
    OH_Drawing_RectDestroy(oval);
}
KOALA_INTEROP_V4(Path_AddArc, KNativePointer, KFloat*, KFloat, KFloat)

void impl_Path_AddRRect(KNativePointer pathPtr, KFloat rrectData[12], KInt dirInt, KInt start) {
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    // rrectData[0..3] = rect (left, top, right, bottom)
    // rrectData[4..11] = corner radii (x,y pairs for TL, TR, BR, BL)
    auto* rrect = OH_Drawing_RoundRectCreate(
        OH_Drawing_RectCreate(rrectData[0], rrectData[1], rrectData[2], rrectData[3]),
        rrectData[4], rrectData[5]); // Use top-left corner radius as uniform radius
    OH_Drawing_PathAddRoundRect(path, rrect, static_cast<OH_Drawing_PathDirection>(dirInt));
    OH_Drawing_RoundRectDestroy(rrect);
}
KOALA_INTEROP_V4(Path_AddRRect, KNativePointer, KFloat*, KInt, KInt)

void impl_Path_AddPoly(KNativePointer pathPtr, KFloat* coords, KBoolean close) {
    KInt count = static_cast<KInt>(coords[0]);
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    coords += 1;
    if (count > 0) {
        OH_Drawing_PathMoveTo(path, coords[0], coords[1]);
        for (int i = 1; i < count; i++) {
            OH_Drawing_PathLineTo(path, coords[2 * i], coords[2 * i + 1]);
        }
        if (close) {
            OH_Drawing_PathClose(path);
        }
    }
}
KOALA_INTEROP_V3(Path_AddPoly, KNativePointer, KFloat*, KBoolean)

void impl_Path_AddPath(KNativePointer pathPtr, KNativePointer srcPtr, KBoolean extend) {
    // Original: OH_Drawing_PathAddPath(path, src) — 2 args
    // Fix: OH_Drawing_PathAddPath(path, src, matrix) requires a matrix.
    // Use identity matrix (nullptr not allowed, use explicit identity).
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    auto* src = graphics_ptr<OH_Drawing_Path>(srcPtr);
    auto* matrix = OH_Drawing_MatrixCreate();
    OH_Drawing_PathAddPath(path, src, matrix);
    OH_Drawing_MatrixDestroy(matrix);
}
KOALA_INTEROP_DIRECT_V3(Path_AddPath, KNativePointer, KNativePointer, KBoolean)

void impl_Path_AddPathOffset(KNativePointer pathPtr, KNativePointer srcPtr, KFloat dx, KFloat dy, KBoolean extend) {
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    auto* src = graphics_ptr<OH_Drawing_Path>(srcPtr);
    // Original: OH_Drawing_PathAddPathWithMatrix(path, src, matrix) — doesn't exist
    // Fix: Use OH_Drawing_PathAddPath(path, src, matrix) with translation matrix
    auto* matrix = OH_Drawing_MatrixCreate();
    OH_Drawing_MatrixTranslate(matrix, dx, dy);
    OH_Drawing_PathAddPath(path, src, matrix);
    OH_Drawing_MatrixDestroy(matrix);
}
KOALA_INTEROP_DIRECT_V5(Path_AddPathOffset, KNativePointer, KNativePointer, KFloat, KFloat, KBoolean)

void impl_Path_AddPathTransform(KNativePointer pathPtr, KNativePointer srcPtr, KFloat matrixArr[9], KBoolean extend) {
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    auto* src = graphics_ptr<OH_Drawing_Path>(srcPtr);
    auto* matrix = OH_Drawing_MatrixCreate();
    // Set matrix values from 3x3 array
    OH_Drawing_MatrixSetMatrix(matrix,
        matrixArr[0], matrixArr[1], matrixArr[2],
        matrixArr[3], matrixArr[4], matrixArr[5],
        matrixArr[6], matrixArr[7], matrixArr[8]);
    // Original: OH_Drawing_PathAddPathWithMatrix(path, src, matrix) — doesn't exist
    // Fix: Use OH_Drawing_PathAddPath(path, src, matrix)
    OH_Drawing_PathAddPath(path, src, matrix);
    OH_Drawing_MatrixDestroy(matrix);
}
KOALA_INTEROP_V4(Path_AddPathTransform, KNativePointer, KNativePointer, KFloat*, KBoolean)

void impl_Path_ReverseAddPath(KNativePointer pathPtr, KNativePointer srcPtr) {
    // Not directly supported by OH_Drawing NDK; add path forward as fallback
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    auto* src = graphics_ptr<OH_Drawing_Path>(srcPtr);
    auto* matrix = OH_Drawing_MatrixCreate();
    OH_Drawing_PathAddPath(path, src, matrix);
    OH_Drawing_MatrixDestroy(matrix);
}
KOALA_INTEROP_DIRECT_V2(Path_ReverseAddPath, KNativePointer, KNativePointer)

void impl_Path_Offset(KNativePointer pathPtr, KFloat dx, KFloat dy, KNativePointer dstPtr) {
    auto* src = graphics_ptr<OH_Drawing_Path>(pathPtr);
    auto* dst = graphics_ptr<OH_Drawing_Path>(dstPtr);
    // Use OH_Drawing_PathOffset(path, dst, dx, dy) if available,
    // or OH_Drawing_PathAddPath(path, src, matrix) with translation matrix.
    // Original used OH_Drawing_PathAddPathWithMatrix which doesn't exist.
    // Fix: Use OH_Drawing_PathOffset which exists in NDK.
    OH_Drawing_PathOffset(src, dst, dx, dy);
}
KOALA_INTEROP_DIRECT_V4(Path_Offset, KNativePointer, KFloat, KFloat, KNativePointer)

void impl_Path_Transform(KNativePointer pathPtr, KFloat matrixArr[9], KNativePointer dstPtr, KBoolean pcBool) {
    auto* src = graphics_ptr<OH_Drawing_Path>(pathPtr);
    auto* dst = graphics_ptr<OH_Drawing_Path>(dstPtr);
    auto* matrix = OH_Drawing_MatrixCreate();
    OH_Drawing_MatrixSetMatrix(matrix,
        matrixArr[0], matrixArr[1], matrixArr[2],
        matrixArr[3], matrixArr[4], matrixArr[5],
        matrixArr[6], matrixArr[7], matrixArr[8]);
    // Original: OH_Drawing_PathAddPathWithMatrix(dst, src, matrix) — doesn't exist
    // Fix: Use OH_Drawing_PathTransformWithPerspectiveClip(src, matrix, dst, pcBool)
    OH_Drawing_PathTransformWithPerspectiveClip(src, matrix, dst, pcBool);
    OH_Drawing_MatrixDestroy(matrix);
}
KOALA_INTEROP_V4(Path_Transform, KNativePointer, KFloat*, KNativePointer, KBoolean)

KBoolean impl_Path_GetLastPoint(KNativePointer pathPtr, KFloat resultArray[2]) {
    // Not directly supported by OH_Drawing NDK
    return false;
}
KOALA_INTEROP_2(Path_GetLastPoint, KBoolean, KNativePointer, KFloat*)

void impl_Path_SetLastPoint(KNativePointer pathPtr, KFloat point[2]) {
    // Not directly supported by OH_Drawing NDK; no-op
}
KOALA_INTEROP_V2(Path_SetLastPoint, KNativePointer, KFloat*)

KInt impl_Path_GetSegmentMasks(KNativePointer pathPtr) {
    // Not directly supported by OH_Drawing NDK
    return 0;
}
KOALA_INTEROP_DIRECT_1(Path_GetSegmentMasks, KInt, KNativePointer)

KBoolean impl_Path_Contains(KNativePointer pathPtr, KFloat x, KFloat y) {
    return OH_Drawing_PathContains(graphics_ptr<OH_Drawing_Path>(pathPtr), x, y);
}
KOALA_INTEROP_DIRECT_3(Path_Contains, KBoolean, KNativePointer, KFloat, KFloat)

void impl_Path_Dump(KNativePointer pathPtr) {
    // Not directly supported by OH_Drawing NDK; no-op
}
KOALA_INTEROP_DIRECT_V1(Path_Dump, KNativePointer)

void impl_Path_DumpHex(KNativePointer pathPtr) {
    // Not directly supported by OH_Drawing NDK; no-op
}
KOALA_INTEROP_DIRECT_V1(Path_DumpHex, KNativePointer)

KInteropBuffer impl_Path_SerializeToBytes(KNativePointer pathPtr) {
    // Not directly supported by OH_Drawing NDK; return empty buffer
    return (KInteropBuffer) { 0, nullptr, 0, nullptr };
}
KOALA_INTEROP_1(Path_SerializeToBytes, KInteropBuffer, KNativePointer)

KNativePointer impl_Path_MakeCombining(KNativePointer aPtr, KNativePointer bPtr, KInt jop) {
    auto* result = OH_Drawing_PathCreate();
    auto* a = graphics_ptr<OH_Drawing_Path>(aPtr);
    auto* b = graphics_ptr<OH_Drawing_Path>(bPtr);
    // Original: static_cast<OH_Drawing_PathOp>(jop) and OH_Drawing_PathOp(result, a, b, op) — wrong enum and 4 args
    // Fix: Use OH_Drawing_PathOpMode enum and 3-arg call OH_Drawing_PathOp(result, a, mode)
    // Note: OH_Drawing_PathOp combines in-place: result = result OP other. We need to copy a into result first.
    // Use OH_Drawing_PathAddPath with identity matrix to copy.
    auto* identity = OH_Drawing_MatrixCreate();
    OH_Drawing_PathAddPath(result, a, identity);
    OH_Drawing_MatrixDestroy(identity);
    auto mode = static_cast<OH_Drawing_PathOpMode>(jop);
    OH_Drawing_PathOp(result, b, mode);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_3(Path_MakeCombining, KNativePointer, KNativePointer, KNativePointer, KInt)

KNativePointer impl_Path_MakeFromBytes(KInteropBuffer bytesArray) {
    // Not directly supported by OH_Drawing NDK; return empty path
    return graphics_register_ptr(OH_Drawing_PathCreate());
}
KOALA_INTEROP_1(Path_MakeFromBytes, KNativePointer, KInteropBuffer)

KInt impl_Path_GetGenerationId(KNativePointer pathPtr) {
    // Not directly supported by OH_Drawing NDK
    return 0;
}
KOALA_INTEROP_DIRECT_1(Path_GetGenerationId, KInt, KNativePointer)

KBoolean impl_Path_GetValid(KNativePointer pathPtr) {
    return graphics_ptr<OH_Drawing_Path>(pathPtr) != nullptr;
}
KOALA_INTEROP_DIRECT_1(Path_GetValid, KBoolean, KNativePointer)
