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

static void deleteMaskFilter(OH_Drawing_MaskFilter* filter) {
    graphics_unregister_ptr(filter);
    OH_Drawing_MaskFilterDestroy(filter);
}

KNativePointer impl_MaskFilter_GetFinalizer() {
    return fnPtr<OH_Drawing_MaskFilter>(&deleteMaskFilter);
}
KOALA_INTEROP_DIRECT_0(MaskFilter_GetFinalizer, KNativePointer)

KNativePointer impl_MaskFilter_MakeBlur(KInt blurStyleInt, KFloat sigma, KBoolean respectCTM) {
    // Map SkBlurStyle to OH_Drawing_BlurType:
    //   SkBlurStyle: kNormal=0, kSolid=1, kOuter=2, kInner=3
    //   OH_Drawing_BlurType: NORMAL=0, SOLID=1, OUTER=2, INNER=3
    auto blurType = static_cast<OH_Drawing_BlurType>(blurStyleInt);
    auto* result = OH_Drawing_MaskFilterCreateBlur(blurType, sigma, respectCTM);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_3(MaskFilter_MakeBlur, KNativePointer, KInt, KFloat, KBoolean)

KNativePointer impl_MaskFilter_MakeShader(KNativePointer shaderPtr) {
    // Rosen NDK does not have shader mask filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(MaskFilter_MakeShader, KNativePointer, KNativePointer)

KNativePointer impl_MaskFilter_MakeTable(KInteropBuffer table) {
    // Rosen NDK does not have table mask filter; return nullptr.
    if (table.data == nullptr || table.length < 256) {
        return nullptr;
    }
    return nullptr;
}
KOALA_INTEROP_1(MaskFilter_MakeTable, KNativePointer, KInteropBuffer)

KNativePointer impl_MaskFilter_MakeGamma(KFloat gamma) {
    // Rosen NDK does not have gamma mask filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(MaskFilter_MakeGamma, KNativePointer, KFloat)

KNativePointer impl_MaskFilter_MakeClip(KInt min, KInt max) {
    // Rosen NDK does not have clip mask filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(MaskFilter_MakeClip, KNativePointer, KInt, KInt)
