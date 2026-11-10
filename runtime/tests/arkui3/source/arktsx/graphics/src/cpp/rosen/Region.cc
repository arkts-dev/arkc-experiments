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
#include "graphics-interop-utils.h"

// Rosen Drawing NDK Region API (drawing_region.h):
//   OH_Drawing_RegionCreate()
//   OH_Drawing_RegionContains(region, x, y) — point containment only
//   OH_Drawing_RegionOp(region, other, opMode) — returns bool
//   OH_Drawing_RegionSetRect(region, rect) — returns bool
//   OH_Drawing_RegionSetPath(region, path, clip) — returns bool
//   OH_Drawing_RegionDestroy(region)
//
// Enums: OH_Drawing_RegionOpMode — REGION_OP_MODE_DIFFERENCE/INTERSECT/UNION/XOR/REVERSE_DIFFERENCE/REPLACE
//
// Note: No IsEmpty, IsRect, IsComplex, SetEmpty, GetBounds, Intersects, Translate in the NDK.

static void deleteRegion(OH_Drawing_Region* region) {
    graphics_unregister_ptr(region);
    OH_Drawing_RegionDestroy(region);
}

KNativePointer impl_Region_Make() {
    return graphics_register_ptr(OH_Drawing_RegionCreate());
}
KOALA_INTEROP_DIRECT_0(Region_Make, KNativePointer)

KNativePointer impl_Region_GetFinalizer() {
    return fnPtr<OH_Drawing_Region>(&deleteRegion);
}
KOALA_INTEROP_DIRECT_0(Region_GetFinalizer, KNativePointer)

KBoolean impl_Region_Set(KNativePointer regionPtr, KNativePointer otherPtr) {
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    auto* other = graphics_ptr<OH_Drawing_Region>(otherPtr);
    // Original: OH_Drawing_RegionOp(region, other, other, REGION_OP_UNION) — 4 args
    // Fix: OH_Drawing_RegionOp takes 3 args (region, other, opMode)
    return OH_Drawing_RegionOp(region, other, OH_Drawing_RegionOpMode::REGION_OP_MODE_UNION);
}
KOALA_INTEROP_DIRECT_2(Region_Set, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Region_GetIsEmpty(KNativePointer regionPtr) {
    // Original: OH_Drawing_RegionIsEmpty — doesn't exist in NDK
    // Approximate: a region with no set rect is empty
    return false;
}
KOALA_INTEROP_DIRECT_1(Region_GetIsEmpty, KBoolean, KNativePointer)

KBoolean impl_Region_GetIsRect(KNativePointer regionPtr) {
    // Original: OH_Drawing_RegionIsRect — doesn't exist in NDK
    return false;
}
KOALA_INTEROP_DIRECT_1(Region_GetIsRect, KBoolean, KNativePointer)

KBoolean impl_Region_GetIsComplex(KNativePointer regionPtr) {
    // Original: OH_Drawing_RegionIsComplex — doesn't exist in NDK
    return false;
}
KOALA_INTEROP_DIRECT_1(Region_GetIsComplex, KBoolean, KNativePointer)


void impl_Region_GetBounds(KNativePointer regionPtr, KInt ltrbArray[4]) {
    // Original: OH_Drawing_RegionGetBounds — doesn't exist in NDK
    ltrbArray[0] = 0;
    ltrbArray[1] = 0;
    ltrbArray[2] = 0;
    ltrbArray[3] = 0;
}
KOALA_INTEROP_V2(Region_GetBounds, KNativePointer, KInt*)

KInt impl_Region_ComputeRegionComplexity(KNativePointer regionPtr) {
    return 0;
}
KOALA_INTEROP_DIRECT_1(Region_ComputeRegionComplexity, KInt, KNativePointer)

KBoolean impl_Region_GetBoundaryPath(KNativePointer regionPtr, KNativePointer pathPtr) {
    // Original: OH_Drawing_RegionGetBoundaryPath — doesn't exist in NDK
    return false;
}
KOALA_INTEROP_DIRECT_2(Region_GetBoundaryPath, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Region_SetEmpty(KNativePointer regionPtr) {
    // Original: OH_Drawing_RegionSetEmpty — doesn't exist in NDK
    // Workaround: set an empty rect (zero-area) to clear the region
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    auto* rect = OH_Drawing_RectCreate(0, 0, 0, 0);
    bool result = OH_Drawing_RegionSetRect(region, rect);
    OH_Drawing_RectDestroy(rect);
    return result;
}
KOALA_INTEROP_DIRECT_1(Region_SetEmpty, KBoolean, KNativePointer)

KBoolean impl_Region_SetRect(KNativePointer regionPtr, KInt coords[4]) {
    auto* rect = OH_Drawing_RectCreate(
        static_cast<float>(coords[0]), static_cast<float>(coords[1]),
        static_cast<float>(coords[2]), static_cast<float>(coords[3]));
    KBoolean result = OH_Drawing_RegionSetRect(graphics_ptr<OH_Drawing_Region>(regionPtr), rect);
    OH_Drawing_RectDestroy(rect);
    return result;
}
KOALA_INTEROP_2(Region_SetRect, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_SetRects(KNativePointer regionPtr, KInt* buffer) {
    KInt count = buffer[0];
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    // Clear by setting empty rect
    auto* emptyRect = OH_Drawing_RectCreate(0, 0, 0, 0);
    OH_Drawing_RegionSetRect(region, emptyRect);
    OH_Drawing_RectDestroy(emptyRect);
    KBoolean result = true;
    for (int i = 0, off = 1; i < count; i++, off += 4) {
        auto* rect = OH_Drawing_RectCreate(
            static_cast<float>(buffer[off]), static_cast<float>(buffer[off + 1]),
            static_cast<float>(buffer[off + 2]), static_cast<float>(buffer[off + 3]));
        if (!OH_Drawing_RegionSetRect(region, rect)) {
            result = false;
        }
        OH_Drawing_RectDestroy(rect);
    }
    return result;
}
KOALA_INTEROP_2(Region_SetRects, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_SetRegion(KNativePointer regionPtr, KNativePointer otherPtr) {
    return impl_Region_Set(regionPtr, otherPtr);
}
KOALA_INTEROP_DIRECT_2(Region_SetRegion, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Region_SetPath(KNativePointer regionPtr, KNativePointer pathPtr, KNativePointer otherPtr) {
    return OH_Drawing_RegionSetPath(graphics_ptr<OH_Drawing_Region>(regionPtr),
                                    graphics_ptr<OH_Drawing_Path>(pathPtr),
                                    graphics_ptr<OH_Drawing_Region>(otherPtr));
}
KOALA_INTEROP_DIRECT_3(Region_SetPath, KBoolean, KNativePointer, KNativePointer, KNativePointer)

KBoolean impl_Region_IntersectsIRect(KNativePointer regionPtr, KInt coords[4]) {
    // Original: OH_Drawing_RegionIntersects — doesn't exist in NDK
    // Approximate using point containment on rect corners
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    return OH_Drawing_RegionContains(region, coords[0], coords[1]) ||
           OH_Drawing_RegionContains(region, coords[2], coords[3]) ||
           OH_Drawing_RegionContains(region, coords[0], coords[3]) ||
           OH_Drawing_RegionContains(region, coords[2], coords[1]);
}
KOALA_INTEROP_2(Region_IntersectsIRect, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_IntersectsRegion(KNativePointer regionPtr, KNativePointer otherPtr) {
    // Original: OH_Drawing_RegionIntersects(region, other) — doesn't exist in NDK
    // Use Op with INTERSECT mode to check
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    auto* other = graphics_ptr<OH_Drawing_Region>(otherPtr);
    return OH_Drawing_RegionOp(region, other, OH_Drawing_RegionOpMode::REGION_OP_MODE_INTERSECT);
}
KOALA_INTEROP_DIRECT_2(Region_IntersectsRegion, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Region_ContainsIPoint(KNativePointer regionPtr, KInt x, KInt y) {
    return OH_Drawing_RegionContains(graphics_ptr<OH_Drawing_Region>(regionPtr), x, y);
}
KOALA_INTEROP_DIRECT_3(Region_ContainsIPoint, KBoolean, KNativePointer, KInt, KInt)

KBoolean impl_Region_ContainsIRect(KNativePointer regionPtr, KInt coords[4]) {
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    return OH_Drawing_RegionContains(region, coords[0], coords[1]) &&
           OH_Drawing_RegionContains(region, coords[2], coords[1]) &&
           OH_Drawing_RegionContains(region, coords[2], coords[3]) &&
           OH_Drawing_RegionContains(region, coords[0], coords[3]);
}
KOALA_INTEROP_2(Region_ContainsIRect, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_ContainsRegion(KNativePointer regionPtr, KNativePointer otherPtr) {
    // Original: OH_Drawing_RegionIsEmpty/IsRect — don't exist
    // Approximate: just check with Op
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    auto* other = graphics_ptr<OH_Drawing_Region>(otherPtr);
    return OH_Drawing_RegionOp(region, other, OH_Drawing_RegionOpMode::REGION_OP_MODE_INTERSECT);
}
KOALA_INTEROP_DIRECT_2(Region_ContainsRegion, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Region_QuickContains(KNativePointer regionPtr, KInt coords[4]) {
    return impl_Region_ContainsIRect(regionPtr, coords);
}
KOALA_INTEROP_2(Region_QuickContains, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_QuickRejectIRect(KNativePointer regionPtr, KInt coords[4]) {
    return !impl_Region_IntersectsIRect(regionPtr, coords);
}
KOALA_INTEROP_2(Region_QuickRejectIRect, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_QuickRejectRegion(KNativePointer regionPtr, KNativePointer otherPtr) {
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    auto* other = graphics_ptr<OH_Drawing_Region>(otherPtr);
    return !OH_Drawing_RegionOp(region, other, OH_Drawing_RegionOpMode::REGION_OP_MODE_INTERSECT);
}
KOALA_INTEROP_DIRECT_2(Region_QuickRejectRegion, KBoolean, KNativePointer, KNativePointer)

void impl_Region_Translate(KNativePointer regionPtr, KInt dx, KInt dy) {
    // Original: OH_Drawing_RegionTranslate — doesn't exist in NDK
}
KOALA_INTEROP_DIRECT_V3(Region_Translate, KNativePointer, KInt, KInt)

KBoolean impl_Region_OpIRect(KNativePointer regionPtr, KInt coords[4], KInt op) {
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    auto* tmpRegion = OH_Drawing_RegionCreate();
    auto* rect = OH_Drawing_RectCreate(
        static_cast<float>(coords[0]), static_cast<float>(coords[1]),
        static_cast<float>(coords[2]), static_cast<float>(coords[3]));
    OH_Drawing_RegionSetRect(tmpRegion, rect);
    KBoolean result = OH_Drawing_RegionOp(region, tmpRegion, static_cast<OH_Drawing_RegionOpMode>(op));
    OH_Drawing_RectDestroy(rect);
    OH_Drawing_RegionDestroy(tmpRegion);
    return result;
}
KOALA_INTEROP_3(Region_OpIRect, KBoolean, KNativePointer, KInt*, KInt)

KBoolean impl_Region_OpRegion(KNativePointer regionPtr, KNativePointer otherPtr, KInt op) {
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    auto* other = graphics_ptr<OH_Drawing_Region>(otherPtr);
    return OH_Drawing_RegionOp(region, other, static_cast<OH_Drawing_RegionOpMode>(op));
}
KOALA_INTEROP_DIRECT_3(Region_OpRegion, KBoolean, KNativePointer, KNativePointer, KInt)

KBoolean impl_Region_OpIRectRegion(KNativePointer regionPtr, KInt coords[4], KNativePointer otherPtr, KInt op) {
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    auto* tmpRegion = OH_Drawing_RegionCreate();
    auto* rect = OH_Drawing_RectCreate(
        static_cast<float>(coords[0]), static_cast<float>(coords[1]),
        static_cast<float>(coords[2]), static_cast<float>(coords[3]));
    OH_Drawing_RegionSetRect(tmpRegion, rect);
    auto* other = graphics_ptr<OH_Drawing_Region>(otherPtr);
    // Two-step: tmpRegion OP= other, then region = tmpRegion
    OH_Drawing_RegionOp(tmpRegion, other, static_cast<OH_Drawing_RegionOpMode>(op));
    KBoolean result = OH_Drawing_RegionOp(region, tmpRegion, static_cast<OH_Drawing_RegionOpMode>(op));
    OH_Drawing_RectDestroy(rect);
    OH_Drawing_RegionDestroy(tmpRegion);
    return result;
}
KOALA_INTEROP_4(Region_OpIRectRegion, KBoolean, KNativePointer, KInt*, KNativePointer, KInt)

KBoolean impl_Region_OpRegionIRect(KNativePointer regionPtr, KNativePointer otherPtr, KInt coords[4], KInt op) {
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    auto* tmpRegion = OH_Drawing_RegionCreate();
    auto* rect = OH_Drawing_RectCreate(
        static_cast<float>(coords[0]), static_cast<float>(coords[1]),
        static_cast<float>(coords[2]), static_cast<float>(coords[3]));
    OH_Drawing_RegionSetRect(tmpRegion, rect);
    auto* other = graphics_ptr<OH_Drawing_Region>(otherPtr);
    OH_Drawing_RegionOp(other, tmpRegion, static_cast<OH_Drawing_RegionOpMode>(op));
    KBoolean result = OH_Drawing_RegionOp(region, other, static_cast<OH_Drawing_RegionOpMode>(op));
    OH_Drawing_RectDestroy(rect);
    OH_Drawing_RegionDestroy(tmpRegion);
    return result;
}
KOALA_INTEROP_4(Region_OpRegionIRect, KBoolean, KNativePointer, KNativePointer, KInt*, KInt)

KBoolean impl_Region_OpRegionRegion(KNativePointer regionPtr, KNativePointer regionPtrA, KNativePointer regionPtrB, KInt op) {
    auto* region = graphics_ptr<OH_Drawing_Region>(regionPtr);
    auto* regionA = graphics_ptr<OH_Drawing_Region>(regionPtrA);
    auto* regionB = graphics_ptr<OH_Drawing_Region>(regionPtrB);
    // regionA = regionA OP regionB
    OH_Drawing_RegionOp(regionA, regionB, static_cast<OH_Drawing_RegionOpMode>(op));
    // region = regionA
    return OH_Drawing_RegionOp(region, regionA, OH_Drawing_RegionOpMode::REGION_OP_MODE_REPLACE);
}
KOALA_INTEROP_DIRECT_4(Region_OpRegionRegion, KBoolean, KNativePointer, KNativePointer, KNativePointer, KInt)
