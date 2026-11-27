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

#include "checker/checker.h"
#include "checker/signatureRelations.h"
#include "checker/typeErasure.h"
#include "checker/types/signature.h"
#include "checker/types/typeRelation.h"
#include "ir/base/scriptFunction.h"

namespace ark::es2panda::checker {
RuntimeSignature::RuntimeSignature(Signature const *signature)
    : header(signature->HasFunction() ? signature->Function()->Signature() : signature),
      declaration(header->HasFunction() && header->Function()->BridgeDeclaration() != nullptr
                      ? header->Function()->BridgeDeclaration() : header)
{
}

bool RuntimeSignatureOverrides(TypeRelation *relation, Signature const *base, Signature const *derived)
{
    return RuntimeSignatureOverrides(relation, RuntimeSignature(base), RuntimeSignature(derived));
}

bool RuntimeSignatureOverrides(TypeRelation *relation, RuntimeSignature const &baseView,
                                 RuntimeSignature const &derivedView)
{
    auto *base = baseView.header;
    auto *derived = derivedView.header;
    if (base->ArgCount() != derived->ArgCount() || base->HasRestParameter() != derived->HasRestParameter()) {
        return false;
    }
    auto *baseOrigin = baseView.declaration;
    auto *derivedOrigin = derivedView.declaration;
    if (baseOrigin->ArgCount() != base->ArgCount() || derivedOrigin->ArgCount() != derived->ArgCount() ||
        baseOrigin->HasRestParameter() != base->HasRestParameter() ||
        derivedOrigin->HasRestParameter() != derived->HasRestParameter()) {
        return false;
    }
    // Read the actual checked header. The origin determines primitive/reference
    // conventions, including reference slots of generic and compound types.
    // Replacing an adapter's whole signature with its origin would hide missing
    // parameters, rest slots and erroneous bound substitutions in its AST.
    RuntimeTypeQuery query(relation->GetChecker()->Types());
    auto parameter = [&query](Type const *type, Type const *original) -> RuntimeType const & {
        auto const &slot = query.Get(original, RuntimeTypeUse::DECLARATION_PARAMETER);
        return query.Get(type, slot.kind == RuntimeType::Kind::PRIMITIVE ? RuntimeTypeUse::DECLARATION_PARAMETER
                                                                        : RuntimeTypeUse::VALUE);
    };
    auto result = [&query](Type const *type, Type const *original) -> RuntimeType const & {
        auto const &slot = query.Get(original, RuntimeTypeUse::DECLARATION_RETURN);
        return query.Get(type, slot.kind == RuntimeType::Kind::PRIMITIVE ? RuntimeTypeUse::DECLARATION_RETURN
                                                                        : RuntimeTypeUse::RETURN);
    };
    // The VM accepts a never return for every base return type.
    if (!derived->ReturnType()->IsNeverType() &&
        !relation->IsRuntimeSubtypeOf(result(derived->ReturnType(), derivedOrigin->ReturnType()),
                                      result(base->ReturnType(), baseOrigin->ReturnType()))) {
        return false;
    }
    for (size_t i = 0; i < base->ArgCount(); ++i) {
        if (!relation->IsRuntimeSubtypeOf(parameter(base->Params()[i]->TsType(), baseOrigin->Params()[i]->TsType()),
                                          parameter(derived->Params()[i]->TsType(), derivedOrigin->Params()[i]->TsType()))) {
            return false;
        }
    }
    return !base->HasRestParameter() ||
           relation->IsRuntimeSubtypeOf(parameter(base->RestVar()->TsType(), baseOrigin->RestVar()->TsType()),
                                         parameter(derived->RestVar()->TsType(), derivedOrigin->RestVar()->TsType()));
}

}  // namespace ark::es2panda::checker
