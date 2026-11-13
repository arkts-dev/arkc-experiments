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

#include "checker/typeResolver.h"
#include "ir/astNodeHelpers.h"
#include "ir/expressions/conditionalExpression.h"
#include "ir/ets/newClassInstanceExpression.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/ts/tsEnumDeclaration.h"
#include "ir/astNodeFlags.h"
#include "ir/typeNode.h"
#include "enumType.h"

#include "checker/checker.h"
#include "checker/ets/conversion.h"
#include "checker/types/ets/unionType.h"
#include "checker/types/type.h"

namespace ark::es2panda::checker {

void EnumType::SetEnumType(ir::TypeNode *typeNode, Checker *checker) noexcept
{
    ES2PANDA_ASSERT(typeNode != nullptr);
    ES2PANDA_ASSERT(checker != nullptr);

    checker->Analyzer().CheckNode(typeNode);
    enumType_ = checker::TypeResolver(checker).Resolve(typeNode);
}

Type *EnumType::Underlying() const
{
    return SuperType()->TypeArguments()[0];
}

void EnumType::SetGenerateValueOfFlag(TypeRelation *relation)
{
    PreventRelationCaching(relation);
    if (relation->GetNode() == nullptr) {
        return;
    }

    if (!relation->GetNode()->TsType()->IsUnionType()) {
        relation->GetNode()->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        return;
    }

    if (relation->GetNode()->IsConditionalExpression()) {
        auto consequent = relation->GetNode()->AsConditionalExpression()->Consequent();
        auto alternate = relation->GetNode()->AsConditionalExpression()->Alternate();
        if (consequent->TsType()->IsEnumType()) {
            consequent->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        }
        if (alternate->TsType()->IsEnumType()) {
            alternate->AddAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
        }
    }
}

bool StringEnumType::AssignmentSource(TypeRelation *relation, Type *target)
{
    bool result = false;
    if (target->IsObjectType() && target->AsObjectType()->IsGlobalObjectType()) {
        result = true;
    } else if (target->IsStringType()) {
        result = true;
        SetGenerateValueOfFlag(relation);
    } else if (target->IsUnionType()) {
        auto &unionConstituentTypes = target->AsUnionType()->ConstituentTypes();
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

void StringEnumType::AssignmentTarget(TypeRelation *relation, Type *source)
{
    relation->IsIdenticalTo(this, source) ? relation->Result(true) : relation->Result(false);
}

void StringEnumType::Cast(TypeRelation *const relation, Type *const target)
{
    if (relation->IsIdenticalTo(this, target)) {
        relation->Result(true);
        return;
    }
    if (target->IsStringType()) {
        relation->RaiseError(diagnostic::ENUM_CONVERSION_ERROR_TO, {this, target, target},
                             relation->GetNode()->Start());
        relation->Result(true);
        return;
    }
    conversion::Forbidden(relation);
}

void StringEnumType::CastTarget(TypeRelation *relation, Type *source)
{
    if (source->IsStringType()) {
        relation->RaiseError(diagnostic::ENUM_CONVERSION_ERROR_FROM, {source, this}, relation->GetNode()->Start());
        relation->Result(true);
        return;
    }
    conversion::Forbidden(relation);
}

[[nodiscard]] bool StringEnumType::CheckBuiltInType(const Checker *checker, ObjectFlags flag) const noexcept
{
    if (enumType_ != nullptr) {
        return enumType_->AsObjectType()->HasObjectFlag(flag);
    }

    return checker->GlobalBuiltinStringType() != nullptr;
}

bool NumericEnumType::AssignmentSource(TypeRelation *relation, Type *target)
{
    bool result = false;
    if (target->IsObjectType()) {
        if (target->AsObjectType()->IsGlobalObjectType() ||
            target->AsObjectType()->Name() == compiler::Signatures::NUMERIC) {
            result = true;
        } else if (EnumAnnotedType() != nullptr || target->IsBuiltinNumeric()) {
            auto *checker = relation->GetChecker();
            Type *elementType = nullptr;
            if (EnumAnnotedType() != nullptr) {
                elementType = EnumAnnotedType()->AsObjectType();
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
    } else if (target->HasTypeFlag(TypeFlag::NUMERIC)) {
        auto *checker = relation->GetChecker();
        if (relation->IsLegalBoxedPrimitiveConversion(checker->MaybeBoxType(target), this)) {
            result = true;
            SetGenerateValueOfFlag(relation);
        }
    } else if (target->IsUnionType()) {
        auto &unionConstituentTypes = target->AsUnionType()->ConstituentTypes();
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

void NumericEnumType::AssignmentTarget(TypeRelation *relation, Type *source)
{
    relation->IsIdenticalTo(this, source) ? relation->Result(true) : relation->Result(false);
}

void NumericEnumType::Cast(TypeRelation *const relation, Type *const target)
{
    if (relation->IsIdenticalTo(this, target)) {
        relation->Result(true);
        return;
    }
    if (target->HasTypeFlag(TypeFlag::NUMERIC) || target->IsBuiltinNumeric()) {
        relation->RaiseError(diagnostic::ENUM_CONVERSION_ERROR_TO, {this, target, target},
                             relation->GetNode()->Start());
        relation->Result(true);
        return;
    }
    conversion::Forbidden(relation);
}

void NumericEnumType::CastTarget(TypeRelation *relation, Type *source)
{
    if (source->IsIntType() || source->IsBuiltinNumeric()) {
        relation->RaiseError(diagnostic::ENUM_CONVERSION_ERROR_FROM, {source, this}, relation->GetNode()->Start());
        relation->Result(true);
        return;
    }
    conversion::Forbidden(relation);
}

[[nodiscard]] bool NumericEnumType::CheckBuiltInType(const Checker *checker, ObjectFlags flag) const noexcept
{
    if (enumType_ != nullptr) {
        return enumType_->AsObjectType()->HasObjectFlag(flag);
    }

    return checker->GlobalIntBuiltinType() != nullptr;
}

[[nodiscard]] bool NumericEnumType::NonAnnotedHasDouble(Checker *checker) const
{
    ES2PANDA_ASSERT(EnumAnnotedType() == nullptr);
    auto underlyingUnboxed = checker->MaybeUnboxType(Underlying());
    return underlyingUnboxed->IsDoubleType() || underlyingUnboxed->IsFloatType();
}
void EnumType::InitElementsShortcuts(ir::ClassDefinition *declNode)
{
    ArenaVector<util::StringView> membersNames(Allocator()->Adapter());
    for (auto item : declNode->OrigEnumDecl()->Members()) {
        membersNames.push_back(item->AsTSEnumMember()->Name());
    }
    for (auto name : membersNames) {
        for (auto elem : declNode->Body()) {
            if (ir::AsClassElement(elem)->Key()->AsIdentifier()->Name() == name) {
                membersValues_.push_back(
                    ir::AsClassElement(elem)->Value()->AsNewClassInstanceExpression()->GetArguments()[1]);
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
