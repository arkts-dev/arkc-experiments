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
static Signature *EnhanceArrowSubstitution(TypeRelation *relation, Signature *super, Signature *sub)
{
    auto checker = relation->GetChecker();
    auto substitution = Substitution {};

    auto const enhance = [checker, sub, &substitution](Type *param, Type *arg) {
        return checker->EnhanceSubstitutionForType(sub->GetSignatureInfo()->typeParams, param, arg, &substitution);
    };
    for (size_t ix = 0; ix < sub->ArgCount(); ix++) {
        if (!enhance(sub->GetSignatureInfo()->params[ix]->TsType(), super->GetSignatureInfo()->params[ix]->TsType())) {
            return nullptr;
        }
    }

    if (!enhance(sub->ReturnType(), super->ReturnType())) {
        return nullptr;
    }

    if (super->RestVar() != nullptr) {
        if (!enhance(sub->RestVar()->TsType(), super->RestVar()->TsType())) {
            return nullptr;
        }
    }

    return sub->Substitute(relation, &substitution);
}

bool ArrowSignatureIsSupertypeOf(TypeRelation *relation, Signature *super, Signature *sub)
{
    if (super->MinArgCount() < sub->MinArgCount()) {
        return false;
    }

    if (super->ArgCount() < sub->ArgCount()) {
        return false;
    }

    if ((sub->RestVar() != nullptr && super->RestVar() == nullptr)) {
        return false;
    }

    if (!sub->GetSignatureInfo()->typeParams.empty()) {
        sub = EnhanceArrowSubstitution(relation, super, sub);
        if (sub == nullptr) {
            return false;
        }
    }

    for (size_t idx = 0; idx < sub->ArgCount(); idx++) {
        if (!relation->IsSupertypeOf(sub->Params()[idx]->TsType(), super->Params()[idx]->TsType())) {
            return false;
        }
    }

    // Check additional parameters in super when sub has rest parameter
    if (sub->RestVar() != nullptr && super->ArgCount() > sub->ArgCount()) {
        ES2PANDA_ASSERT(super->RestVar() != nullptr);
        auto *subRestType = sub->RestVar()->TsType();
        // Get element type of sub's rest parameter
        auto *checker = relation->GetChecker();
        auto *subRestElementType =
            !subRestType->IsTupleType() ? checker->GetElementTypeOfArray(subRestType) : checker->GlobalAnyType();
        for (size_t idx = sub->ArgCount(); idx < super->ArgCount(); idx++) {
            if (!relation->IsSupertypeOf(subRestElementType, super->Params()[idx]->TsType())) {
                return false;
            }
        }
    }
    if (super->RestVar() != nullptr && sub->RestVar() != nullptr &&
        !relation->IsSupertypeOf(sub->RestVar()->TsType(), super->RestVar()->TsType())) {
        return false;
    }
    if (!relation->IsSupertypeOf(super->ReturnType(), sub->ReturnType())) {
        return false;
    }
    return true;
}

static bool IsCoveredByDetailedCheck(TypeRelation *relation, Signature *super, Signature *sub, bool checkReturn)
{
    auto *checker = relation->GetChecker();
    // Signature coverage compares types; it must not convert the caller's expression.

    auto const checkCompatibility = [relation](Type *subT, Type *superT) -> bool {
        if (subT->IsTypeError() || superT->IsTypeError()) {
            return false;
        }

        if (subT == superT) {
            return true;
        }

        return relation->IsAssignableTo(superT, subT);
    };

    if (checkReturn) {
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

static bool SignatureIsCovered(TypeRelation *relation, Signature *sub, Signature *super, bool checkReturn)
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

    return IsCoveredByDetailedCheck(relation, super, sub, checkReturn);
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
    source->CheckDomain(relation->GetChecker()->Types());
    target->CheckDomain(relation->GetChecker()->Types());
    return source == target || (SignatureParametersIdentical(relation, source, target) &&
                                relation->IsIdenticalTo(source->ReturnType(), target->ReturnType()));
}

bool SignatureIsSupertypeOf(TypeRelation *relation, Signature const *super, Signature const *sub)
{
    return SignatureIsIdenticalTo(relation, super, sub);
}

bool SignatureParametersIdentical(TypeRelation *relation, Signature const *first, Signature const *second)
{
    if (first->ArgCount() != second->ArgCount() || first->HasRestParameter() != second->HasRestParameter() ||
        first->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER) !=
            second->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER)) {
        return false;
    }
    for (size_t i = 0; i < first->ArgCount(); ++i) {
        if (!relation->IsIdenticalTo(first->Params()[i]->TsType(), second->Params()[i]->TsType())) {
            return false;
        }
    }
    return !first->HasRestParameter() || relation->IsIdenticalTo(first->RestVar()->TsType(), second->RestVar()->TsType());
}

bool SignatureParametersCanOverride(TypeRelation *relation, Signature const *base, Signature const *derived)
{
    if (base->ArgCount() != derived->ArgCount() || base->HasRestParameter() != derived->HasRestParameter() ||
        base->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER) !=
            derived->HasSignatureFlag(SignatureFlags::GETTER_OR_SETTER)) {
        return false;
    }
    for (size_t i = 0; i < base->ArgCount(); ++i) {
        if (!relation->IsSupertypeOf(derived->Params()[i]->TsType(), base->Params()[i]->TsType())) {
            return false;
        }
    }
    return !base->HasRestParameter() || relation->IsIdenticalTo(base->RestVar()->TsType(), derived->RestVar()->TsType());
}

bool SignatureCanOverride(TypeRelation *relation, Signature const *base, Signature const *derived)
{
    return SignatureParametersCanOverride(relation, base, derived) &&
           relation->IsSupertypeOf(base->ReturnType(), derived->ReturnType());
}

bool RuntimeSignatureOverrides(TypeRelation *relation, Signature const *base, Signature const *derived)
{
    auto declaration = [](Signature const *signature) {
        if (signature->HasSignatureFlag(SignatureFlags::BRIDGE)) {
            auto *origin = signature->Function()->OriginalNode();
            if (origin != nullptr && origin->IsScriptFunction()) {
                return static_cast<Signature const *>(origin->AsScriptFunction()->Signature());
            }
        }
        return signature;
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
    auto *checker = relation->GetChecker();
    auto parameter = [checker](Type const *type) { return checker->MaybeUnboxType(const_cast<Type *>(type)); };
    auto result = [&](Type const *type) { return type->IsUndefinedType() ? checker->GlobalVoidType() : parameter(type); };
    // The VM accepts a never return for every base return type.
    if (!derived->ReturnType()->IsNeverType() &&
        !relation->IsRuntimeSupertypeOf(result(base->ReturnType()), result(derived->ReturnType()))) {
        return false;
    }
    for (size_t i = 0; i < base->ArgCount(); ++i) {
        if (!relation->IsRuntimeSupertypeOf(parameter(derived->Params()[i]->TsType()),
                                             parameter(base->Params()[i]->TsType()))) {
            return false;
        }
    }
    return !base->HasRestParameter() ||
           relation->IsRuntimeSupertypeOf(parameter(derived->RestVar()->TsType()),
                                          parameter(base->RestVar()->TsType()));
}

bool SignatureParametersCoveredBy(TypeRelation *relation, Signature *super, Signature *sub)
{
    return SignatureIsCovered(relation, sub, super, false);
}

bool SignatureIsCoveredBy(TypeRelation *relation, Signature *super, Signature *sub)
{
    super->CheckDomain(relation->GetChecker()->Types());
    sub->CheckDomain(relation->GetChecker()->Types());
    return super == sub || SignatureIsCovered(relation, sub, super, true);
}

}  // namespace ark::es2panda::checker
