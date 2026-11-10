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

#include "TypefaceFontProvider.h"
#include "SkTypeface.h"

#include "graphics-interop.h"
#include "RefCnt.h"

using namespace skia::textlayout;

KNativePointer impl_paragraph_TypefaceFontProvider_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(paragraph_TypefaceFontProvider_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_TypefaceFontProvider_Make() {
    return graphics_register_refptr(new TypefaceFontProvider());
}
KOALA_INTEROP_DIRECT_0(paragraph_TypefaceFontProvider_Make, KNativePointer)

void impl_paragraph_TypefaceFontProvider_RegisterTypeface(KNativePointer tfpPtr, KNativePointer typefacePtr,
                                                                    const KStringPtr& aliasStr) {
    auto instance = graphics_ptr<TypefaceFontProvider>(tfpPtr);
    auto typeface = graphics_ptr<SkTypeface>(typefacePtr);
    if (aliasStr.isNull())
        instance->registerTypeface(sk_ref_sp(typeface));
    else
        instance->registerTypeface(sk_ref_sp(typeface), SkString(aliasStr.c_str()));
}
KOALA_INTEROP_V3(paragraph_TypefaceFontProvider_RegisterTypeface, KNativePointer, KNativePointer, KStringPtr)
