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
#include "checker/checker.h"
#include "checker/types/signature.h"
#include "util/helpers.h"

namespace ark::es2panda::checker {
// this function intentionally ignores relation->Result
static bool MethodSignaturesAreCompatible(TypeRelation *relation, bool checkIdentical, Signature const *super,
                                          Signature const *sub)
{
    if (sub->ArgCount() != super->ArgCount()) {
        return false;
    }

    if (sub->HasRestParameter() != super->HasRestParameter()) {
        return false;
    }

    auto const areCompatible = [relation, checkIdentical](Type const *superT, Type const *subT) -> bool {
        return checkIdentical ? relation->IsIdenticalTo(superT, subT) : relation->IsSupertypeOf(superT, subT);
    };
    if (!relation->NoReturnTypeCheck() && !areCompatible(super->ReturnType(), sub->ReturnType())) {
        return false;
    }

    for (size_t idx = 0; idx < sub->ArgCount(); ++idx) {
        if (!areCompatible(sub->Params()[idx]->TsType(), super->Params()[idx]->TsType())) {
            return false;
        }
    }

    return !sub->HasRestParameter() || relation->IsIdenticalTo(sub->RestVar()->TsType(), super->RestVar()->TsType());
}

static bool SignatureIsSubtypeOf(TypeRelation *relation, Signature const *sub, Signature const *super)
{
    if (sub->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER) !=
        super->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER)) {
        return false;
    }

    return MethodSignaturesAreCompatible(relation, !relation->IsOverridingCheck(), super, sub);
}

static bool IsCoveredByDetailedCheck(TypeRelation *relation, Signature *super, Signature *sub)
{
    auto *checker = relation->GetChecker();
    SavedTypeRelationFlagsContext trCtx(relation, TypeRelationFlag::IN_ASSIGNMENT_CONTEXT);

    auto const checkCompatibility = [relation](Type *subT, Type *superT) -> bool {
        if (subT->IsTypeError() || superT->IsTypeError()) {
            return false;
        }

        if (subT == superT) {
            return true;
        }

        if (relation->IsAssignableTo(superT, subT)) {
            return true;
        }

        return (relation->IsLegalBoxedPrimitiveConversion(subT, superT));
    };

    if (!relation->NoReturnTypeCheck()) {
        if (!checkCompatibility(super->ReturnType(), sub->ReturnType())) {
            return false;
        }
    }

    size_t const argsToProcess =
        std::max(sub->ArgCount(), super->ArgCount()) + (sub->HasRestParameter() || super->HasRestParameter());

    for (size_t idx = 0; idx < argsToProcess; ++idx) {
        Type *subParamType = nullptr;
        Type *superParamType = nullptr;

        if (idx < sub->ArgCount()) {
            subParamType = sub->Params()[idx]->TsType();
        } else if (sub->HasRestParameter() && util::Helpers::IsArrayType(sub->RestVar()->TsType())) {
            subParamType = checker->GetElementTypeOfArray(sub->RestVar()->TsType());
        } else {
            return false;
        }

        if (idx < super->ArgCount()) {
            superParamType = super->Params()[idx]->TsType();
        } else if (super->HasRestParameter() && util::Helpers::IsArrayType(super->RestVar()->TsType())) {
            superParamType = checker->GetElementTypeOfArray(super->RestVar()->TsType());
        } else {
            break;
        }

        if (!checkCompatibility(subParamType, superParamType)) {
            return false;
        }
    }

    return true;
}

static bool SignatureIsCovered(TypeRelation *relation, Signature *sub, Signature *super)
{
    if (sub->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER) !=
        super->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER)) {
        return false;
    }

    if (sub->GetSignatureInfo()->typeParams.size() != super->GetSignatureInfo()->typeParams.size()) {
        return false;
    }

    if (sub->MinArgCount() > super->MinArgCount()) {
        return false;
    }

    if (super->HasRestParameter() && !sub->HasRestParameter()) {
        return false;
    }

    return IsCoveredByDetailedCheck(relation, super, sub);
}

bool CheckTypeParameterConstraints(TypeRelation *relation, ArenaVector<Type *> const &typeParameters1,
                                   ArenaVector<Type *> const &typeParameters2)
{
    auto const paramNumber = typeParameters1.size();
    if (paramNumber != typeParameters2.size()) {
        return false;
    }

    if (paramNumber > 0U) {
        relation->PreventCaching();
        for (std::size_t i = 0U; i < paramNumber; ++i) {
            auto const *const c1 = typeParameters1[i]->AsTypeParameter()->GetConstraintType();
            auto const *const c2 = typeParameters2[i]->AsTypeParameter()->GetConstraintType();
            if (!relation->IsSupertypeOf(c1, c2)) {  // contravariance check
                return false;
            }
        }
    }
    return true;
}

bool SignatureIsIdenticalTo(TypeRelation *relation, Signature const *source, Signature const *target)
{
    if (source == target) {
        return relation->Result(true);
    }

    relation->Result(false);
    if (relation->Result(SignatureIsSubtypeOf(relation, target, source))) {
        if (relation->Result(SignatureIsSubtypeOf(relation, source, target))) {
            return relation->Result(true);
        }
    }
    return relation->Result(false);
}

bool SignatureIsSupertypeOf(TypeRelation *relation, Signature const *super, Signature const *sub)
{
    if (super == sub) {
        return relation->Result(true);
    }

    relation->Result(false);
    relation->Result(SignatureIsSubtypeOf(relation, sub, super));
    return relation->IsTrue();
}

bool SignatureIsCoveredBy(TypeRelation *relation, Signature *super, Signature *sub)
{
    if (super == sub) {
        return relation->Result(true);
    }

    relation->Result(false);
    relation->Result(SignatureIsCovered(relation, sub, super));
    return relation->IsTrue();
}

}  // namespace ark::es2panda::checker
