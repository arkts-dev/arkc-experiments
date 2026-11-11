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

#include "ir/ts/tsTypeParameterInstantiation.h"
#include "typeRelationContext.h"

#include <vector>

#include "checker/types/type.h"

namespace ark::es2panda::checker {

// Both contexts share the conversion sequence; invocation additionally permits widening
// after unboxing a reference source. These are conversions, not subtype facts.
static bool CheckConversion(TypeRelation *relation, Type *source, Type *target, bool isInvocation)
{
    auto *checker = relation->GetChecker()->AsETSChecker();
    if (!relation->IsAssignableTo(source, target)) {
        if (relation->IsLegalBoxedPrimitiveConversion(target, source)) {
            relation->Result(true);
        }
        if (!relation->IsTrue() && source->IsETSObjectType() && !target->IsETSObjectType()) {
            if (isInvocation) {
                checker->CheckUnboxedSourceTypeWithWideningAssignable(relation, source, target);
            } else {
                checker->CheckUnboxedTypesAssignable(relation, source, target);
            }
        }
        if (target->IsETSObjectType() && !relation->IsTrue()) {
            checker->CheckBoxedSourceTypeAssignable(relation, source, target);
        }
    }
    return relation->IsTrue();
}

AssignmentContext::AssignmentContext(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                                     const lexer::SourcePosition &pos, std::optional<util::DiagnosticWithParams> diag,
                                     TypeRelationFlag flags)
{
    ES2PANDA_ASSERT(target != nullptr);
    ES2PANDA_ASSERT(node != nullptr);
    ES2PANDA_ASSERT(source != nullptr);
    TypeRelationContext const context(relation, node, TypeRelationFlag::IN_ASSIGNMENT_CONTEXT | flags);
    auto *checker = relation->GetChecker()->AsETSChecker();
    if (util::Helpers::IsArrayType(target) && node->IsArrayExpression()) {
        assignable_ = checker->ValidateArrayTypeInitializerByElement(node->AsArrayExpression(), target);
        return;
    }

    assignable_ = CheckConversion(relation, source, target, false);
    if (!assignable_ && diag.has_value()) {
        relation->RaiseError(diag->kind, diag->params, pos);
    }
}

InvocationContext::InvocationContext(TypeRelation *relation, ir::Expression *node, Type *source, Type *target,
                                     const lexer::SourcePosition &pos,
                                     const std::optional<util::DiagnosticWithParams> &diag,
                                     TypeRelationFlag initialFlags)
{
    TypeRelationContext const context(relation, node, initialFlags);
    invocable_ = CheckConversion(relation, source, target, true);
    if (!invocable_ && diag.has_value()) {
        relation->RaiseError(diag->kind, diag->params, pos);
    }
}

bool InstantiationContext::ValidateTypeArguments(ETSObjectType *type, ir::TSTypeParameterInstantiation *typeArgs,
                                                 const lexer::SourcePosition &pos)
{
    if (checker_->HasStatus(CheckerStatus::IN_INSTANCEOF_CONTEXT)) {
        if (typeArgs != nullptr) {
            checker_->LogError(diagnostic::INSTANCEOF_ERASED, {type->Name()}, pos);
        } else {
            result_ = type;
            return true;
        }
    }
    if (!checker_->CheckNumberOfTypeArguments(type, typeArgs, pos)) {
        result_ = checker_->GlobalTypeError();
        return true;
        // the return value 'true' of this function let Instantiationcontext constructor return immediately.
    }
    if (type->TypeArguments().empty()) {
        result_ = type;
        return true;
    }
    return false;
}

template <typename Container>
static Substitution CreateInstantiationSubstitution(ETSChecker *checker, ETSObjectType *type, Container &typeArgTypes)
{
    auto const &typeParams = type->TypeArguments();

    while (typeArgTypes.size() < typeParams.size()) {
        typeArgTypes.push_back(typeParams.at(typeArgTypes.size()));
    }

    auto substitution = Substitution {};
    for (size_t idx = 0; idx < typeParams.size(); idx++) {
        if (!substitution.empty()) {
            typeArgTypes[idx] = typeArgTypes[idx]->Substitute(checker->Relation(), &substitution);
        }
        if (!typeParams[idx]->IsETSTypeParameter()) {
            continue;
        }
        checker->EmplaceSubstituted(&substitution, typeParams[idx]->AsETSTypeParameter(), typeArgTypes[idx]);
    }

    return substitution;
}

// CC-OFFNXT(huge_depth[C++]) solid logic
void InstantiationContext::InstantiateType(ETSObjectType *type, ir::TSTypeParameterInstantiation *typeArgs)
{
    std::vector<Type *> typeArgTypes;
    typeArgTypes.reserve(type->TypeArguments().size());

    if (typeArgs != nullptr) {
        for (auto *const it : typeArgs->Params()) {
            auto *paramType = it->GetType(checker_);
            ES2PANDA_ASSERT(paramType != nullptr);
            if (paramType->IsTypeError()) {
                result_ = paramType;
                return;
            }
            ES2PANDA_ASSERT(!paramType->IsETSPrimitiveType());
            typeArgTypes.push_back(paramType);
        }
    }

    while (typeArgTypes.size() < type->TypeArguments().size()) {
        Type *defaultType = nullptr;
        if (type->TypeArguments().at(typeArgTypes.size())->IsETSTypeParameter()) {
            defaultType = type->TypeArguments().at(typeArgTypes.size())->AsETSTypeParameter()->GetDefaultType();
        } else {
            defaultType = type->TypeArguments().at(typeArgTypes.size());
        }

        if (defaultType != nullptr && !defaultType->IsTypeError()) {
            typeArgTypes.emplace_back(defaultType);
        } else {
            ES2PANDA_ASSERT(checker_->IsAnyError());
            typeArgTypes.emplace_back(checker_->GlobalETSObjectType());
        }
    }

    auto pos = (typeArgs == nullptr) ? type->Variable()->Declaration()->Node()->Range().start : typeArgs->Range().start;
    InstantiateType(type, CreateInstantiationSubstitution(checker_, type, typeArgTypes), pos);
    ES2PANDA_ASSERT(result_->IsETSObjectType());
    result_->AsETSObjectType()->AddObjectFlag(ETSObjectFlags::NO_OPTS);
}

static void CheckInstantiationConstraints(ETSChecker *checker, ArenaVector<Type *> const &typeParams,
                                          const Substitution *substitution, lexer::SourcePosition pos)
{
    auto relation = checker->Relation();

    for (auto const type : typeParams) {
        if (!type->IsETSTypeParameter()) {
            continue;
        }
        auto typeParam = type->AsETSTypeParameter();
        auto typeArg = typeParam->Substitute(relation, substitution);
        if (typeArg->IsTypeError()) {
            continue;
        }
        ES2PANDA_ASSERT(typeArg->IsETSReferenceType());
        auto constraint = typeParam->GetConstraintType()->Substitute(relation, substitution);
        if (!relation->IsSupertypeOf(constraint, typeArg)) {
            checker->LogError(diagnostic::TYPEARG_TYPEPARAM_SUBTYPING, {typeArg, constraint}, pos);
        }
    }
}

void ConstraintCheckScope::TryCheckConstraints()
{
    if (Unlock()) {
        auto &records = checker_->PendingConstraintCheckRecords();
        for (auto const &[typeParams, substitution, pos] : records) {
            CheckInstantiationConstraints(checker_, *typeParams, &substitution, pos);
        }
        records.clear();
    }
}

void InstantiationContext::InstantiateType(ETSObjectType *type, ArenaVector<Type *> &&typeArgTypes,
                                           const lexer::SourcePosition &pos)
{
    InstantiateType(type, CreateInstantiationSubstitution(checker_, type, typeArgTypes), pos);
}

void InstantiationContext::InstantiateType(ETSObjectType *type, Substitution &&substitution,
                                           const lexer::SourcePosition &pos)
{
    auto const &typeParams = type->TypeArguments();
    ConstraintCheckScope ctScope(checker_);
    result_ = type->Substitute(checker_->Relation(), &substitution)->AsETSObjectType();
    checker_->PendingConstraintCheckRecords().emplace_back(&typeParams, std::move(substitution), pos);

    result_->AddTypeFlag(TypeFlag::GENERIC);
    ctScope.TryCheckConstraints();
}

}  // namespace ark::es2panda::checker
