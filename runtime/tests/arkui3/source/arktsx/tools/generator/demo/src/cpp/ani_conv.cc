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

#include "ani_conv.h"

KLong* InteropTypeConverter<KLong*>::convertFrom(ani_env* env, InteropType value)
{
    if (!value) {
        return nullptr;
    }
    ani_boolean isNull;
    CHECK_ANI_FATAL(env, env->Reference_IsNullishValue(value, &isNull));
    if (isNull) {
        return nullptr;
    }

    ani_size length;
    CHECK_ANI_FATAL(env, env->FixedArray_GetLength(value, &length));
    KLong* data = new KLong[length];
    CHECK_ANI_FATAL(env, env->FixedArray_GetRegion_Long(value, 0, length, (ani_long*)data));
    return data;
}

void InteropTypeConverter<KLong*>::release(ani_env* env, InteropType value, KLong* converted)
{
    if (converted) {
        ani_size length;
        CHECK_ANI_FATAL(env, env->FixedArray_GetLength(value, &length));
        CHECK_ANI_FATAL(env, env->FixedArray_SetRegion_Long(value, 0, length, (ani_long*)converted));
        delete[] converted;
    }
}

KArray<KInt> InteropTypeConverter<KArray<KInt>>::convertFrom(ani_env* env, InteropType value)
{
    if (!value)
        return { nullptr, 0 };
    ani_size length;
    CHECK_ANI_FATAL(env, env->FixedArray_GetLength(value, &length));
    KInt* data = new KInt[length];
    CHECK_ANI_FATAL(env, env->FixedArray_GetRegion_Int(value, 0, length, (ani_int*)data));
    return { data, length };
}

void InteropTypeConverter<KArray<KInt>>::release(ani_env* env, InteropType value, KArray<KInt> converted)
{
    delete[] converted.data;
}

KArray<KLong> InteropTypeConverter<KArray<KLong>>::convertFrom(ani_env* env, InteropType value)
{
    if (!value)
        return { nullptr, 0 };
    ani_size length;
    CHECK_ANI_FATAL(env, env->FixedArray_GetLength(value, &length));
    KLong* data = new KLong[length];
    CHECK_ANI_FATAL(env, env->FixedArray_GetRegion_Long(value, 0, length, (ani_long*)data));
    return { data, length };
}

void InteropTypeConverter<KArray<KLong>>::release(ani_env* env, InteropType value, KArray<KLong> converted)
{
    delete[] converted.data;
}
