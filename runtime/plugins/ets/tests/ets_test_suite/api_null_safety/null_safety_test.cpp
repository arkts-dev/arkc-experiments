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

#include <ani.h>

#include <array>

static ani_ref Leak(ani_env *env)
{
    ani_ref res {};
    env->GetUndefined(&res);
    return res;
}

// Exercise the internal allocator through the native test boundary, without
// exposing it to managed applications.
static ani_ref AllocateWithUndefinedType(ani_env *env)
{
    ani_namespace ns {};
    ani_function fn {};
    ani_ref result {};
    if (env->FindNamespace("arkruntime.stub", &ns) != ANI_OK ||
        env->Namespace_FindFunction(ns, "allocateFixedArray", "C{arkruntime.Type}i:C{std.core.Object}", &fn) != ANI_OK) {
        return result;
    }
    env->Function_Call_Ref(fn, &result, Leak(env), static_cast<ani_int>(1));
    return result;
}

ANI_EXPORT ani_status ANI_Constructor(ani_vm *vm, uint32_t *result)
{
    ani_env *env = nullptr;
    if (vm->GetEnv(ANI_VERSION_1, &env) != ANI_OK) {
        return ANI_ERROR;
    }

    std::array functions = {
        ani_native_function {"leakString", ":C{std.core.String}", reinterpret_cast<void *>(Leak)},
        ani_native_function {"leakClass", ":C{arkruntime.Type}", reinterpret_cast<void *>(Leak)},
        ani_native_function {"leakLinker", ":C{arkruntime.Linker}", reinterpret_cast<void *>(Leak)},
        ani_native_function {"leakClassArray", ":A{C{arkruntime.Type}}", reinterpret_cast<void *>(Leak)},
        ani_native_function {"leakByteArray", ":A{b}", reinterpret_cast<void *>(Leak)},
        ani_native_function {"allocateWithUndefinedType", ":C{std.core.Object}",
                             reinterpret_cast<void *>(AllocateWithUndefinedType)},
    };

    ani_namespace ns {};
    if (env->FindNamespace("NullSafetyTest.unsafe", &ns) != ANI_OK) {
        return ANI_ERROR;
    }
    if (env->Namespace_BindNativeFunctions(ns, functions.data(), functions.size()) != ANI_OK) {
        return ANI_ERROR;
    }

    *result = ANI_VERSION_1;
    return ANI_OK;
}
