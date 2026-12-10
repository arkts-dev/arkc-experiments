/**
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

#ifndef PANDA_PLUGINS_ETS_ANI_RETIRED_SLOTS_TEST_H
#define PANDA_PLUGINS_ETS_ANI_RETIRED_SLOTS_TEST_H

#include <cstddef>
#include <gtest/gtest.h>
#include "plugins/ets/runtime/ani/ani.h"

namespace ark::ets::ani::testing {

// ABI indices from the ANI v1 table before retirement, including its initial four reserved entries.
// NOLINTBEGIN(readability-magic-numbers)
static_assert(offsetof(__ani_interaction_api, PromiseResolver_Reject) == 388 * sizeof(void *));
static_assert(offsetof(__ani_interaction_api, reserved4) == 389 * sizeof(void *));
static_assert(offsetof(__ani_interaction_api, reserved13) == 398 * sizeof(void *));
static_assert(offsetof(__ani_interaction_api, Class_BindStaticNativeMethods) == 399 * sizeof(void *));
static_assert(offsetof(__ani_interaction_api, Primitive_Unbox_Double) == 415 * sizeof(void *));
// NOLINTEND(readability-magic-numbers)

inline void CheckRetiredSlots(ani_env *env)
{
    const auto *api = env->c_api;
    ani_ref ref {};
    ASSERT_EQ(env->GetUndefined(&ref), ANI_OK);
    ani_ref result = ref;
    ani_boolean flag = ANI_TRUE;
    // Explicitly exercise the ABI slots rather than any public operation. They must not inspect even null arguments.
    EXPECT_EQ(api->reserved4(env, nullptr, nullptr, &flag), ANI_ERROR);
    EXPECT_EQ(flag, ANI_TRUE);
    EXPECT_EQ(api->reserved5(env, nullptr, nullptr, &result), ANI_ERROR);
    EXPECT_EQ(api->reserved6(env, nullptr, nullptr, nullptr), ANI_ERROR);
    EXPECT_EQ(api->reserved7(env, nullptr, 0, &result), ANI_ERROR);
    EXPECT_EQ(api->reserved8(env, nullptr, 0, nullptr), ANI_ERROR);
    EXPECT_EQ(api->reserved9(env, nullptr, nullptr, &result), ANI_ERROR);
    EXPECT_EQ(api->reserved10(env, nullptr, nullptr, nullptr), ANI_ERROR);
    EXPECT_EQ(api->reserved11(env, nullptr, 0, nullptr, &result), ANI_ERROR);
    EXPECT_EQ(api->reserved12(env, nullptr, nullptr, 0, nullptr, &result), ANI_ERROR);
    EXPECT_EQ(api->reserved13(env, nullptr, 0, nullptr, &result), ANI_ERROR);
    EXPECT_EQ(result, ref);
    ani_boolean pending = ANI_TRUE;
    ASSERT_EQ(env->ExistUnhandledError(&pending), ANI_OK);
    EXPECT_EQ(pending, ANI_FALSE);

    // Exercise a retained entry following the reserved span through both dispatch tables.
    constexpr ani_int VALUE = 42;
    ani_object boxed {};
    ASSERT_EQ(env->Primitive_Box_Int(VALUE, &boxed), ANI_OK);
    ani_int value {};
    ASSERT_EQ(env->Primitive_Unbox_Int(boxed, &value), ANI_OK);
    EXPECT_EQ(value, VALUE);
    ASSERT_EQ(env->Reference_Delete(boxed), ANI_OK);
    ASSERT_EQ(env->Reference_Delete(ref), ANI_OK);
}

}  // namespace ark::ets::ani::testing

#endif  // PANDA_PLUGINS_ETS_ANI_RETIRED_SLOTS_TEST_H
