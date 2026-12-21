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

#include "checker/accessorResolution.h"
#include "checker/checker.h"
#include "checker/declarations.h"
#include "checker/signatureMatch.h"
#include "checker/signatureRelations.h"
#include "checker/types/ets/methodType.h"
#include "checker/types/ets/objectType.h"
#include "checker/types/typeRelation.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"

#include <algorithm>

namespace ark::es2panda::checker {

AccessorResolution::AccessorResolution(Signature const *getter, Signature const *setter)
    : getter_(getter), setter_(setter)
{
    ES2PANDA_ASSERT(getter == nullptr ||
                    (getter->ArgCount() <= 1U && !getter->HasSignatureFlag(SignatureFlags::SETTER)));
    ES2PANDA_ASSERT(setter == nullptr || ((setter->ArgCount() == 1U || setter->ArgCount() == 2U) &&
                                          !setter->HasSignatureFlag(SignatureFlags::GETTER)));
}

StoreOperand GetStoreOperand(ir::Expression *target, Type *extracted)
{
    if (extracted != nullptr) {
        return extracted;
    }
    auto *parent = target->Parent();
    if (parent->IsAssignmentExpression() &&
        parent->AsAssignmentExpression()->OperatorType() == lexer::TokenType::PUNCTUATOR_SUBSTITUTION) {
        return parent->AsAssignmentExpression()->Right();
    }
    // A compound update converts the computed result back to its read type.
    ES2PANDA_ASSERT(target->TsType() != nullptr);
    return target;
}

static bool IsOrdinaryAccessor(Signature const *signature, AccessorKind kind)
{
    auto flag = kind == AccessorKind::GETTER ? SignatureFlags::GETTER : SignatureFlags::SETTER;
    return signature->HasSignatureFlag(flag) && !signature->IsExtensionAccessor();
}

bool HasOrdinaryAccessor(MethodType const *method, AccessorKind kind)
{
    return std::any_of(method->CallSignatures().begin(), method->CallSignatures().end(), [kind](auto *signature) {
        return IsOrdinaryAccessor(signature, kind);
    });
}

static bool CoversGetterContract(Checker *checker, Signature const *candidate, Signature const *contract)
{
    if (candidate == contract) {
        return true;
    }
    if (!checker->Relation()->IsSubtypeOf(candidate->ReturnType(), contract->ReturnType()) ||
        (contract->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE) &&
         !candidate->HasSignatureFlag(SignatureFlags::THIS_RETURN_TYPE))) {
        return false;
    }
    if (candidate->Function() == contract->Function()) {
        return true;
    }
    auto *candidateOwner = candidate->Owner();
    auto *contractOwner = contract->Owner();
    if (candidateOwner == nullptr || contractOwner == nullptr || candidateOwner->GetDeclNode() == nullptr ||
        contractOwner->GetDeclNode() == nullptr || candidateOwner->GetDeclNode() == contractOwner->GetDeclNode()) {
        return false;
    }
    // Interface-property lowering gives optional fields an absent-read default
    // body. That body still represents a property contract, not a competing user
    // implementation. The result check above must discharge every inherited
    // contract before one generated getter can represent their common read.
    return IsDerivedFromDeclaration(candidateOwner, contractOwner->GetDeclNode()) ||
           contract->HasSignatureFlag(SignatureFlags::ABSTRACT) ||
           (contract->HasFunction() && contract->Function()->IsInterfaceProperty());
}

Signature const *ResolveOrdinaryGetter(Checker *checker, MethodType const *method,
                                        lexer::SourcePosition const &position)
{
    // Malformed declarations already have declaration diagnostics. They cannot
    // supply a read operation, even when they are the only getter in the group.
    for (auto *signature : method->CallSignatures()) {
        if (IsOrdinaryAccessor(signature, AccessorKind::GETTER) &&
            (!signature->Params().empty() ||
             signature->RestVar() != nullptr)) {
            return nullptr;
        }
    }
    bool found = false;
    for (auto *candidate : method->CallSignatures()) {
        if (!IsOrdinaryAccessor(candidate, AccessorKind::GETTER)) {
            continue;
        }
        found = true;
        candidate = ResolveInferredReturnType(checker, candidate);
        // A representative is usable only after proving that it discharges ALL
        // inherited read contracts. A first getter match cannot establish that;
        // write operations are selected independently against their operands.
        bool coversAll = std::all_of(method->CallSignatures().begin(), method->CallSignatures().end(),
                                    [checker, candidate](auto *contract) {
            return !IsOrdinaryAccessor(contract, AccessorKind::GETTER) ||
                   CoversGetterContract(checker, candidate, ResolveInferredReturnType(checker, contract));
        });
        if (coversAll) {
            return candidate;
        }
    }
    if (found) {
        checker->LogError(diagnostic::AMBIGUOUS_REFERENCE, {method->Name()}, position);
    }
    return nullptr;
}

static bool SetterOverrides(Checker *checker, Signature const *candidate, Signature const *base)
{
    auto *owner = candidate->Owner();
    auto *baseOwner = base->Owner();
    return owner != nullptr && baseOwner != nullptr && owner->GetDeclNode() != nullptr &&
           baseOwner->GetDeclNode() != nullptr && owner->GetDeclNode() != baseOwner->GetDeclNode() &&
           IsDerivedFromDeclaration(owner, baseOwner->GetDeclNode()) &&
           SignatureParametersIdentical(checker->Relation(), base, candidate);
}

Signature const *ResolveOrdinarySetter(Checker *checker, MethodType const *method, StoreOperand value,
                                       ir::Expression *use)
{
    ArenaVector<Signature const *> candidates(checker->Allocator()->Adapter());
    for (auto *signature : method->CallSignatures()) {
        if (!IsOrdinaryAccessor(signature, AccessorKind::SETTER)) {
            continue;
        }
        // Invalid source declarations already carry their syntax diagnostics.
        if (signature->Params().size() != 1U || signature->RestVar() != nullptr) {
            return nullptr;
        }
        bool overridden = std::any_of(method->CallSignatures().begin(), method->CallSignatures().end(),
                                      [checker, signature](auto *other) {
            return IsOrdinaryAccessor(other, AccessorKind::SETTER) && other->Params().size() == 1U &&
                   other->RestVar() == nullptr && SetterOverrides(checker, other, signature);
        });
        if (!overridden) {
            candidates.push_back(signature);
        }
    }
    if (candidates.empty()) {
        return nullptr;
    }
    if (candidates.size() == 1U) {
        // There is no overload decision. The assignment checker validates the
        // actual value against this operation's parameter, including literals.
        return candidates.front();
    }
    // A narrower setter can coexist with an inherited broader setter. These
    // are overloads, not competing implementations of one input contract. Use
    // the actual written value to select the operation, just as for a method
    // call; never choose a representative by vector order or fabricated types.
    ArenaVector<ir::Expression *> arguments(checker->Allocator()->Adapter());
    if (auto *extracted = std::get_if<Type *>(&value)) {
        auto match =
            MatchArgumentsWithValues(checker, Span<Signature const *const>(candidates), arguments, {extracted, 1}, use);
        return match ? match->applied : nullptr;
    }
    arguments.push_back(std::get<ir::Expression *>(value));
    auto match = checker->MatchOrderSignatures(Span<Signature const *const>(candidates), arguments, use, method->Name().Utf8());
    return match ? match->applied : nullptr;
}

}  // namespace ark::es2panda::checker
