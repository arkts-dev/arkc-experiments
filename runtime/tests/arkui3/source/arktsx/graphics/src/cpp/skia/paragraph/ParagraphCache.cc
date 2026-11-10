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

#include <memory>
#include "ParagraphCache.h"
#include "ParagraphStyle.h"

#include "common-interop.h"
#include "graphics-interop-utils.h"

using namespace skia::textlayout;

static void deleteParagraphCache(ParagraphCache* paragraphCache) {
    graphics_unregister_ptr(paragraphCache);
    delete paragraphCache;
}

KNativePointer impl_paragraph_ParagraphCache_Make() {
    return graphics_register_ptr(new ParagraphCache());
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphCache_Make, KNativePointer)

KNativePointer impl_paragraph_ParagraphCache_GetFinalizer() {
    return fnPtr<ParagraphCache>(&deleteParagraphCache);
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphCache_GetFinalizer, KNativePointer)

void impl_paragraph_ParagraphCache_Abandon(KNativePointer pcPtr) {
    graphics_ptr<ParagraphCache>(pcPtr)->abandon();
}
KOALA_INTEROP_DIRECT_V1(paragraph_ParagraphCache_Abandon, KNativePointer)

void impl_paragraph_ParagraphCache_Reset(KNativePointer pcPtr) {
    graphics_ptr<ParagraphCache>(pcPtr)->reset();
}
KOALA_INTEROP_DIRECT_V1(paragraph_ParagraphCache_Reset, KNativePointer)

KBoolean impl_paragraph_ParagraphCache_UpdateParagraph(KNativePointer pcPtr, KNativePointer paragraphPtr) {
    return graphics_ptr<ParagraphCache>(pcPtr)->updateParagraph(graphics_ptr<ParagraphImpl>(paragraphPtr));
}
KOALA_INTEROP_DIRECT_2(paragraph_ParagraphCache_UpdateParagraph, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_paragraph_ParagraphCache_FindParagraph(KNativePointer pcPtr, KNativePointer paragraphPtr) {
    return graphics_ptr<ParagraphCache>(pcPtr)->findParagraph(graphics_ptr<ParagraphImpl>(paragraphPtr));
}
KOALA_INTEROP_DIRECT_2(paragraph_ParagraphCache_FindParagraph, KBoolean, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphCache_PrintStatistics(KNativePointer pcPtr) {
    graphics_ptr<ParagraphCache>(pcPtr)->printStatistics();
}
KOALA_INTEROP_DIRECT_V1(paragraph_ParagraphCache_PrintStatistics, KNativePointer)

void impl_paragraph_ParagraphCache_SetEnabled(KNativePointer pcPtr, KBoolean value) {
    graphics_ptr<ParagraphCache>(pcPtr)->turnOn(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphCache_SetEnabled, KNativePointer, KBoolean)

KInt impl_paragraph_ParagraphCache_GetCount(KNativePointer pcPtr) {
    return graphics_ptr<ParagraphCache>(pcPtr)->count();
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphCache_GetCount, KInt, KNativePointer)
