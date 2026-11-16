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

[[nodiscard]] bool StringEnumType::CheckBuiltInType(const Checker *checker, ObjectFlags flag) const noexcept
{
    if (enumType_ != nullptr) {
        return enumType_->AsObjectType()->HasObjectFlag(flag);
    }

    return checker->GlobalBuiltinStringType() != nullptr;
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
