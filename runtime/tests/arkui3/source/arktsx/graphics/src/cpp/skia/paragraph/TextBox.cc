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
#include "RefCnt.h"

using namespace std;
using namespace skia::textlayout;

KNativePointer impl_paragraph_TextBox_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(paragraph_TextBox_GetFinalizer, KNativePointer)

typedef std::vector<TextBox> TextBoxArray;

KInt impl_paragraph_TextBox_GetArraySize(KNativePointer blob) {
    return static_cast<KInt>(ptr<TextBoxArray>(blob)->size());
}
KOALA_INTEROP_1(paragraph_TextBox_GetArraySize, KInt, KNativePointer)

void impl_paragraph_TextBox_DisposeArray(KNativePointer blob) {
    delete ptr<TextBoxArray>(blob);
}
KOALA_INTEROP_V1(paragraph_TextBox_DisposeArray, KNativePointer)

void impl_paragraph_TextBox_GetArrayElement(KNativePointer blob, KInt index, KFloat rectangleArray[4], KInt directionArray[1]) {
    auto vect = ptr<TextBoxArray>(blob);
    auto rectangle = ptr<float>(rectangleArray);
    auto direction = ptr<int>(directionArray);

    TextBox box = vect->at(index);
    rectangle[0] = box.rect.fLeft;
    rectangle[1] = box.rect.fTop;
    rectangle[2] = box.rect.fRight;
    rectangle[3] = box.rect.fBottom;
    direction[0] = static_cast<int>(box.direction);
}
KOALA_INTEROP_V4(paragraph_TextBox_GetArrayElement, KNativePointer, KInt, KFloat*, KInt*)
