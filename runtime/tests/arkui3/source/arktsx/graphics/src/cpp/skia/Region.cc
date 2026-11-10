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

#include "SkRegion.h"

#include "graphics-interop.h"

static void deleteRegion(SkRegion* region) {
    graphics_unregister_ptr(region);
    delete region;
}

KNativePointer impl_Region_Make() {
    return graphics_register_ptr(new SkRegion());
}
KOALA_INTEROP_DIRECT_0(Region_Make, KNativePointer)

KNativePointer impl_Region_GetFinalizer() {
    return fnPtr<SkRegion>(&deleteRegion);
}
KOALA_INTEROP_DIRECT_0(Region_GetFinalizer, KNativePointer)

KBoolean impl_Region_Set(KNativePointer regionPtr, KNativePointer otherPtr) {
    return graphics_ptr<SkRegion>(regionPtr)->set(graphics_ref<SkRegion>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(Region_Set, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Region_GetIsEmpty(KNativePointer regionPtr) {
    return graphics_ptr<SkRegion>(regionPtr)->isEmpty();
}
KOALA_INTEROP_DIRECT_1(Region_GetIsEmpty, KBoolean, KNativePointer)

KBoolean impl_Region_GetIsRect(KNativePointer regionPtr) {
    return graphics_ptr<SkRegion>(regionPtr)->isRect();
}
KOALA_INTEROP_DIRECT_1(Region_GetIsRect, KBoolean, KNativePointer)

KBoolean impl_Region_GetIsComplex(KNativePointer regionPtr) {
    return graphics_ptr<SkRegion>(regionPtr)->isComplex();
}
KOALA_INTEROP_DIRECT_1(Region_GetIsComplex, KBoolean, KNativePointer)


void impl_Region_GetBounds(KNativePointer regionPtr, KInt ltrbArray[4]) {
    graphics::IRect::toArray(graphics_ptr<SkRegion>(regionPtr)->getBounds(), ltrbArray);
}
KOALA_INTEROP_V2(Region_GetBounds, KNativePointer, KInt*)

KInt impl_Region_ComputeRegionComplexity(KNativePointer regionPtr) {
    return graphics_ptr<SkRegion>(regionPtr)->computeRegionComplexity();
}
KOALA_INTEROP_DIRECT_1(Region_ComputeRegionComplexity, KInt, KNativePointer)

KBoolean impl_Region_GetBoundaryPath(KNativePointer regionPtr, KNativePointer pathPtr) {
    *graphics_ptr<SkPath>(pathPtr) = graphics_ptr<SkRegion>(regionPtr)->getBoundaryPath();
    return true;
}
KOALA_INTEROP_DIRECT_2(Region_GetBoundaryPath, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Region_SetEmpty(KNativePointer regionPtr) {
    return graphics_ptr<SkRegion>(regionPtr)->setEmpty();
}
KOALA_INTEROP_DIRECT_1(Region_SetEmpty, KBoolean, KNativePointer)

KBoolean impl_Region_SetRect(KNativePointer regionPtr, KInt coords[4]) {
    return graphics_ptr<SkRegion>(regionPtr)->setRect(graphics::IRect::make(coords));
}
KOALA_INTEROP_2(Region_SetRect, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_SetRects(KNativePointer regionPtr, KInt* buffer) {
    KInt count = buffer[0];
    std::vector<SkIRect> rects(count);
    for (int i = 0, off = 1; i < count; i++, off += 4) {
        rects[i] = {buffer[off], buffer[off+1], buffer[off+2], buffer[off+3]};
    }
    return graphics_ptr<SkRegion>(regionPtr)->setRects(rects.data(), count);
}
KOALA_INTEROP_2(Region_SetRects, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_SetRegion(KNativePointer regionPtr, KNativePointer otherPtr) {
    return graphics_ptr<SkRegion>(regionPtr)->setRegion(graphics_ref<SkRegion>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(Region_SetRegion, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Region_SetPath(KNativePointer regionPtr, KNativePointer pathPtr, KNativePointer otherPtr) {
    return graphics_ptr<SkRegion>(regionPtr)->setPath(graphics_ref<SkPath>(pathPtr), graphics_ref<SkRegion>(otherPtr));
}
KOALA_INTEROP_DIRECT_3(Region_SetPath, KBoolean, KNativePointer, KNativePointer, KNativePointer)

KBoolean impl_Region_IntersectsIRect(KNativePointer regionPtr, KInt coords[4]) {
    return graphics_ptr<SkRegion>(regionPtr)->intersects(graphics::IRect::make(coords));
}
KOALA_INTEROP_2(Region_IntersectsIRect, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_IntersectsRegion(KNativePointer regionPtr, KNativePointer otherPtr) {
    return graphics_ptr<SkRegion>(regionPtr)->intersects(graphics_ref<SkRegion>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(Region_IntersectsRegion, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Region_ContainsIPoint(KNativePointer regionPtr, KInt x, KInt y) {
    return graphics_ptr<SkRegion>(regionPtr)->contains(x, y);
}
KOALA_INTEROP_DIRECT_3(Region_ContainsIPoint, KBoolean, KNativePointer, KInt, KInt)

KBoolean impl_Region_ContainsIRect(KNativePointer regionPtr, KInt coords[4]) {
    return graphics_ptr<SkRegion>(regionPtr)->contains(graphics::IRect::make(coords));
}
KOALA_INTEROP_2(Region_ContainsIRect, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_ContainsRegion(KNativePointer regionPtr, KNativePointer otherPtr) {
    return graphics_ptr<SkRegion>(regionPtr)->contains(graphics_ref<SkRegion>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(Region_ContainsRegion, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Region_QuickContains(KNativePointer regionPtr, KInt coords[4]) {
    return graphics_ptr<SkRegion>(regionPtr)->quickContains(graphics::IRect::make(coords));
}
KOALA_INTEROP_2(Region_QuickContains, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_QuickRejectIRect(KNativePointer regionPtr, KInt coords[4]) {
    return graphics_ptr<SkRegion>(regionPtr)->quickReject(graphics::IRect::make(coords));
}
KOALA_INTEROP_2(Region_QuickRejectIRect, KBoolean, KNativePointer, KInt*)

KBoolean impl_Region_QuickRejectRegion(KNativePointer regionPtr, KNativePointer otherPtr) {
    return graphics_ptr<SkRegion>(regionPtr)->quickReject(graphics_ref<SkRegion>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(Region_QuickRejectRegion, KBoolean, KNativePointer, KNativePointer)

void impl_Region_Translate(KNativePointer regionPtr, KInt dx, KInt dy) {
    graphics_ptr<SkRegion>(regionPtr)->translate(dx, dy);
}
KOALA_INTEROP_DIRECT_V3(Region_Translate, KNativePointer, KInt, KInt)

KBoolean impl_Region_OpIRect(KNativePointer regionPtr, KInt coords[4], KInt op) {
    return graphics_ptr<SkRegion>(regionPtr)->op(graphics::IRect::make(coords), static_cast<SkRegion::Op>(op));
}
KOALA_INTEROP_3(Region_OpIRect, KBoolean, KNativePointer, KInt*, KInt)

KBoolean impl_Region_OpRegion(KNativePointer regionPtr, KNativePointer otherPtr, KInt op) {
    return graphics_ptr<SkRegion>(regionPtr)->op(graphics_ref<SkRegion>(otherPtr), static_cast<SkRegion::Op>(op));
}
KOALA_INTEROP_DIRECT_3(Region_OpRegion, KBoolean, KNativePointer, KNativePointer, KInt)

KBoolean impl_Region_OpIRectRegion(KNativePointer regionPtr, KInt coords[4], KNativePointer otherPtr, KInt op) {
    return graphics_ptr<SkRegion>(regionPtr)->op(graphics::IRect::make(coords), graphics_ref<SkRegion>(otherPtr), static_cast<SkRegion::Op>(op));
}
KOALA_INTEROP_4(Region_OpIRectRegion, KBoolean, KNativePointer, KInt*, KNativePointer, KInt)

KBoolean impl_Region_OpRegionIRect(KNativePointer regionPtr, KNativePointer otherPtr, KInt coords[4], KInt op) {
    return graphics_ptr<SkRegion>(regionPtr)->op(graphics_ref<SkRegion>(otherPtr), graphics::IRect::make(coords), static_cast<SkRegion::Op>(op));
}
KOALA_INTEROP_4(Region_OpRegionIRect, KBoolean, KNativePointer, KNativePointer, KInt*, KInt)

KBoolean impl_Region_OpRegionRegion(KNativePointer regionPtr, KNativePointer regionPtrA, KNativePointer regionPtrB, KInt op) {
    return graphics_ptr<SkRegion>(regionPtr)->op(graphics_ref<SkRegion>(regionPtrA), graphics_ref<SkRegion>(regionPtrB), static_cast<SkRegion::Op>(op));
}
KOALA_INTEROP_DIRECT_4(Region_OpRegionRegion, KBoolean, KNativePointer, KNativePointer, KNativePointer, KInt)
