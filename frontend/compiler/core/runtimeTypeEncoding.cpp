/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

#include "checker/typeErasure.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/signature.h"
#include "compiler/core/runtimeTypeEncoding.h"
#include "generated/signatures.h"
#include "ir/base/scriptFunction.h"
#include "ir/expressions/identifier.h"
#include "libarkbase/utils/utf.h"
#include "libarkfile/class_data_accessor-inl.h"
#include "libarkfile/proto_data_accessor-inl.h"
#include "util/es2pandaMacros.h"
#include "util/nameMangler.h"

#include <vector>

namespace ark::es2panda::compiler {

pandasm::Type EncodeRuntimeType(checker::RuntimeType const &type)
{
    ES2PANDA_ASSERT(type.kind != checker::RuntimeType::Kind::INVALID);
    auto const &base = type.kind == checker::RuntimeType::Kind::ARRAY ? *type.members[0] : type;
    return pandasm::Type(base.name.Mutf8(), type.rank);
}

static pandasm::Type AbiType(checker::Type const *type, checker::RuntimeTypeUse use)
{
    auto const &view = checker::RuntimeTypeQuery(type->Domain()).Get(type, use);
    return view.kind == checker::RuntimeType::Kind::INVALID ? pandasm::Type {} : EncodeRuntimeType(view);
}

static bool MatchesPrototype(panda_file::MethodDataAccessor &method, std::vector<pandasm::Type> const &expected)
{
    size_t index = 0;
    bool matches = true;
    auto const &file = method.GetPandaFile();
    method.EnumerateTypesInProto([&](panda_file::Type actual, panda_file::File::EntityId reference) {
        if (index >= expected.size()) {
            matches = false;
            return;
        }
        auto const &type = expected[index++];
        if (actual.GetId() != type.GetId()) {
            matches = false;
        } else if (!actual.IsPrimitive() &&
                   type.GetDescriptor() != utf::Mutf8AsCString(file.GetStringData(reference).data)) {
            matches = false;
        }
    });
    return matches && index == expected.size();
}

bool HasMethodEntry(panda_file::File const &file, checker::Signature const *source)
{
    auto *function = source->Function();
    if (source->Owner() == nullptr || function->Id() == nullptr) {
        return false;
    }

    using Use = checker::RuntimeTypeUse;
    auto receiver = AbiType(source->Owner(), Use::VALUE);
    auto record = receiver.GetDescriptor();
    if (record.empty()) {
        return false;
    }
    auto classId = file.GetClassId(utf::CStringAsMutf8(record.c_str()));
    if (!classId.IsValid() || file.IsExternal(classId)) {
        return false;
    }

    bool isStatic = source->HasSignatureFlag(checker::SignatureFlags::STATIC);
    std::vector<pandasm::Type> expected;
    expected.reserve(source->ArgCount() + (isStatic ? 1U : 2U));
    expected.push_back(AbiType(source->ReturnType(), Use::DECLARATION_RETURN));
    if (!isStatic) {
        expected.push_back(std::move(receiver));
    }
    for (auto *parameter : source->Params()) {
        expected.push_back(AbiType(parameter->TsType(), Use::DECLARATION_PARAMETER));
    }

    if (source->HasRestParameter()) {
        expected.push_back(AbiType(source->RestVar()->TsType(), Use::DECLARATION_PARAMETER));
    }
    auto name = function->IsConstructor() ? std::string(Signatures::CTOR)
                                          : util::NameMangler::MethodName(function, function->Id()->Name());
    size_t matches = 0;
    panda_file::ClassDataAccessor {file, classId}.EnumerateMethods([&](panda_file::MethodDataAccessor &method) {
        if (!method.IsExternal() && method.IsStatic() == isStatic && method.IsVarArgs() == source->HasRestParameter() &&
            (method.GetCodeId().has_value() || method.IsAbstract()) &&
            name == utf::Mutf8AsCString(method.GetName().data) && MatchesPrototype(method, expected)) {
            ++matches;
        }
    });
    return matches == 1;
}
}  // namespace ark::es2panda::compiler
