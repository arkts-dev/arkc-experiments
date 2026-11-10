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

#include "SkColorSpace.h"

#include "common-interop.h"
#include "graphics-interop.h"

static void unrefColorSpace(SkColorSpace* ptr) {
    graphics_unregister_ptr(ptr);
    ptr->unref();
}

KNativePointer impl_ColorSpace_GetFinalizer() {
    return fnPtr<SkColorSpace>(&unrefColorSpace);
}
KOALA_INTEROP_DIRECT_0(ColorSpace_GetFinalizer, KNativePointer)

KNativePointer impl_ColorSpace_MakeSRGB() {
    return graphics_register_refptr(SkColorSpace::MakeSRGB().release());
}
KOALA_INTEROP_DIRECT_0(ColorSpace_MakeSRGB, KNativePointer)

KNativePointer impl_ColorSpace_MakeSRGBLinear() {
    return graphics_register_refptr(SkColorSpace::MakeSRGBLinear().release());
}
KOALA_INTEROP_DIRECT_0(ColorSpace_MakeSRGBLinear, KNativePointer)

KNativePointer impl_ColorSpace_MakeDisplayP3() {
    return graphics_register_refptr(SkColorSpace::MakeRGB(SkNamedTransferFn::kSRGB, SkNamedGamut::kDisplayP3).release());
}
KOALA_INTEROP_DIRECT_0(ColorSpace_MakeDisplayP3, KNativePointer)

void impl_ColorSpace__nConvert(KNativePointer fromPtr, KNativePointer toPtr, float r, float g, float b, float a, float* result) {
    auto* from = graphics_ptr<SkColorSpace>(fromPtr);
    auto* to = graphics_ptr<SkColorSpace>(toPtr);

    skcms_TransferFunction fromFn;
    from->transferFn(&fromFn);

    skcms_TransferFunction toFn;
    to->invTransferFn(&toFn);

    result[0] = skcms_TransferFunction_eval(&toFn, skcms_TransferFunction_eval(&fromFn, r));
    result[1] = skcms_TransferFunction_eval(&toFn, skcms_TransferFunction_eval(&fromFn, g));
    result[2] = skcms_TransferFunction_eval(&toFn, skcms_TransferFunction_eval(&fromFn, b));
    result[3] = skcms_TransferFunction_eval(&toFn, skcms_TransferFunction_eval(&fromFn, a));
}
KOALA_INTEROP_V7(ColorSpace__nConvert, KNativePointer, KNativePointer, float, float, float, float, float*)

KBoolean impl_ColorSpace_IsGammaCloseToSRGB(KNativePointer csPtr) {
    return graphics_ptr<SkColorSpace>(csPtr)->gammaCloseToSRGB();
}
KOALA_INTEROP_DIRECT_1(ColorSpace_IsGammaCloseToSRGB, KBoolean, KNativePointer)

KBoolean impl_ColorSpace_IsGammaLinear(KNativePointer csPtr) {
    return graphics_ptr<SkColorSpace>(csPtr)->gammaIsLinear();
}
KOALA_INTEROP_DIRECT_1(ColorSpace_IsGammaLinear, KBoolean, KNativePointer)

KBoolean impl_ColorSpace_IsSRGB(KNativePointer csPtr) {
    return graphics_ptr<SkColorSpace>(csPtr)->isSRGB();
}
KOALA_INTEROP_DIRECT_1(ColorSpace_IsSRGB, KBoolean, KNativePointer)
