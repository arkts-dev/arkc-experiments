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
bool RuntimeSignatureOverrides(TypeRelation *relation, Signature const *base, Signature const *derived)
{
    auto declaration = [](Signature const *signature) {
        if (!signature->HasFunction()) {
            return signature;
        }
        auto *function = signature->Function();
        if (auto *bridge = function->BridgeDeclaration(); bridge != nullptr) {
            return bridge;
        }
        // An applied inherited view does not change its declaration's header.
        return function->Signature();
    };
    base = declaration(base);
    derived = declaration(derived);
    if (base->ArgCount() != derived->ArgCount() || base->HasRestParameter() != derived->HasRestParameter()) {
        return false;
    }
    // Bridges precede primitive lowering. Concrete boxed primitives are unboxed
    // in method headers; type parameters retain their reference bounds. Compare
    // the original declarations, since substituting a bound first changes that
    // distinction. Undefined return annotations become void headers.
    RuntimeTypeQuery query(relation->GetChecker()->Types());
    auto parameter = [&query](Type const *type) -> RuntimeType const & {
        return query.Get(type, RuntimeTypeUse::DECLARATION_PARAMETER);
    };
    auto result = [&query](Type const *type) -> RuntimeType const & {
        return query.Get(type, RuntimeTypeUse::DECLARATION_RETURN);
    };
    // The VM accepts a never return for every base return type.
    if (!derived->ReturnType()->IsNeverType() &&
        !relation->IsRuntimeSubtypeOf(result(derived->ReturnType()), result(base->ReturnType()))) {
        return false;
    }
    for (size_t i = 0; i < base->ArgCount(); ++i) {
        if (!relation->IsRuntimeSubtypeOf(parameter(base->Params()[i]->TsType()),
                                          parameter(derived->Params()[i]->TsType()))) {
            return false;
        }
    }
    return !base->HasRestParameter() ||
           relation->IsRuntimeSubtypeOf(parameter(base->RestVar()->TsType()), parameter(derived->RestVar()->TsType()));
}

}  // namespace ark::es2panda::checker
