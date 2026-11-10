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

KNativePointer impl_ColorSpace_GetFinalizer() { return nullptr; }
KOALA_INTEROP_DIRECT_0(ColorSpace_GetFinalizer, KNativePointer)

KNativePointer impl_ColorSpace_MakeSRGB() { return nullptr; }
KOALA_INTEROP_DIRECT_0(ColorSpace_MakeSRGB, KNativePointer)

KNativePointer impl_ColorSpace_MakeSRGBLinear() { return nullptr; }
KOALA_INTEROP_DIRECT_0(ColorSpace_MakeSRGBLinear, KNativePointer)

KNativePointer impl_ColorSpace_MakeDisplayP3() { return nullptr; }
KOALA_INTEROP_DIRECT_0(ColorSpace_MakeDisplayP3, KNativePointer)

void impl_ColorSpace__nConvert(KNativePointer, KNativePointer, float, float, float, float, float* out) {
    for (int i = 0; i < 3; i++) out[i] = 0;
}
KOALA_INTEROP_V7(ColorSpace__nConvert, KNativePointer, KNativePointer, float, float, float, float, float*)

KBoolean impl_ColorSpace_IsGammaCloseToSRGB(KNativePointer) { return false; }
KOALA_INTEROP_DIRECT_1(ColorSpace_IsGammaCloseToSRGB, KBoolean, KNativePointer)

KBoolean impl_ColorSpace_IsGammaLinear(KNativePointer) { return false; }
KOALA_INTEROP_DIRECT_1(ColorSpace_IsGammaLinear, KBoolean, KNativePointer)

KBoolean impl_ColorSpace_IsSRGB(KNativePointer) { return false; }
KOALA_INTEROP_DIRECT_1(ColorSpace_IsSRGB, KBoolean, KNativePointer)
