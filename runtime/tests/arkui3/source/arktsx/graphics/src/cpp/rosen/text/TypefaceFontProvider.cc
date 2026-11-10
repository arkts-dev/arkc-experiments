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

#include "rosen-interop.h"

static int BOGUS_VALUE = 0;

static void deleteTypefaceFontProvider(void* instance) {}

KNativePointer impl_paragraph_TypefaceFontProvider_GetFinalizer() {
    return fnPtr<void>(&deleteTypefaceFontProvider);
}
KOALA_INTEROP_DIRECT_0(paragraph_TypefaceFontProvider_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_TypefaceFontProvider_Make() {
    return &BOGUS_VALUE;
}
KOALA_INTEROP_DIRECT_0(paragraph_TypefaceFontProvider_Make, KNativePointer)

void impl_paragraph_TypefaceFontProvider_RegisterTypeface(KNativePointer tfpPtr,
        KNativePointer typefacePtr, const KStringPtr& aliasStr) {
    LOGI("OHOS Rosen: Registering %{public}s typeface in TypefaceFontProvider is not implemented", aliasStr.c_str());
}
KOALA_INTEROP_V3(paragraph_TypefaceFontProvider_RegisterTypeface, KNativePointer, KNativePointer, KStringPtr)
