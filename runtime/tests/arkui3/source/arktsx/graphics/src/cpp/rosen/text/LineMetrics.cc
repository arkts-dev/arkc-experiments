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

typedef std::vector<OH_Drawing_LineMetrics> MetricsArray;

static void deleteRosenData(OH_Drawing_LineMetrics* instance) {
    graphics_unregister_ptr(instance);
    delete instance;
}

KNativePointer impl_paragraph_LineMetrics_GetFinalizer() {
    return fnPtr<OH_Drawing_LineMetrics>(&deleteRosenData);;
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
    ints[0] = lm.startIndex;
    ints[1] = lm.endIndex;
    ints[2] = 0; // fEndExcludingWhitespaces: Not available in OH_Drawing_LineMetrics ?
    ints[3] = 0; // fEndIncludingNewline: Not available in OH_Drawing_LineMetrics ?
    ints[4] = 0; // fHardBreak: Not available in OH_Drawing_LineMetrics ?
    ints[5] = index;

    floats[0] = lm.ascender;
    floats[1] = lm.descender;
    floats[2] = 0; // fUnscaledAscent: Not available in OH_Drawing_LineMetrics ?
    floats[3] = lm.height;
    floats[4] = lm.width;
    floats[5] = lm.x;
    floats[6] = 0; // fBaseline: Not available in OH_Drawing_LineMetrics ?
}
KOALA_INTEROP_V4(paragraph_LineMetrics_GetArrayElement, KNativePointer, KInt, KInt*, KFloat*)

void impl_paragraph_LineMetrics_SetStartIndex(KNativePointer lmPtr, KInt value) {
    ptr<OH_Drawing_LineMetrics>(lmPtr)->startIndex = static_cast<size_t>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetStartIndex, KNativePointer, KInt)

KInt impl_paragraph_LineMetrics_GetStartIndex(KNativePointer lmPtr) {
    return static_cast<KInt>(ptr<OH_Drawing_LineMetrics>(lmPtr)->startIndex);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetStartIndex, KInt, KNativePointer)

void impl_paragraph_LineMetrics_SetEndIndex(KNativePointer lmPtr, KInt value) {
    ptr<OH_Drawing_LineMetrics>(lmPtr)->endIndex = static_cast<size_t>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetEndIndex, KNativePointer, KInt)

KInt impl_paragraph_LineMetrics_GetEndIndex(KNativePointer lmPtr) {
    return static_cast<KInt>(ptr<OH_Drawing_LineMetrics>(lmPtr)->endIndex);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetEndIndex, KInt, KNativePointer)

void impl_paragraph_LineMetrics_SetEndExcludingWhitespaces(KNativePointer lmPtr, KInt value) {
    // ptr<OH_Drawing_LineMetrics>(lmPtr)->fEndExcludingWhitespaces = static_cast<size_t>(value);
    LOGI("OHOS Rosen, LineMetrics_SetEndExcludingWhitespaces is not implemented");
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetEndExcludingWhitespaces, KNativePointer, KInt)

KInt impl_paragraph_LineMetrics_GetEndExcludingWhitespaces(KNativePointer lmPtr) {
    LOGI("OHOS Rosen, LineMetrics_GetEndExcludingWhitespaces is not implemented, returning 0");
    return 0; // static_cast<KInt>(ptr<OH_Drawing_LineMetrics>(lmPtr)->fEndExcludingWhitespaces);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetEndExcludingWhitespaces, KInt, KNativePointer)

void impl_paragraph_LineMetrics_SetEndIncludingNewline(KNativePointer lmPtr, KInt value) {
    LOGI("OHOS Rosen, LineMetrics_SetEndIncludingNewline is not implemented");
    // ptr<OH_Drawing_LineMetrics>(lmPtr)->fEndIncludingNewline = static_cast<size_t>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetEndIncludingNewline, KNativePointer, KInt)

KInt impl_paragraph_LineMetrics_GetEndIncludingNewline(KNativePointer lmPtr) {
    LOGI("OHOS Rosen, LineMetrics_GetEndIncludingNewline is not implemented, returning 0");
    return 0; // static_cast<KInt>(ptr<OH_Drawing_LineMetrics>(lmPtr)->fEndIncludingNewline);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetEndIncludingNewline, KInt, KNativePointer)

void impl_paragraph_LineMetrics_SetIsHardBreak(KNativePointer lmPtr, KBoolean value) {
    LOGI("OHOS Rosen, LineMetrics_SetIsHardBreak is not implemented");
    // ptr<OH_Drawing_LineMetrics>(lmPtr)->fHardBreak = static_cast<bool>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetIsHardBreak, KNativePointer, KBoolean)

KBoolean impl_paragraph_LineMetrics_GetIsHardBreak(KNativePointer lmPtr) {
    LOGI("OHOS Rosen, LineMetrics_GetIsHardBreak is not implemented, returning 0");
    return 0; // static_cast<KBoolean>(ptr<OH_Drawing_LineMetrics>(lmPtr)->fHardBreak);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetIsHardBreak, KBoolean, KNativePointer)

void impl_paragraph_LineMetrics_SetAscent(KNativePointer lmPtr, KFloat value) {
    ptr<OH_Drawing_LineMetrics>(lmPtr)->ascender = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetAscent, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetAscent(KNativePointer lmPtr) {
    return static_cast<KFloat>(ptr<OH_Drawing_LineMetrics>(lmPtr)->ascender);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetAscent, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetDescent(KNativePointer lmPtr, KFloat value) {
    ptr<OH_Drawing_LineMetrics>(lmPtr)->descender = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetDescent, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetDescent(KNativePointer lmPtr) {
    return static_cast<KFloat>(ptr<OH_Drawing_LineMetrics>(lmPtr)->descender);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetDescent, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetUnscaledAscent(KNativePointer lmPtr, KFloat value) {
    LOGI("OHOS Rosen, LineMetrics_SetUnscaledAscent is not implemented");
    // ptr<OH_Drawing_LineMetrics>(lmPtr)->fUnscaledAscent = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetUnscaledAscent, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetUnscaledAscent(KNativePointer lmPtr) {
    LOGI("OHOS Rosen, LineMetrics_GetUnscaledAscent is not implemented, returning 0");
    return 0; // static_cast<KFloat>(ptr<OH_Drawing_LineMetrics>(lmPtr)->fUnscaledAscent);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetUnscaledAscent, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetHeight(KNativePointer lmPtr, KFloat value) {
    ptr<OH_Drawing_LineMetrics>(lmPtr)->height = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetHeight, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetHeight(KNativePointer lmPtr) {
    return static_cast<KFloat>(ptr<OH_Drawing_LineMetrics>(lmPtr)->height);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetHeight, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetWidth(KNativePointer lmPtr, KFloat value) {
    ptr<OH_Drawing_LineMetrics>(lmPtr)->width = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetWidth, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetWidth(KNativePointer lmPtr) {
    return static_cast<KFloat>(ptr<OH_Drawing_LineMetrics>(lmPtr)->width);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetWidth, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetLeft(KNativePointer lmPtr, KFloat value) {
    ptr<OH_Drawing_LineMetrics>(lmPtr)->x = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetLeft, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetLeft(KNativePointer lmPtr) {
    return static_cast<KFloat>(ptr<OH_Drawing_LineMetrics>(lmPtr)->x);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetLeft, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetBaseline(KNativePointer lmPtr, KFloat value) {
    LOGI("OHOS Rosen, LineMetrics_SetBaseline is not implemented");
    // ptr<OH_Drawing_LineMetrics>(lmPtr)->fBaseline = static_cast<double>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetBaseline, KNativePointer, KFloat)

KFloat impl_paragraph_LineMetrics_GetBaseline(KNativePointer lmPtr) {
    LOGI("OHOS Rosen, LineMetrics_GetBaseline is not implemented, returning 0");
    return 0; // static_cast<KFloat>(ptr<OH_Drawing_LineMetrics>(lmPtr)->fBaseline);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetBaseline, KFloat, KNativePointer)

void impl_paragraph_LineMetrics_SetLineNumber(KNativePointer lmPtr, KInt value) {
    LOGI("OHOS Rosen, LineMetrics_SetLineNumber is not implemented");
    // ptr<OH_Drawing_LineMetrics>(lmPtr)->fLineNumber = static_cast<size_t>(value);
}
KOALA_INTEROP_DIRECT_V2(paragraph_LineMetrics_SetLineNumber, KNativePointer, KInt)

KInt impl_paragraph_LineMetrics_GetLineNumber(KNativePointer lmPtr) {
    LOGI("OHOS Rosen, LineMetrics_GetLineNumber is not implemented, returning 0");
    return 0; // static_cast<KInt>(ptr<OH_Drawing_LineMetrics>(lmPtr)->fLineNumber);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetLineNumber, KInt, KNativePointer)

KFloat impl_paragraph_LineMetrics_GetLineHeight(KNativePointer lmPtr) {
    auto lm = ptr<OH_Drawing_LineMetrics>(lmPtr);
    return static_cast<KFloat>(lm->ascender + lm->descender);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetLineHeight, KFloat, KNativePointer)

KFloat impl_paragraph_LineMetrics_GetRight(KNativePointer lmPtr) {
    auto lm = ptr<OH_Drawing_LineMetrics>(lmPtr);
    return static_cast<KFloat>(lm->x + lm->width);
}
KOALA_INTEROP_DIRECT_1(paragraph_LineMetrics_GetRight, KFloat, KNativePointer)

