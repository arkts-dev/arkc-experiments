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

#include "checker/signatureRelations.h"
#include "checker/typeErasure.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "ir/base/scriptFunction.h"

#include <cstddef>

namespace ark::es2panda::checker {
RuntimeSignature::RuntimeSignature(Signature const *signature)
    : header(signature->HasFunction() ? signature->Function()->Signature() : signature),
      declaration(header->HasFunction() && header->Function()->BridgeDeclaration() != nullptr
                      ? header->Function()->BridgeDeclaration() : header)
{
}

// A source rest parameter occupies one emitted slot, including a tuple rest.
// Its source argument positions and varargs metadata are not VM prototype slots.
static size_t RuntimeParameterCount(Signature const *signature)
{
    return signature->ArgCount() + (signature->HasRestParameter() ? 1U : 0U);
}

static Type const *RuntimeParameterType(Signature const *signature, size_t index)
{
    return index < signature->ArgCount() ? signature->Params()[index]->TsType() : signature->RestVar()->TsType();
}

static bool HaveSameRuntimeParameterCount(RuntimeSignature const &first, RuntimeSignature const &second)
{
    auto count = RuntimeParameterCount(first.header);
    return count == RuntimeParameterCount(second.header) && count == RuntimeParameterCount(first.declaration) &&
           count == RuntimeParameterCount(second.declaration);
}

static RuntimeType const &RuntimeParameter(RuntimeTypeQuery &query, RuntimeSignature const &view, size_t index)
{
    auto *original = RuntimeParameterType(view.declaration, index);
    auto const &slot = query.Get(original, RuntimeTypeUse::DECLARATION_PARAMETER);
    if (view.header == view.declaration) {
        return slot;
    }
    return query.Get(RuntimeParameterType(view.header, index), slot.kind == RuntimeType::Kind::PRIMITIVE
                                                                   ? RuntimeTypeUse::DECLARATION_PARAMETER
                                                                   : RuntimeTypeUse::VALUE);
}

static RuntimeType const &RuntimeResult(RuntimeTypeQuery &query, RuntimeSignature const &view)
{
    auto const &slot = query.Get(view.declaration->ReturnType(), RuntimeTypeUse::DECLARATION_RETURN);
    if (view.header == view.declaration) {
        return slot;
    }
    return query.Get(view.header->ReturnType(), slot.kind == RuntimeType::Kind::PRIMITIVE
                                                    ? RuntimeTypeUse::DECLARATION_RETURN
                                                    : RuntimeTypeUse::RETURN);
}

bool RuntimeSignatureParametersIdentical(RuntimeSignature const &first, RuntimeSignature const &second)
{
    second.header->CheckDomain(first.header->Domain());
    if (!HaveSameRuntimeParameterCount(first, second)) {
        return false;
    }
    // These are emitted key comparisons, including error-recovery spellings.
    // Equal keys do not establish a source relation or prove an invalid type.
    RuntimeTypeQuery query(first.header->Domain());
    for (size_t index = 0; index < RuntimeParameterCount(first.header); ++index) {
        if (RuntimeParameter(query, first, index).name != RuntimeParameter(query, second, index).name) {
            return false;
        }
    }
    return true;
}

bool RuntimeSignatureIsIdenticalTo(RuntimeSignature const &first, RuntimeSignature const &second)
{
    if (!RuntimeSignatureParametersIdentical(first, second)) {
        return false;
    }
    RuntimeTypeQuery query(first.header->Domain());
    return RuntimeResult(query, first).name == RuntimeResult(query, second).name;
}

bool RuntimeSignatureOverrides(Signature const *base, Signature const *derived)
{
    return RuntimeSignatureOverrides(RuntimeSignature(base), RuntimeSignature(derived));
}

bool RuntimeSignatureOverrides(RuntimeSignature const &base, RuntimeSignature const &derived)
{
    auto const &types = base.header->Domain();
    derived.header->CheckDomain(types);
    if (!HaveSameRuntimeParameterCount(base, derived)) {
        return false;
    }
    // Read the checked header; its declaration determines the calling convention.
    // Do not substitute an applied source signature or erase a generic slot into
    // an unboxed bound. The source prefix/rest distinction is irrelevant here.
    RuntimeTypeQuery query(types);
    auto const &result = RuntimeResult(query, derived);
    // A VM novalue return overrides every return slot. Source emptiness alone
    // does not change a generic declaration's reference return convention.
    if (result.kind != RuntimeType::Kind::NON_RETURNING &&
        !TypeRelation::IsRuntimeSubtypeOf(types, result, RuntimeResult(query, base))) {
        return false;
    }
    for (size_t index = 0; index < RuntimeParameterCount(base.header); ++index) {
        if (!TypeRelation::IsRuntimeSubtypeOf(types, RuntimeParameter(query, base, index),
                                              RuntimeParameter(query, derived, index))) {
            return false;
        }
    }
    return true;
}

}  // namespace ark::es2panda::checker
