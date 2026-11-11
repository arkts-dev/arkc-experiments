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

#include "ir/expressions/conditionalExpression.h"
#include "ir/ets/etsNewClassInstanceExpression.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/astNodeFlags.h"
#include "ir/typeNode.h"
#include "etsEnumType.h"

#include "checker/ETSchecker.h"
#include "checker/ets/conversion.h"
#include "checker/types/ets/etsUnionType.h"
#include "checker/types/type.h"

namespace ark::es2panda::checker {

void ETSEnumType::SetEnumType(ir::TypeNode *typeNode, ETSChecker *checker) noexcept
{
    ES2PANDA_ASSERT(typeNode != nullptr);
    ES2PANDA_ASSERT(checker != nullptr);

    typeNode->Check(checker);
    enumType_ = typeNode->GetType(checker);
}

Type *ETSEnumType::Underlying() const
{
    return SuperType()->TypeArguments()[0];
}

static void SetGenerateValueOfFlag(TypeRelation *relation)
{
    if (relation->GetNode() == nullptr) {
        return;
    }

    if (!relation->GetNode()->TsType()->IsETSUnionType()) {
        relation->GetNode()->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        return;
    }

    if (relation->GetNode()->IsConditionalExpression()) {
        auto consequent = relation->GetNode()->AsConditionalExpression()->Consequent();
        auto alternate = relation->GetNode()->AsConditionalExpression()->Alternate();
        if (consequent->TsType()->IsETSEnumType()) {
            consequent->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        }
        if (alternate->TsType()->IsETSEnumType()) {
            alternate->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        }
    }
}

bool ETSStringEnumType::AssignmentSource(TypeRelation *relation, Type *target)
{
    bool result = false;
    if (target->IsETSObjectType() && target->AsETSObjectType()->IsGlobalETSObjectType()) {
        result = true;
    } else if (target->IsETSStringType()) {
        result = true;
        if (relation->GetNode() != nullptr) {
            SetGenerateValueOfFlag(relation);
        }
    } else if (target->IsETSUnionType()) {
        auto &unionConstituentTypes = target->AsETSUnionType()->ConstituentTypes();
        for (auto *constituentType : unionConstituentTypes) {
            if (relation->IsIdenticalTo(this, constituentType)) {
                result = true;
                break;
            }
        }
    }
    relation->Result(result);
    return relation->IsTrue();
}

void ETSStringEnumType::AssignmentTarget(TypeRelation *relation, Type *source)
{
    relation->IsIdenticalTo(this, source) ? relation->Result(true) : relation->Result(false);
}

void ETSStringEnumType::Cast(TypeRelation *const relation, Type *const target)
{
    if (relation->IsIdenticalTo(this, target)) {
        relation->Result(true);
        return;
    }
    if (target->IsETSStringType()) {
        relation->RaiseError(diagnostic::ENUM_CONVERSION_ERROR_TO, {this, target, target},
                             relation->GetNode()->Start());
        relation->Result(true);
        return;
    }
    conversion::Forbidden(relation);
}

void ETSStringEnumType::CastTarget(TypeRelation *relation, Type *source)
{
    if (source->IsETSStringType()) {
        relation->RaiseError(diagnostic::ENUM_CONVERSION_ERROR_FROM, {source, this}, relation->GetNode()->Start());
        relation->Result(true);
        return;
    }
    conversion::Forbidden(relation);
}

[[nodiscard]] bool ETSStringEnumType::CheckBuiltInType(const ETSChecker *checker, ETSObjectFlags flag) const noexcept
{
    if (enumType_ != nullptr) {
        return enumType_->AsETSObjectType()->HasObjectFlag(flag);
    }

    return checker->GlobalBuiltinETSStringType() != nullptr;
}

bool ETSNumericEnumType::AssignmentSource(TypeRelation *relation, Type *target)
{
    bool result = false;
    if (target->IsETSObjectType()) {
        if (target->AsETSObjectType()->IsGlobalETSObjectType() ||
            target->AsETSObjectType()->Name() == compiler::Signatures::NUMERIC) {
            result = true;
        } else if (EnumAnnotedType() != nullptr || target->IsBuiltinNumeric()) {
            auto *checker = relation->GetChecker()->AsETSChecker();
            Type *elementType = nullptr;
            if (EnumAnnotedType() != nullptr) {
                elementType = EnumAnnotedType()->AsETSObjectType();
            } else {
                elementType = Underlying();
            }
            elementType->AssignmentSource(relation, target);
            if (!relation->IsTrue()) {
                auto unboxedElementType = checker->MaybeUnboxType(elementType);
                checker->CheckUnboxedTypeWidenable(relation, target, unboxedElementType);
            }
            if (relation->IsTrue()) {
                result = true;
                SetGenerateValueOfFlag(relation);
            }
        }
    } else if (target->HasTypeFlag(TypeFlag::ETS_NUMERIC)) {
        auto *checker = relation->GetChecker()->AsETSChecker();
        if (relation->IsLegalBoxedPrimitiveConversion(checker->MaybeBoxType(target), this)) {
            result = true;
            SetGenerateValueOfFlag(relation);
        }
    } else if (target->IsETSUnionType()) {
        auto &unionConstituentTypes = target->AsETSUnionType()->ConstituentTypes();
        for (auto *constituentType : unionConstituentTypes) {
            if (relation->IsIdenticalTo(this, constituentType)) {
                result = true;
                break;
            }
        }
    }
    relation->Result(result);
    return relation->IsTrue();
}

void ETSNumericEnumType::AssignmentTarget(TypeRelation *relation, Type *source)
{
    relation->IsIdenticalTo(this, source) ? relation->Result(true) : relation->Result(false);
}

void ETSNumericEnumType::Cast(TypeRelation *const relation, Type *const target)
{
    if (relation->IsIdenticalTo(this, target)) {
        relation->Result(true);
        return;
    }
    if (target->HasTypeFlag(TypeFlag::ETS_NUMERIC) || target->IsBuiltinNumeric()) {
        relation->RaiseError(diagnostic::ENUM_CONVERSION_ERROR_TO, {this, target, target},
                             relation->GetNode()->Start());
        relation->Result(true);
        return;
    }
    conversion::Forbidden(relation);
}

void ETSNumericEnumType::CastTarget(TypeRelation *relation, Type *source)
{
    if (source->IsIntType() || source->IsBuiltinNumeric()) {
        relation->RaiseError(diagnostic::ENUM_CONVERSION_ERROR_FROM, {source, this}, relation->GetNode()->Start());
        relation->Result(true);
        return;
    }
    conversion::Forbidden(relation);
}

[[nodiscard]] bool ETSNumericEnumType::CheckBuiltInType(const ETSChecker *checker, ETSObjectFlags flag) const noexcept
{
    if (enumType_ != nullptr) {
        return enumType_->AsETSObjectType()->HasObjectFlag(flag);
    }

    return checker->GlobalIntBuiltinType() != nullptr;
}

[[nodiscard]] bool ETSNumericEnumType::NonAnnotedHasDouble(ETSChecker *checker) const
{
    ES2PANDA_ASSERT(EnumAnnotedType() == nullptr);
    auto underlyingUnboxed = checker->MaybeUnboxType(Underlying());
    return underlyingUnboxed->IsDoubleType() || underlyingUnboxed->IsFloatType();
}
void ETSEnumType::InitElementsShortcuts(ir::ClassDefinition *declNode)
{
    ArenaVector<util::StringView> membersNames(Allocator()->Adapter());
    for (auto item : declNode->OrigEnumDecl()->Members()) {
        membersNames.push_back(item->AsTSEnumMember()->Name());
    }
    for (auto name : membersNames) {
        for (auto elem : declNode->Body()) {
            if (elem->AsClassElement()->Key()->AsIdentifier()->Name() == name) {
                membersValues_.push_back(
                    elem->AsClassElement()->Value()->AsETSNewClassInstanceExpression()->GetArguments()[1]);
                break;
            }
        }
    }
    auto membersValues = Span {membersValues_};
    ES2PANDA_ASSERT(membersValues.size() == membersNames.size());
    for (size_t i = 0; i < membersNames.size(); i++) {
        memberNameToOrdinal_.insert({membersNames[i], i});
        ES2PANDA_ASSERT(membersValues[i]->IsStringLiteral() || membersValues[i]->IsNumberLiteral());
    }
}

}  // namespace ark::es2panda::checker
