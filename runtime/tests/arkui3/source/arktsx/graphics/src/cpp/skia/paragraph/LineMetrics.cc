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

#include "Paragraph.h"

#include "common-interop.h"
#include "graphics-interop-utils.h"

using namespace skia::textlayout;
typedef std::vector<LineMetrics> MetricsArray;

static void deleteLineMetrics(LineMetrics* p) {
    graphics_unregister_ptr(p);
    delete p;
}

KNativePointer impl_paragraph_LineMetrics_GetFinalizer() {
    return fnPtr<LineMetrics>(&deleteLineMetrics);
}
KOALA_INTEROP_DIRECT_0(paragraph_LineMetrics_GetFinalizer, KNativePointer)

KInt impl_paragraph_LineMetrics_GetArraySize(KNativePointer blob) {
    return static_cast<KInt>(ptr<MetricsArray>(blob)->size());
}
KOALA_INTEROP_1(paragraph_LineMetrics_GetArraySize, KInt, KNativePointer)

void impl_paragraph_LineMetrics_DisposeArray(KNativePointer blob) {
    delete ptr<MetricsArray>(blob);
}
KOALA_INTEROP_V1(paragraph_LineMetrics_DisposeArray, KNativePointer)

void impl_paragraph_LineMetrics_GetArrayElement(KNativePointer blob, KInt index, KInt ints[6], KFloat floats[7]) {
    auto vect = ptr<MetricsArray>(blob);

    auto lm = vect->at(index);
    ints[0] = lm.fStartIndex;
    ints[1] = lm.fEndIndex;
    ints[2] = lm.fEndExcludingWhitespaces;
    ints[3] = lm.fEndIncludingNewline;
    ints[4] = lm.fHardBreak;
    ints[5] = lm.fLineNumber;

    floats[0] = lm.fAscent;
    floats[1] = lm.fDescent;
    floats[2] = lm.fUnscaledAscent;
    floats[3] = lm.fHeight;
    floats[4] = lm.fWidth;
    floats[5] = lm.fLeft;
    floats[6] = lm.fBaseline;
}
KOALA_INTEROP_V4(paragraph_LineMetrics_GetArrayElement, KNativePointer, KInt, KInt*, KFloat*)

void impl_paragraph_LineMetrics_SetStartIndex(KNativePointer lmPtr, KInt value) {
    ptr<LineMetrics>(lmPtr)->fStartIndex = static_cast<size_t>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetStartIndex, KNativePointer, KInt)

KInt impl_paragraph_LineMetrics_GetStartIndex(KNativePointer lmPtr) {
    return static_cast<KInt>(ptr<LineMetrics>(lmPtr)->fStartIndex);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetStartIndex, KInt, KNativePointer)

void impl_paragraph_LineMetrics_SetEndIndex(KNativePointer lmPtr, KInt value) {
    ptr<LineMetrics>(lmPtr)->fEndIndex = static_cast<size_t>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetEndIndex, KNativePointer, KInt)

KInt impl_paragraph_LineMetrics_GetEndIndex(KNativePointer lmPtr) {
    return static_cast<KInt>(ptr<LineMetrics>(lmPtr)->fEndIndex);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetEndIndex, KInt, KNativePointer)

void impl_paragraph_LineMetrics_SetEndExcludingWhitespaces(KNativePointer lmPtr, KInt value) {
    ptr<LineMetrics>(lmPtr)->fEndExcludingWhitespaces = static_cast<size_t>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetEndExcludingWhitespaces, KNativePointer, KInt)

KInt impl_paragraph_LineMetrics_GetEndExcludingWhitespaces(KNativePointer lmPtr) {
    return static_cast<KInt>(ptr<LineMetrics>(lmPtr)->fEndExcludingWhitespaces);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetEndExcludingWhitespaces, KInt, KNativePointer)

void impl_paragraph_LineMetrics_SetEndIncludingNewline(KNativePointer lmPtr, KInt value) {
    ptr<LineMetrics>(lmPtr)->fEndIncludingNewline = static_cast<size_t>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetEndIncludingNewline, KNativePointer, KInt)

KInt impl_paragraph_LineMetrics_GetEndIncludingNewline(KNativePointer lmPtr) {
    return static_cast<KInt>(ptr<LineMetrics>(lmPtr)->fEndIncludingNewline);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetEndIncludingNewline, KInt, KNativePointer)

void impl_paragraph_LineMetrics_SetIsHardBreak(KNativePointer lmPtr, KBoolean value) {
    ptr<LineMetrics>(lmPtr)->fHardBreak = static_cast<bool>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetIsHardBreak, KNativePointer, KBoolean)

KBoolean impl_paragraph_LineMetrics_GetIsHardBreak(KNativePointer lmPtr) {
    return static_cast<KBoolean>(ptr<LineMetrics>(lmPtr)->fHardBreak);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetIsHardBreak, KBoolean, KNativePointer)

void impl_paragraph_LineMetrics_SetAscent(KNativePointer lmPtr, KFloat value) {
    ptr<LineMetrics>(lmPtr)->fAscent = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetAscent, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetAscent(KNativePointer lmPtr) {
    return static_cast<KFloat>(ptr<LineMetrics>(lmPtr)->fAscent);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetAscent, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetDescent(KNativePointer lmPtr, KFloat value) {
    ptr<LineMetrics>(lmPtr)->fDescent = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetDescent, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetDescent(KNativePointer lmPtr) {
    return static_cast<KFloat>(ptr<LineMetrics>(lmPtr)->fDescent);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetDescent, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetUnscaledAscent(KNativePointer lmPtr, KFloat value) {
    ptr<LineMetrics>(lmPtr)->fUnscaledAscent = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetUnscaledAscent, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetUnscaledAscent(KNativePointer lmPtr) {
    return static_cast<KFloat>(ptr<LineMetrics>(lmPtr)->fUnscaledAscent);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetUnscaledAscent, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetHeight(KNativePointer lmPtr, KFloat value) {
    ptr<LineMetrics>(lmPtr)->fHeight = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetHeight, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetHeight(KNativePointer lmPtr) {
    return static_cast<KFloat>(ptr<LineMetrics>(lmPtr)->fHeight);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetHeight, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetWidth(KNativePointer lmPtr, KFloat value) {
    ptr<LineMetrics>(lmPtr)->fWidth = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetWidth, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetWidth(KNativePointer lmPtr) {
    return static_cast<KFloat>(ptr<LineMetrics>(lmPtr)->fWidth);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetWidth, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetLeft(KNativePointer lmPtr, KFloat value) {
    ptr<LineMetrics>(lmPtr)->fLeft = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetLeft, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetLeft(KNativePointer lmPtr) {
    return static_cast<KFloat>(ptr<LineMetrics>(lmPtr)->fLeft);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetLeft, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetBaseline(KNativePointer lmPtr, KFloat value) {
    ptr<LineMetrics>(lmPtr)->fBaseline = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetBaseline, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetBaseline(KNativePointer lmPtr) {
    return static_cast<KFloat>(ptr<LineMetrics>(lmPtr)->fBaseline);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetBaseline, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetLineNumber(KNativePointer lmPtr, KInt value) {
    ptr<LineMetrics>(lmPtr)->fLineNumber = static_cast<size_t>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetLineNumber, KNativePointer, KInt)

KInt impl_paragraph_LineMetrics_GetLineNumber(KNativePointer lmPtr) {
    return static_cast<KInt>(ptr<LineMetrics>(lmPtr)->fLineNumber);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetLineNumber, KInt, KNativePointer)

KFloat impl_paragraph_LineMetrics_GetLineHeight(KNativePointer lmPtr) {
    auto lm = ptr<LineMetrics>(lmPtr);
    return static_cast<KFloat>(lm->fAscent + lm->fDescent);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetLineHeight, KFloat, KNativePointer)

KFloat impl_paragraph_LineMetrics_GetRight(KNativePointer lmPtr) {
    auto lm = ptr<LineMetrics>(lmPtr);
    return static_cast<KFloat>(lm->fLeft + lm->fWidth);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetRight, KFloat, KNativePointer)

