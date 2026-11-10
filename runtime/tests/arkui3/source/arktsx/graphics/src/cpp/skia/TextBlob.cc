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

#include <bit>
#include "SkData.h"
#include "SkSerialProcs.h"
#include "SkTextBlob.h"
#include "TextBlobIter.h"
#include "RunRecordClone.h"

#include "graphics-interop.h"

static void unrefTextBlob(SkTextBlob* ptr) {
    graphics_unregister_ptr(ptr);
    ptr->unref();
}

KNativePointer impl_TextBlob_GetFinalizer() {
    return fnPtr<SkTextBlob>(&unrefTextBlob);
}
KOALA_INTEROP_DIRECT_0(TextBlob_GetFinalizer, KNativePointer)

void impl_TextBlob_GetBounds(KNativePointer textBlobPtr, KFloat resultFloats[4]) {
    graphics::skrect::serializeAs4Floats(graphics_ptr<SkTextBlob>(textBlobPtr)->bounds(), ptr<float>(resultFloats));
}
KOALA_INTEROP_V2(TextBlob_GetBounds, KNativePointer, KFloat*)

KInt impl_TextBlob_GetUniqueId(KNativePointer textBlobPtr) {
    return graphics_ptr<SkTextBlob>(textBlobPtr)->uniqueID();
}
KOALA_INTEROP_DIRECT_1(TextBlob_GetUniqueId, KInt, KNativePointer)

KInt impl_TextBlob_GetInterceptsLength(KNativePointer textBlob, KFloat lower, KFloat upper, KNativePointer paint) {
    const SkScalar bounds[2] = { lower, upper };
    return graphics_ptr<SkTextBlob>(textBlob)->getIntercepts(bounds, nullptr, graphics_ptr<SkPaint>(paint));
}
KOALA_INTEROP_DIRECT_4(TextBlob_GetInterceptsLength, KInt, KNativePointer, KFloat, KFloat, KNativePointer)

KInteropBuffer impl_TextBlob_GetIntercepts(KNativePointer textBlob, KFloat lower, KFloat upper, KNativePointer paint) {
    const SkScalar bounds[2] = { lower, upper };
    int count = graphics_ptr<SkTextBlob>(textBlob)->getIntercepts(bounds, nullptr, graphics_ptr<SkPaint>(paint));
    SkScalar* intervals = new SkScalar[count];
    graphics_ptr<SkTextBlob>(textBlob)->getIntercepts(bounds, intervals, graphics_ptr<SkPaint>(paint));
    // TODO: something like this...
    // auto dis = [intervals](KInt) {
    //     delete[] intervals;
    // };
    // return KInteropBuffer(static_cast<KLong>(count), static_cast<KNativePointer>(intervals), 0, &dis);
    return KInteropBuffer(static_cast<KLong>(count * sizeof(SkScalar)), intervals);
}
KOALA_INTEROP_4(TextBlob_GetIntercepts, KInteropBuffer, KNativePointer, KFloat, KFloat, KNativePointer)

KNativePointer impl_TextBlob_MakeFromString(const KStringPtr& str, KNativePointer fontPtr) {
    return graphics_register_refptr<SkTextBlob>(SkTextBlob::MakeFromText(str.c_str(), str.length(), graphics_ref<SkFont>(fontPtr)).release());
}
KOALA_INTEROP_2(TextBlob_MakeFromString, KNativePointer, KStringPtr, KNativePointer)

KNativePointer impl_TextBlob_MakeFromPosH(KInteropBuffer glyphs, KInteropBuffer xpos, KFloat ypos, KNativePointer fontPtr) {
    auto instance = SkTextBlob::MakeFromPosTextH(
        glyphs.data,
        glyphs.length,
        SkSpan<const SkScalar>{reinterpret_cast<SkScalar*>(xpos.data), static_cast<size_t>(xpos.length / sizeof(SkScalar))},
        ypos,
        graphics_ref<SkFont>(fontPtr),
        SkTextEncoding::kGlyphID
    ).release();
    return graphics_register_refptr<SkTextBlob>(instance);
}
KOALA_INTEROP_4(TextBlob_MakeFromPosH, KNativePointer, KInteropBuffer, KInteropBuffer, KFloat, KNativePointer)

KNativePointer impl_TextBlob_MakeFromPos(KInteropBuffer glyphs, KInteropBuffer positions, KNativePointer fontPtr) {
    auto instance = SkTextBlob::MakeFromPosText(
        glyphs.data,
        glyphs.length,
        SkSpan<const SkPoint>{reinterpret_cast<SkPoint*>(positions.data), static_cast<size_t>(positions.length / sizeof(SkPoint))},
        graphics_ref<SkFont>(fontPtr),
        SkTextEncoding::kGlyphID
    ).release();
    return graphics_register_refptr<SkTextBlob>(instance);
}
KOALA_INTEROP_3(TextBlob_MakeFromPos, KNativePointer, KInteropBuffer, KInteropBuffer, KNativePointer)

KNativePointer impl_TextBlob_MakeFromRSXform(KInteropBuffer glyphs, KInteropBuffer xform, KNativePointer fontPtr) {
   auto instance = SkTextBlob::MakeFromRSXform(
        glyphs.data,
        glyphs.length,
        SkSpan<const SkRSXform>{reinterpret_cast<SkRSXform*>(xform.data), static_cast<size_t>(xform.length / sizeof(SkRSXform))},
        graphics_ref<SkFont>(fontPtr),
        SkTextEncoding::kGlyphID
   ).release();
   return graphics_register_refptr<SkTextBlob>(instance);
}
KOALA_INTEROP_3(TextBlob_MakeFromRSXform, KNativePointer, KInteropBuffer, KInteropBuffer, KNativePointer)

KNativePointer impl_TextBlob_SerializeToData(KNativePointer textBlobPtr) {
    return graphics_register_refptr<SkData>(graphics_ptr<SkTextBlob>(textBlobPtr)->serialize({}).release());
}
KOALA_INTEROP_DIRECT_1(TextBlob_SerializeToData, KNativePointer, KNativePointer)

KNativePointer impl_TextBlob_MakeFromData(KNativePointer dataPtr) {
    auto data = graphics_ptr<SkData>(dataPtr);
    return graphics_register_refptr<SkTextBlob>(SkTextBlob::Deserialize(data->data(), data->size(), {}).release());
}
KOALA_INTEROP_DIRECT_1(TextBlob_MakeFromData, KNativePointer, KNativePointer)

KInt impl_TextBlob_GetGlyphsLength(KNativePointer textBlobPtr) {
    return graphics::textblob::getGlyphsLength(graphics_ptr<SkTextBlob>(textBlobPtr));
}
KOALA_INTEROP_DIRECT_1(TextBlob_GetGlyphsLength, KInt, KNativePointer)

KInteropBuffer impl_TextBlob_GetGlyphs(KNativePointer textBlobPtr) {
    auto instance = graphics_ptr<SkTextBlob>(textBlobPtr);
    SkTextBlob::Iter iter(*instance);
    SkTextBlob::Iter::Run run;
    std::vector<uint16_t> glyphs;
    while (iter.next(&run)) {
        size_t start = glyphs.size();
        glyphs.resize(start + run.fGlyphCount);
        memcpy(&glyphs[start], run.fGlyphIndices, run.fGlyphCount * sizeof(uint16_t));
    }
    uint16_t* result = new uint16_t[glyphs.size()];
    memcpy(result, glyphs.data(), glyphs.size() * sizeof(uint16_t));
    return KInteropBuffer(static_cast<KLong>(glyphs.size() * sizeof(uint16_t)), result);
}
KOALA_INTEROP_1(TextBlob_GetGlyphs, KInteropBuffer, KNativePointer)

KInt impl_TextBlob_GetPositionsLength(KNativePointer textBlobPtr) {
    return graphics::textblob::getPositionsLength(graphics_ptr<SkTextBlob>(textBlobPtr));
}
KOALA_INTEROP_DIRECT_1(TextBlob_GetPositionsLength, KInt, KNativePointer)

KInteropBuffer impl_TextBlob_GetPositions(KNativePointer textBlobPtr) {
    auto instance = graphics_ptr<SkTextBlob>(textBlobPtr);
    SkTextBlob::Iter iter(*instance);
    SkTextBlob::Iter::Run run;
    std::vector<SkScalar> positions;
    while (iter.next(&run)) {
        // run.fGlyphIndices points directly to runRecord.glyphBuffer(), which comes directly after RunRecord itself
        auto runRecord = reinterpret_cast<const RunRecordClone*>(run.fGlyphIndices) - 1;
        unsigned scalarsPerGlyph = RunRecordClone::ScalarsPerGlyph(runRecord->positioning());
        size_t start = positions.size();
        positions.resize(start + run.fGlyphCount * scalarsPerGlyph);
        memcpy(&positions[start], runRecord->posBuffer(), run.fGlyphCount * scalarsPerGlyph * sizeof(SkScalar));
    }
    SkScalar* result = new SkScalar[positions.size()];
    memcpy(result, positions.data(), positions.size() * sizeof(SkScalar));
    return KInteropBuffer(static_cast<KLong>(positions.size() * sizeof(SkScalar)), result);
}
KOALA_INTEROP_1(TextBlob_GetPositions, KInteropBuffer, KNativePointer)

KInt impl_TextBlob_GetClustersLength(KNativePointer textBlobPtr) {
    return graphics::textblob::getClustersLength(graphics_ptr<SkTextBlob>(textBlobPtr));
}
KOALA_INTEROP_DIRECT_1(TextBlob_GetClustersLength, KInt, KNativePointer)

KBoolean impl_TextBlob_GetClusters(KNativePointer textBlobPtr, KInt* clusters) {
    return graphics::textblob::getClusters(graphics_ptr<SkTextBlob>(textBlobPtr), clusters);
}
KOALA_INTEROP_2(TextBlob_GetClusters, KBoolean, KNativePointer, KInt*)

KBoolean impl_TextBlob_GetTightBounds(KNativePointer textBlobPtr, KFloat resultArray[4]) {
    auto instance = graphics_ptr<SkTextBlob>(textBlobPtr);
    auto bounds = graphics::textblob::getTightBounds(instance);
    if (!bounds) return false;

    graphics::skrect::serializeAs4Floats(*bounds, resultArray);
    return true;
}
KOALA_INTEROP_2(TextBlob_GetTightBounds, KBoolean, KNativePointer, KFloat*)

KBoolean impl_TextBlob_GetBlockBounds(KNativePointer textBlobPtr, KFloat resultArray[4]) {
    auto instance = graphics_ptr<SkTextBlob>(textBlobPtr);
    auto bounds = graphics::textblob::getBlockBounds(instance);
    if (!bounds) return false;

    graphics::skrect::serializeAs4Floats(*bounds, resultArray);
    return true;
}
KOALA_INTEROP_2(TextBlob_GetBlockBounds, KBoolean, KNativePointer, KFloat*)

KBoolean impl_TextBlob_GetFirstBaseline(KNativePointer textBlobPtr, KFloat resultArray[1]) {
  return graphics::textblob::getFirstBaseline(graphics_ptr<SkTextBlob>(textBlobPtr), resultArray);
}
KOALA_INTEROP_2(TextBlob_GetFirstBaseline, KBoolean, KNativePointer, KFloat*)

KBoolean impl_TextBlob_GetLastBaseline(KNativePointer textBlobPtr, KFloat resultArray[1]) {
  return graphics::textblob::getLastBaseline(graphics_ptr<SkTextBlob>(textBlobPtr), resultArray);
}
KOALA_INTEROP_2(TextBlob_GetLastBaseline, KBoolean, KNativePointer, KFloat*)

KNativePointer impl_TextBlobIter_Create(KNativePointer textBlobPtr) {
  return graphics_register_ptr<TextBlobIter>(new TextBlobIter(graphics_ptr<SkTextBlob>(textBlobPtr)));
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_Create, KNativePointer, KNativePointer)

static void deleteTextBlobIter(TextBlobIter* ptr) {
    graphics_unregister_ptr(ptr);
    delete ptr;
}

KNativePointer impl_TextBlobIter_GetFinalizer() {
    return fnPtr<TextBlobIter>(&deleteTextBlobIter);
}
KOALA_INTEROP_DIRECT_0(TextBlobIter_GetFinalizer, KNativePointer)

KBoolean impl_TextBlobIter_Fetch(KNativePointer iterPtr) {
    return graphics_ptr<TextBlobIter>(iterPtr)->fetch();
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_Fetch, KBoolean, KNativePointer)

KBoolean impl_TextBlobIter_HasNext(KNativePointer iterPtr) {
    return graphics_ptr<TextBlobIter>(iterPtr)->hasNext();
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_HasNext, KBoolean, KNativePointer)

KNativePointer impl_TextBlobIter_GetTypeface(KNativePointer iterPtr) {
    return graphics_register_refptr(graphics_ptr<TextBlobIter>(iterPtr)->getTypeface().release());
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_GetTypeface, KNativePointer, KNativePointer)

KInt impl_TextBlobIter_GetGlyphCount(KNativePointer iterPtr) {
    return static_cast<KInt>(graphics_ptr<TextBlobIter>(iterPtr)->getGlyphCount());
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_GetGlyphCount, KInt, KNativePointer)

KInteropBuffer impl_TextBlobIter_GetGlyphs(KNativePointer iterPtr, KInt max) {
    auto instance = graphics_ptr<TextBlobIter>(iterPtr);
    uint16_t* result = new uint16_t[static_cast<size_t>(max)];
    size_t glyphCount = instance->writeGlyphs(result, static_cast<size_t>(max));
    return KInteropBuffer(static_cast<KLong>(glyphCount * sizeof(uint16_t)), result);
}
KOALA_INTEROP_2(TextBlobIter_GetGlyphs, KInteropBuffer, KNativePointer, KInt)
