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

#include <bit>
#include "SkPathEffect.h"
#include "Sk1DPathEffect.h"
#include "Sk2DPathEffect.h"
#include "SkCornerPathEffect.h"
#include "SkDashPathEffect.h"
#include "SkDiscretePathEffect.h"

#include "graphics-interop.h"
#include "RefCnt.h"

KNativePointer impl_PathEffect_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(PathEffect_GetFinalizer, KNativePointer)

KNativePointer impl_PathEffect_MakeSum(KNativePointer firstPtr, KNativePointer secondPtr) {
    auto first = graphics_ptr<SkPathEffect>(firstPtr);
    auto second = graphics_ptr<SkPathEffect>(secondPtr);
    auto result = SkPathEffect::MakeSum(sk_ref_sp(first), sk_ref_sp(second)).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_DIRECT_2(PathEffect_MakeSum, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_PathEffect_MakeCompose(KNativePointer outerPtr, KNativePointer innerPtr) {
    auto outer = graphics_ptr<SkPathEffect>(outerPtr);
    auto inner = graphics_ptr<SkPathEffect>(innerPtr);
    auto result = SkPathEffect::MakeCompose(sk_ref_sp(outer), sk_ref_sp(inner)).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_DIRECT_2(PathEffect_MakeCompose, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_PathEffect_MakePath1D(KNativePointer pathPtr, KFloat advance, KFloat phase, KInt style) {
    auto path = graphics_ptr<SkPath>(pathPtr);
    auto pathStyle = static_cast<SkPath1DPathEffect::Style>(style);
    auto result = SkPath1DPathEffect::Make(*path, advance, phase, pathStyle).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_DIRECT_4(PathEffect_MakePath1D, KNativePointer, KNativePointer, KFloat, KFloat, KInt)

KNativePointer impl_PathEffect_MakePath2D(KFloat matrixArr[9], KNativePointer pathPtr) {
    auto m = graphicsMatrix(matrixArr);
    auto result = SkPath2DPathEffect::Make(*m, graphics_ref<SkPath>(pathPtr)).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_2(PathEffect_MakePath2D, KNativePointer, KFloat*, KNativePointer)

KNativePointer impl_PathEffect_MakeLine2D(KFloat width, KFloat matrixArr[9]) {
    auto m = graphicsMatrix(matrixArr);
    auto result = SkLine2DPathEffect::Make(width, *m).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_2(PathEffect_MakeLine2D, KNativePointer, KFloat, KFloat*)

KNativePointer impl_PathEffect_MakeCorner(KFloat radius) {
    return graphics_register_refptr(SkCornerPathEffect::Make(radius).release());
}
KOALA_INTEROP_DIRECT_1(PathEffect_MakeCorner, KNativePointer, KFloat)

KNativePointer impl_PathEffect_MakeDash(KFloat* intervalsArray, KInt count, KFloat phase) {
    return graphics_register_refptr(SkDashPathEffect::Make(SkSpan<const SkScalar>{ptr<float>(intervalsArray), static_cast<size_t>(count)}, phase).release());
}
KOALA_INTEROP_3(PathEffect_MakeDash, KNativePointer, KFloat*, KInt, KFloat)
KNativePointer impl_PathEffect_MakeDiscrete(KFloat segLength, KFloat dev, KUInt seed) {
    return graphics_register_refptr(SkDiscretePathEffect::Make(segLength, dev, seed).release());
}
KOALA_INTEROP_DIRECT_3(PathEffect_MakeDiscrete, KNativePointer, KFloat, KFloat, KUInt)
