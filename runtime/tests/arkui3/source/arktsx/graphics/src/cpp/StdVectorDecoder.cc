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

#include <vector>

#include "common-interop.h"
#include "graphics-interop.h"

typedef std::vector<KNativePointer> KPointersArray;

KInt impl_StdVectorDecoder_GetArraySize(KNativePointer arrayPtr) {
    return graphics_ptr<KPointersArray>(arrayPtr)->size();
}
KOALA_INTEROP_1(StdVectorDecoder_GetArraySize, KInt, KNativePointer)

KNativePointer impl_StdVectorDecoder_ReleaseElement(KNativePointer arrayPtr, KInt index) {
    auto vec = graphics_ptr<KPointersArray>(arrayPtr);
    auto res = vec->at(index);
    vec->at(index) = nullptr;
    return res;
}
KOALA_INTEROP_2(StdVectorDecoder_ReleaseElement, KNativePointer, KNativePointer, KInt)

typedef void (*dtor_ptr)(void*);

void impl_StdVectorDecoder_DisposeArray(KNativePointer arrayPtr, KNativePointer disposePtr) {
    auto vec = graphics_ptr<KPointersArray>(arrayPtr);
    if (disposePtr != nullptr) {
        auto dtor = reinterpret_cast<dtor_ptr>(disposePtr);

        while (!vec->empty()) {
            auto res = vec->back();
            if (res != nullptr) {
                dtor(res);
            }

            vec->pop_back();
        }
    }

    delete vec;
}
KOALA_INTEROP_V2(StdVectorDecoder_DisposeArray, KNativePointer, KNativePointer)
