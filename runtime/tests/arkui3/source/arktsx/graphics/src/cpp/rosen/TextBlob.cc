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

static void deleteTextBlob(OH_Drawing_TextBlob* blob) {
    graphics_unregister_ptr(blob);
    OH_Drawing_TextBlobDestroy(blob);
}

KNativePointer impl_TextBlob_GetFinalizer() {
    return fnPtr<OH_Drawing_TextBlob>(&deleteTextBlob);
}
KOALA_INTEROP_DIRECT_0(TextBlob_GetFinalizer, KNativePointer)

void impl_TextBlob_GetBounds(KNativePointer textBlobPtr, KFloat resultFloats[4]) {
    auto* blob = graphics_ptr<OH_Drawing_TextBlob>(textBlobPtr);
    // Original: OH_Drawing_TextBlobGetBounds(blob) assumed to return rect pointer.
    // Fix: OH_Drawing_TextBlobGetBounds(textBlob, rect) writes bounds into existing rect.
    auto* rect = OH_Drawing_RectCreate(0, 0, 0, 0);
    OH_Drawing_TextBlobGetBounds(blob, rect);
    resultFloats[0] = OH_Drawing_RectGetLeft(rect);
    resultFloats[1] = OH_Drawing_RectGetTop(rect);
    resultFloats[2] = OH_Drawing_RectGetRight(rect);
    resultFloats[3] = OH_Drawing_RectGetBottom(rect);
    OH_Drawing_RectDestroy(rect);
}
KOALA_INTEROP_V2(TextBlob_GetBounds, KNativePointer, KFloat*)

KInt impl_TextBlob_GetUniqueId(KNativePointer textBlobPtr) {
    // Original: used reinterpret_cast as fallback.
    // Fix: use OH_Drawing_TextBlobUniqueID which returns uint32_t.
    auto* blob = graphics_ptr<OH_Drawing_TextBlob>(textBlobPtr);
    return static_cast<KInt>(OH_Drawing_TextBlobUniqueID(blob));
}
KOALA_INTEROP_DIRECT_1(TextBlob_GetUniqueId, KInt, KNativePointer)

KInt impl_TextBlob_GetInterceptsLength(KNativePointer textBlob, KFloat lower, KFloat upper, KNativePointer paint) {
    return 0;
}
KOALA_INTEROP_DIRECT_4(TextBlob_GetInterceptsLength, KInt, KNativePointer, KFloat, KFloat, KNativePointer)

KInteropBuffer impl_TextBlob_GetIntercepts(KNativePointer textBlob, KFloat lower, KFloat upper, KNativePointer paint) {
    return KInteropBuffer(0, nullptr);
}
KOALA_INTEROP_4(TextBlob_GetIntercepts, KInteropBuffer, KNativePointer, KFloat, KFloat, KNativePointer)

KNativePointer impl_TextBlob_MakeFromString(const KStringPtr& str, KNativePointer fontPtr) {
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    auto* blob = OH_Drawing_TextBlobCreateFromString(str.c_str(), font, OH_Drawing_TextEncoding::TEXT_ENCODING_UTF8);
    return graphics_register_ptr(blob);
}
KOALA_INTEROP_2(TextBlob_MakeFromString, KNativePointer, KStringPtr, KNativePointer)

KNativePointer impl_TextBlob_MakeFromPosH(KInteropBuffer glyphs, KInteropBuffer xpos, KFloat ypos, KNativePointer fontPtr) {
    // Original used OH_Drawing_TextBlobBuilderAllocRunPosH (doesn't exist) and GetPos (doesn't exist).
    // Fix: Use AllocRunPos which returns OH_Drawing_RunBuffer with writable glyphs and pos fields.
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    auto* builder = OH_Drawing_TextBlobBuilderCreate();
    int count = glyphs.length / sizeof(uint16_t);
    const OH_Drawing_RunBuffer* runBuf = OH_Drawing_TextBlobBuilderAllocRunPos(builder, font, count, nullptr);
    if (runBuf) {
        if (runBuf->glyphs) memcpy(runBuf->glyphs, glyphs.data, glyphs.length);
        if (runBuf->pos) {
            // AllocRunPos provides 2D positions (x,y pairs); fill from xpos array + fixed ypos
            for (int i = 0; i < count; i++) {
                runBuf->pos[2 * i] = static_cast<const float*>(xpos.data)[i]; // x
                runBuf->pos[2 * i + 1] = ypos;                                 // y (fixed)
            }
        }
    }
    auto* blob = OH_Drawing_TextBlobBuilderMake(builder);
    OH_Drawing_TextBlobBuilderDestroy(builder);
    return graphics_register_ptr(blob);
}
KOALA_INTEROP_4(TextBlob_MakeFromPosH, KNativePointer, KInteropBuffer, KInteropBuffer, KFloat, KNativePointer)

KNativePointer impl_TextBlob_MakeFromPos(KInteropBuffer glyphs, KInteropBuffer positions, KNativePointer fontPtr) {
    // Original used OH_Drawing_TextBlobBuilderGetGlyphs/GetPos which don't exist in Rosen NDK.
    // Fix: Use AllocRunPos which returns OH_Drawing_RunBuffer with writable glyphs and pos fields.
    auto* font = graphics_ptr<OH_Drawing_Font>(fontPtr);
    auto* builder = OH_Drawing_TextBlobBuilderCreate();
    int count = glyphs.length / sizeof(uint16_t);
    const OH_Drawing_RunBuffer* runBuf = OH_Drawing_TextBlobBuilderAllocRunPos(builder, font, count, nullptr);
    if (runBuf) {
        if (runBuf->glyphs) memcpy(runBuf->glyphs, glyphs.data, glyphs.length);
        if (runBuf->pos) memcpy(runBuf->pos, positions.data, count * 2 * sizeof(float));
    }
    auto* blob = OH_Drawing_TextBlobBuilderMake(builder);
    OH_Drawing_TextBlobBuilderDestroy(builder);
    return graphics_register_ptr(blob);
}
KOALA_INTEROP_3(TextBlob_MakeFromPos, KNativePointer, KInteropBuffer, KInteropBuffer, KNativePointer)

KNativePointer impl_TextBlob_MakeFromRSXform(KInteropBuffer glyphs, KInteropBuffer xform, KNativePointer fontPtr) {
    return nullptr;
}
KOALA_INTEROP_3(TextBlob_MakeFromRSXform, KNativePointer, KInteropBuffer, KInteropBuffer, KNativePointer)

KNativePointer impl_TextBlob_SerializeToData(KNativePointer textBlobPtr) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(TextBlob_SerializeToData, KNativePointer, KNativePointer)

KNativePointer impl_TextBlob_MakeFromData(KNativePointer dataPtr) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(TextBlob_MakeFromData, KNativePointer, KNativePointer)

KInt impl_TextBlob_GetGlyphsLength(KNativePointer textBlobPtr) {
    return 0;
}
KOALA_INTEROP_DIRECT_1(TextBlob_GetGlyphsLength, KInt, KNativePointer)

KInteropBuffer impl_TextBlob_GetGlyphs(KNativePointer textBlobPtr) {
    return KInteropBuffer(0, nullptr);
}
KOALA_INTEROP_1(TextBlob_GetGlyphs, KInteropBuffer, KNativePointer)

KInt impl_TextBlob_GetPositionsLength(KNativePointer textBlobPtr) {
    return 0;
}
KOALA_INTEROP_DIRECT_1(TextBlob_GetPositionsLength, KInt, KNativePointer)

KInteropBuffer impl_TextBlob_GetPositions(KNativePointer textBlobPtr) {
    return KInteropBuffer(0, nullptr);
}
KOALA_INTEROP_1(TextBlob_GetPositions, KInteropBuffer, KNativePointer)

KInt impl_TextBlob_GetClustersLength(KNativePointer textBlobPtr) {
    return 0;
}
KOALA_INTEROP_DIRECT_1(TextBlob_GetClustersLength, KInt, KNativePointer)

KBoolean impl_TextBlob_GetClusters(KNativePointer textBlobPtr, KInt* clusters) {
    return false;
}
KOALA_INTEROP_2(TextBlob_GetClusters, KBoolean, KNativePointer, KInt*)

KBoolean impl_TextBlob_GetTightBounds(KNativePointer textBlobPtr, KFloat resultArray[4]) {
    return false;
}
KOALA_INTEROP_2(TextBlob_GetTightBounds, KBoolean, KNativePointer, KFloat*)

KBoolean impl_TextBlob_GetBlockBounds(KNativePointer textBlobPtr, KFloat resultArray[4]) {
    return false;
}
KOALA_INTEROP_2(TextBlob_GetBlockBounds, KBoolean, KNativePointer, KFloat*)

KBoolean impl_TextBlob_GetFirstBaseline(KNativePointer textBlobPtr, KFloat resultArray[1]) {
    return false;
}
KOALA_INTEROP_2(TextBlob_GetFirstBaseline, KBoolean, KNativePointer, KFloat*)

KBoolean impl_TextBlob_GetLastBaseline(KNativePointer textBlobPtr, KFloat resultArray[1]) {
    return false;
}
KOALA_INTEROP_2(TextBlob_GetLastBaseline, KBoolean, KNativePointer, KFloat*)

// TextBlobIter stubs
KNativePointer impl_TextBlobIter_Create(KNativePointer textBlobPtr) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_Create, KNativePointer, KNativePointer)

KNativePointer impl_TextBlobIter_GetFinalizer() {
    return fnPtr<void>([](void*){});
}
KOALA_INTEROP_DIRECT_0(TextBlobIter_GetFinalizer, KNativePointer)

KBoolean impl_TextBlobIter_Fetch(KNativePointer iterPtr) {
    return false;
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_Fetch, KBoolean, KNativePointer)

KBoolean impl_TextBlobIter_HasNext(KNativePointer iterPtr) {
    return false;
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_HasNext, KBoolean, KNativePointer)

KNativePointer impl_TextBlobIter_GetTypeface(KNativePointer iterPtr) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_GetTypeface, KNativePointer, KNativePointer)

KInt impl_TextBlobIter_GetGlyphCount(KNativePointer iterPtr) {
    return 0;
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_GetGlyphCount, KInt, KNativePointer)

KInteropBuffer impl_TextBlobIter_GetGlyphs(KNativePointer iterPtr, KInt max) {
    return KInteropBuffer(0, nullptr);
}
KOALA_INTEROP_2(TextBlobIter_GetGlyphs, KInteropBuffer, KNativePointer, KInt)
