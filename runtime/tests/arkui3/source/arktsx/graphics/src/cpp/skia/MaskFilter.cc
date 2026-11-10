/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

#include "SkMaskFilter.h"
#include "SkShader.h"
#include "SkShaderMaskFilter.h"
#include "SkTableMaskFilter.h"

#include "common-interop.h"
#include "RefCnt.h"
#include "graphics-interop.h"

KNativePointer impl_MaskFilter_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(MaskFilter_GetFinalizer, KNativePointer)

KNativePointer impl_MaskFilter_MakeBlur(KInt blurStyleInt, KFloat sigma, KBoolean respectCTM) {
    auto blurStyle = static_cast<SkBlurStyle>(blurStyleInt);
    auto filter = SkMaskFilter::MakeBlur(blurStyle, sigma, respectCTM);
    return graphics_register_refptr(filter.release());
}
KOALA_INTEROP_DIRECT_3(MaskFilter_MakeBlur, KNativePointer, KInt, KFloat, KBoolean)

KNativePointer impl_MaskFilter_MakeShader(KNativePointer shaderPtr) {
    auto filter = SkShaderMaskFilter::Make(sk_ref_sp(graphics_ptr<SkShader>(shaderPtr)));
    return graphics_register_refptr(filter.release());
}
KOALA_INTEROP_DIRECT_1(MaskFilter_MakeShader, KNativePointer, KNativePointer)

KNativePointer impl_MaskFilter_MakeTable(KInteropBuffer table) {
    if (table.data == nullptr || table.length < 256) {
        return nullptr;
    }
    auto* filter = SkTableMaskFilter::Create(reinterpret_cast<const uint8_t*>(table.data));
    return graphics_register_refptr(filter);
}
KOALA_INTEROP_1(MaskFilter_MakeTable, KNativePointer, KInteropBuffer)

KNativePointer impl_MaskFilter_MakeGamma(KFloat gamma) {
    auto* filter = SkTableMaskFilter::CreateGamma(gamma);
    return graphics_register_refptr(filter);
}
KOALA_INTEROP_DIRECT_1(MaskFilter_MakeGamma, KNativePointer, KFloat)

KNativePointer impl_MaskFilter_MakeClip(KInt min, KInt max) {
    auto* filter = SkTableMaskFilter::CreateClip(static_cast<uint8_t>(min), static_cast<uint8_t>(max));
    return graphics_register_refptr(filter);
}
KOALA_INTEROP_DIRECT_2(MaskFilter_MakeClip, KNativePointer, KInt, KInt)
