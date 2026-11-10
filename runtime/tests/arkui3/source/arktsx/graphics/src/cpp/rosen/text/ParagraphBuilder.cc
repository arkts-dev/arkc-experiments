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

namespace PlaceholderSpan {
    OH_Drawing_PlaceholderSpan make(const KFloat styleBuf[5]) {
        OH_Drawing_PlaceholderSpan result {
            .width = styleBuf[0],
            .height = styleBuf[1],
            .alignment = static_cast<OH_Drawing_PlaceholderVerticalAlignment>(styleBuf[2]),
            .baseline = static_cast<OH_Drawing_TextBaseline>(styleBuf[3]),
            .baselineOffset = styleBuf[4]
        };

        return result;
    }
}

class ParagraphBuilderHolder {
public:
    ParagraphBuilderHolder(KNativePointer paragraphStylePtr) {
        _fontCollection = OH_Drawing_CreateFontCollection(); // Per instance value, can't use global instance
        _builder = OH_Drawing_CreateTypographyHandler(graphics_ptr<OH_Drawing_TypographyStyle>(paragraphStylePtr),
                                                       _fontCollection);
    }

    ParagraphBuilderHolder(const ParagraphBuilderHolder&) = delete;
    ParagraphBuilderHolder& operator= (const ParagraphBuilderHolder&) = delete;

    ~ParagraphBuilderHolder() {
        OH_Drawing_DestroyTypographyHandler(_builder);
        OH_Drawing_DestroyFontCollection(_fontCollection);
    }

    inline OH_Drawing_TypographyCreate* builder() {
        return _builder;
    }
private:
    OH_Drawing_FontCollection*    _fontCollection;
    OH_Drawing_TypographyCreate*  _builder;
};

static void deleteParagraphBuilder(ParagraphBuilderHolder* instance) {
    graphics_unregister_ptr(instance);
    delete instance;
}

KNativePointer impl_paragraph_ParagraphBuilder_GetFinalizer() {
    return fnPtr<ParagraphBuilderHolder>(&deleteParagraphBuilder);
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphBuilder_GetFinalizer, KNativePointer)

/**
 * incoming fontCollectionPtr is not used.
 */
KNativePointer impl_paragraph_ParagraphBuilder_Make(KNativePointer paragraphStylePtr, KNativePointer fontCollectionPtr) {
    auto instance = new ParagraphBuilderHolder(paragraphStylePtr);
    return graphics_register_ptr(instance);
}
KOALA_INTEROP_DIRECT_2(paragraph_ParagraphBuilder_Make, KNativePointer, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphBuilder_PushStyle(KNativePointer builderPtr, KNativePointer textStylePtr) {
    OH_Drawing_TypographyHandlerPushTextStyle(graphics_ptr<ParagraphBuilderHolder>(builderPtr)->builder(),
                                              graphics_ptr<OH_Drawing_TextStyle>(textStylePtr));
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphBuilder_PushStyle, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphBuilder_PopStyle(KNativePointer builderPtr) {
    OH_Drawing_TypographyHandlerPopTextStyle(graphics_ptr<ParagraphBuilderHolder>(builderPtr)->builder());
}
KOALA_INTEROP_DIRECT_V1(paragraph_ParagraphBuilder_PopStyle, KNativePointer)

KNativePointer impl_paragraph_ParagraphBuilder_PeekStyle(KNativePointer builderPtr) {
    LOGI("OHOS Rosen, ParagraphBuilder_PeekStyle is not implemented");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphBuilder_PeekStyle, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphBuilder_AddText(KNativePointer builderPtr, const KStringPtr& textString) {
    OH_Drawing_TypographyHandlerAddText(graphics_ptr<ParagraphBuilderHolder>(builderPtr)->builder(),
                                        textString.c_str());
}
KOALA_INTEROP_V2(paragraph_ParagraphBuilder_AddText, KNativePointer, KStringPtr)

void impl_paragraph_ParagraphBuilder_AddPlaceholder(KNativePointer builderPtr, const KFloat styleBuf[5]) {
    auto style = PlaceholderSpan::make(styleBuf);
    OH_Drawing_TypographyHandlerAddPlaceholder(graphics_ptr<ParagraphBuilderHolder>(builderPtr)->builder(), &style);
}
KOALA_INTEROP_V2(paragraph_ParagraphBuilder_AddPlaceholder, KNativePointer, KFloat*)

KNativePointer impl_paragraph_ParagraphBuilder_Build(KNativePointer builderPtr) {
    auto par = OH_Drawing_CreateTypography(graphics_ptr<ParagraphBuilderHolder>(builderPtr)->builder());
    return graphics_register_ptr(par);
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphBuilder_Build, KNativePointer, KNativePointer)
