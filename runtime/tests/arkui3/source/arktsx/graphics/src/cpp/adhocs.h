/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

#ifndef ADHOCS_H
#define ADHOCS_H

#include "ani.h"
#include "interop-logging.h"
#include "interop-utils.h"
#include "koala-types.h"

template<>
struct InteropTypeConverter<const KInt*> {
    using InteropType = ani_fixedarray_int;
    static const KInt* convertFrom(ani_env* env, InteropType value)
    {
        if (!value)
            return nullptr;
        ani_size length = 0;
        CHECK_ANI_FATAL(env, env->FixedArray_GetLength(value, &length));
        KInt* data = new KInt[length];
        CHECK_ANI_FATAL(env, env->FixedArray_GetRegion_Int(value, 0, length, (ani_int*)data));
        return data;
    }
    static InteropType convertTo(ani_env* env, const KInt* value) = delete;
    static void release(ani_env* env, InteropType value, const KInt* converted)
    {
        // For const input, just clean up the temporary allocation
        // Don't sync back to managed array
        delete[] converted;
    }
};

template<>
struct InteropTypeConverter<const KByte*> {
    using InteropType = ani_fixedarray_byte;
    static const KByte* convertFrom(ani_env* env, InteropType value)
    {
        if (!value)
            return nullptr;
        ani_size length = 0;
        CHECK_ANI_FATAL(env, env->FixedArray_GetLength(value, &length));
        KByte* data = new KByte[length];
        if (length > 0) {
            CHECK_ANI_FATAL(env, env->FixedArray_GetRegion_Byte(value, 0, length, (ani_byte*)data));
        }
        return data;
    }
    static InteropType convertTo(ani_env* env, const KByte* value) = delete;
    static void release(ani_env* env, InteropType value, const KByte* converted)
    {
        // For const input, just clean up the temporary allocation
        // Don't sync back to managed array
        delete[] converted;
    }
};


#endif // ADHOCS_H
