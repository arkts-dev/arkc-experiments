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

#include <iostream>
#include <string>
#include "ParagraphBuilder.h"

#include "graphics-interop.h"
#include "SkUnicode_icu.h"

using namespace skia::textlayout;

static void deleteParagraphBuilder(ParagraphBuilder* instance) {
    graphics_unregister_ptr(instance);
    delete instance;
}

KNativePointer impl_paragraph_ParagraphBuilder_GetFinalizer() {
    return fnPtr<ParagraphBuilder>(&deleteParagraphBuilder);
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphBuilder_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_ParagraphBuilder_Make(KNativePointer paragraphStylePtr, KNativePointer fontCollectionPtr) {
    auto fontCollection = graphics_ptr<FontCollection>(fontCollectionPtr);
    auto unicode = SkUnicodes::ICU::Make();
    if (!unicode || !fontCollection || !graphics_ptr<ParagraphStyle>(paragraphStylePtr)) {
        return nullptr;
    }
    auto instance = ParagraphBuilder::make(graphics_ref<ParagraphStyle>(paragraphStylePtr), sk_ref_sp(fontCollection), unicode).release();
    return graphics_register_ptr(instance);
}
KOALA_INTEROP_DIRECT_2(paragraph_ParagraphBuilder_Make, KNativePointer, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphBuilder_PushStyle(KNativePointer builderPtr, KNativePointer textStylePtr) {
    graphics_ptr<ParagraphBuilder>(builderPtr)->pushStyle(graphics_ref<TextStyle>(textStylePtr));
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphBuilder_PushStyle, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphBuilder_PopStyle(KNativePointer builderPtr) {
    graphics_ptr<ParagraphBuilder>(builderPtr)->pop();
}
KOALA_INTEROP_DIRECT_V1(paragraph_ParagraphBuilder_PopStyle, KNativePointer)

KNativePointer impl_paragraph_ParagraphBuilder_PeekStyle(KNativePointer builderPtr) {
    return graphics_register_ptr(new TextStyle(graphics_ptr<ParagraphBuilder>(builderPtr)->peekStyle()));
}
KOALA_INTEROP_1(paragraph_ParagraphBuilder_PeekStyle, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphBuilder_AddText(KNativePointer builderPtr, const KStringPtr& textString) {
    graphics_ptr<ParagraphBuilder>(builderPtr)->addText(textString.c_str(), textString.length());
}
KOALA_INTEROP_V2(paragraph_ParagraphBuilder_AddText, KNativePointer, KStringPtr)

void impl_paragraph_ParagraphBuilder_AddPlaceholder(KNativePointer builderPtr, const KFloat styleBuf[5]) {
    auto style = graphics::paragraph_builder::placeholder_style::make(styleBuf);
    graphics_ptr<ParagraphBuilder>(builderPtr)->addPlaceholder(style);
}
KOALA_INTEROP_V2(paragraph_ParagraphBuilder_AddPlaceholder, KNativePointer, KFloat*)

KNativePointer impl_paragraph_ParagraphBuilder_Build(KNativePointer builderPtr) {
    auto par = graphics_ptr<ParagraphBuilder>(builderPtr)->Build();
    return graphics_register_ptr(par.release());
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphBuilder_Build, KNativePointer, KNativePointer)
