/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#ifndef ANI_CONV_H
#define ANI_CONV_H

#include "convertors-ani.h"

template<>
struct InteropTypeConverter<KLong*> {
    using InteropType = ani_fixedarray_long;

    static KLong* convertFrom(ani_env* env, InteropType value);
    static InteropType convertTo(ani_env* env, KLong* value) = delete;
    static void release(ani_env* env, InteropType value, KLong* converted);
};

/**
 * Read-only view of a typed native array obtained from an ANI FixedArray.
 */
template <typename T>
struct KArray {
    const T* data;
    size_t length;
};

template<>
struct InteropTypeConverter<KArray<KInt>> {
    using InteropType = ani_fixedarray_int;
    static KArray<KInt> convertFrom(ani_env* env, InteropType value);
    static InteropType convertTo(ani_env* env, KArray<KInt> value) = delete;
    static void release(ani_env* env, InteropType value, KArray<KInt> converted);
};

template<>
struct InteropTypeConverter<KArray<KLong>> {
    using InteropType = ani_fixedarray_long;
    static KArray<KLong> convertFrom(ani_env* env, InteropType value);
    static InteropType convertTo(ani_env* env, KArray<KLong> value) = delete;
    static void release(ani_env* env, InteropType value, KArray<KLong> converted);
};

#endif // ANI_CONV_H
