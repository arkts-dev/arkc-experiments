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

#include "SkTypeface.h"
#include "SkFontMgr.h"

#include "graphics-interop.h"
#include "RefCnt.h"

KNativePointer impl_FontStyleSet_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(FontStyleSet_GetFinalizer, KNativePointer)

KNativePointer impl_FontStyleSet_MakeEmpty() {
    return graphics_register_refptr(SkFontStyleSet::CreateEmpty().release());
}
KOALA_INTEROP_DIRECT_0(FontStyleSet_MakeEmpty, KNativePointer)

KInt impl_FontStyleSet_GetCount(KNativePointer fssPtr) {
    return graphics_ptr<SkFontStyleSet>(fssPtr)->count();
}
KOALA_INTEROP_DIRECT_1(FontStyleSet_GetCount, KInt, KNativePointer)

void impl_FontStyleSet_GetStyle(KNativePointer fssPtr, KInt index, KInt outFontStyle[3]) {
    SkFontStyle style;
    graphics_ptr<SkFontStyleSet>(fssPtr)->getStyle(index, &style, nullptr);
    graphics::FontStyle::toManaged(style, outFontStyle);
}
KOALA_INTEROP_V3(FontStyleSet_GetStyle, KNativePointer, KInt, KInt*)

KStringPtr impl_FontStyleSet_GetStyleName(KNativePointer fssPtr, KInt index) {
    SkString name;
    graphics_ptr<SkFontStyleSet>(fssPtr)->getStyle(index, nullptr, &name);
    return KStringPtr(name.c_str());
}
KOALA_INTEROP_2(FontStyleSet_GetStyleName, KStringPtr, KNativePointer, KInt)

KNativePointer impl_FontStyleSet_GetTypeface(KNativePointer fssPtr, KInt index) {
    auto typeface = graphics_ptr<SkFontStyleSet>(fssPtr)->createTypeface(index);
    return graphics_register_refptr(typeface.release());
}
KOALA_INTEROP_DIRECT_2(FontStyleSet_GetTypeface, KNativePointer, KNativePointer, KInt)

KNativePointer impl_FontStyleSet_MatchStyle(KNativePointer fssPtr, KInt fontStyle[3]) {
    auto pattern = graphics::FontStyle::fromManaged(fontStyle);
    auto typeface = graphics_ptr<SkFontStyleSet>(fssPtr)->matchStyle(pattern);
    return graphics_register_refptr(typeface.release());
}
KOALA_INTEROP_2(FontStyleSet_MatchStyle, KNativePointer, KNativePointer, KInt*)
