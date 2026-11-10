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

static void deletePathEffect(OH_Drawing_PathEffect* effect) {
    graphics_unregister_ptr(effect);
    OH_Drawing_PathEffectDestroy(effect);
}

KNativePointer impl_PathEffect_GetFinalizer() {
    return fnPtr<OH_Drawing_PathEffect>(&deletePathEffect);
}
KOALA_INTEROP_DIRECT_0(PathEffect_GetFinalizer, KNativePointer)

KNativePointer impl_PathEffect_MakeSum(KNativePointer firstPtr, KNativePointer secondPtr) {
    auto* first = graphics_ptr<OH_Drawing_PathEffect>(firstPtr);
    auto* second = graphics_ptr<OH_Drawing_PathEffect>(secondPtr);
    auto* result = OH_Drawing_CreateSumPathEffect(first, second);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_2(PathEffect_MakeSum, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_PathEffect_MakeCompose(KNativePointer outerPtr, KNativePointer innerPtr) {
    auto* outer = graphics_ptr<OH_Drawing_PathEffect>(outerPtr);
    auto* inner = graphics_ptr<OH_Drawing_PathEffect>(innerPtr);
    // OH_Drawing_PathEffectCreateCompose -> OH_Drawing_CreateComposePathEffect
    auto* result = OH_Drawing_CreateComposePathEffect(outer, inner);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_2(PathEffect_MakeCompose, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_PathEffect_MakePath1D(KNativePointer pathPtr, KFloat advance, KFloat phase, KInt style) {
    auto* path = graphics_ptr<OH_Drawing_Path>(pathPtr);
    auto dashStyle = static_cast<OH_Drawing_PathDashStyle>(style);
    auto* result = OH_Drawing_CreatePathDashEffect(path, advance, phase, dashStyle);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_4(PathEffect_MakePath1D, KNativePointer, KNativePointer, KFloat, KFloat, KInt)

KNativePointer impl_PathEffect_MakePath2D(KFloat matrixArr[9], KNativePointer pathPtr) {
    // Rosen NDK does not have 2D path effect; return nullptr.
    return nullptr;
}
KOALA_INTEROP_2(PathEffect_MakePath2D, KNativePointer, KFloat*, KNativePointer)

KNativePointer impl_PathEffect_MakeLine2D(KFloat width, KFloat matrixArr[9]) {
    // Rosen NDK does not have line 2D path effect; return nullptr.
    return nullptr;
}
KOALA_INTEROP_2(PathEffect_MakeLine2D, KNativePointer, KFloat, KFloat*)

KNativePointer impl_PathEffect_MakeCorner(KFloat radius) {
    // OH_Drawing_PathEffectCreateCorner -> OH_Drawing_CreateCornerPathEffect
    auto* result = OH_Drawing_CreateCornerPathEffect(radius);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_1(PathEffect_MakeCorner, KNativePointer, KFloat)

KNativePointer impl_PathEffect_MakeDash(KFloat* intervalsArray, KInt count, KFloat phase) {
    // OH_Drawing_PathEffectCreateDash -> OH_Drawing_CreateDashPathEffect
    auto* result = OH_Drawing_CreateDashPathEffect(intervalsArray, count, phase);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_3(PathEffect_MakeDash, KNativePointer, KFloat*, KInt, KFloat)
KNativePointer impl_PathEffect_MakeDiscrete(KFloat segLength, KFloat dev, KUInt seed) {
    // OH_Drawing_CreateDiscretePathEffect takes (segLength, deviation), ignores seed.
    auto* result = OH_Drawing_CreateDiscretePathEffect(segLength, dev);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_3(PathEffect_MakeDiscrete, KNativePointer, KFloat, KFloat, KUInt)
