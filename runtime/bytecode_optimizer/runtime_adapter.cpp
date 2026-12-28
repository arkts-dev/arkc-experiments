/*
 * Copyright (c) 2024-2025 Huawei Device Co., Ltd.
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

#include "bytecode_optimizer/runtime_adapter.h"
#include "assembler/assembly-function.h"
#include "runtime/include/method.h"

namespace ark {

// CC-OFFNXT(G.NAM.03) false positive
static bool IsEqual(panda_file::MethodDataAccessor mda, std::initializer_list<panda_file::Type::TypeId> shorties,
                    std::initializer_list<std::string_view> refTypes)
{
    bool equal = true;
    auto shortyIt = shorties.begin();
    auto refTypeIt = refTypes.begin();
    auto &pf = mda.GetPandaFile();

    auto visitType = [&equal, &shorties, &shortyIt, &refTypes, &refTypeIt, &pf](panda_file::Type type,
                                                                                panda_file::File::EntityId classId) {
        if (!equal) {
            return;
        }
        if (shortyIt == shorties.end() || *shortyIt++ != type.GetId()) {
            equal = false;
            return;
        }
        if (type.IsReference() &&
            (refTypeIt == refTypes.end() || *refTypeIt++ != utf::Mutf8AsCString(pf.GetStringData(classId).data))) {
            equal = false;
        }
    };
    mda.EnumerateTypesInProto(visitType, true);  // true for skipThis
    return equal && shortyIt == shorties.end() && refTypeIt == refTypes.end();
}

static bool IsEqual(const pandasm::Function &method, std::initializer_list<panda_file::Type::TypeId> types,
                    std::initializer_list<std::string_view> references)
{
    auto type = types.begin();
    auto reference = references.begin();
    auto matches = [&](const pandasm::Type &actual) {
        if (type == types.end() || *type++ != actual.GetId()) {
            return false;
        }
        return actual.GetId() != panda_file::Type::TypeId::REFERENCE ||
               (reference != references.end() && *reference++ == actual.GetDescriptor());
    };
    if (!matches(method.returnType)) {
        return false;
    }
    for (size_t i = method.IsStatic() ? 0U : 1U; i < method.params.size(); ++i) {
        if (!matches(method.params[i].type)) {
            return false;
        }
    }
    return type == types.end() && reference == references.end();
}

#include "generated/get_intrinsic_id.inc"

RuntimeInterface::IntrinsicId BytecodeOptimizerRuntimeAdapter::GetIntrinsicId(std::string_view owner,
                                                                            std::string_view name,
                                                                            panda_file::MethodDataAccessor method)
{
    return MatchIntrinsic(owner, name, method);
}

RuntimeInterface::IntrinsicId BytecodeRuntimeAdapter::LookupIntrinsic(std::string_view owner, std::string_view name,
                                                                    const pandasm::Function &method)
{
    return MatchIntrinsic(owner, name, method);
}

}  // namespace ark
