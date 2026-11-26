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

#include "ir/astNode.h"
#include "ir/astNodeFlags.h"
#include "ir/expression.h"
#include "ir/typed.h"

namespace ark::es2panda::ir {

AstNode::AstNode(AstNode const &other)
{
    auto otherHistoryNode = other.AsMutable();
    range_ = otherHistoryNode->range_;
    bitFields_ = otherHistoryNode->bitFields_;

    if (otherHistoryNode->variable_ != nullptr) {
        variable_ = otherHistoryNode->variable_;
    }
    // boxing_unboxing_flags_ {};  leave default value!
}

bool AstNode::IsScopeBearer() const noexcept
{
    return false;
}

varbinder::Scope *AstNode::Scope() const noexcept
{
    ES2PANDA_UNREACHABLE();
}

void AstNode::ClearScope() noexcept
{
    ES2PANDA_UNREACHABLE();
}

AstNode *AstNode::Clone([[maybe_unused]] ArenaAllocator *const allocator, [[maybe_unused]] AstNode *const parent)
{
    ES2PANDA_UNREACHABLE();
}

void AstNode::SetOriginalNode(AstNode *originalNode) noexcept
{
    if (OriginalNode() != originalNode) {
        AsMutable()->originalNode_ = originalNode;
    }
}

AstNode *AstNode::OriginalNode() const noexcept
{
    return AsMutable()->originalNode_;
}

void AstNode::SetTransformedNode(AstNode *transformedNode)
{
    if (transformedNode != nullptr) {
        transformedNode->SetOriginalNode(this);
    }
}

void AstNode::CleanUp()
{
    SetVariable(nullptr);
    if (IsScopeBearer()) {
        ClearScope();
    }
    if (IsTyped()) {
        this->AsTyped()->SetTsType(nullptr);
        this->AsTyped()->SetPreferredType(nullptr);
    }
    if (IsExpression()) {
        AsExpression()->SetConditionValue(std::nullopt);
    }
}

// NOTE: For readonly parameter type
void AstNode::AddModifiers(ModifierFlags const flags) noexcept
{
    if (!All(Modifiers(), flags)) {
        FlagsField::Set(FlagsField::Decode(AsMutable()->bitFields_) | static_cast<uint64_t>(flags),
                        &(AsMutable()->bitFields_));

    }
}

void AstNode::ClearModifiers(ModifierFlags const flags) noexcept
{
    if (Any(Modifiers(), flags)) {
        FlagsField::Set(FlagsField::Decode(AsMutable()->bitFields_) & ~static_cast<uint64_t>(flags),
                        &(AsMutable()->bitFields_));

    }
}

void AstNode::CleanCheckInformation()
{
    if (!IsTyped()) {
        return;
    }

    if (IsOpaqueTypeNode()) {
        return;
    }

    RemoveAstNodeFlags(ir::AstNodeFlags::GENERATE_VALUE_OF);
    auto *node = AsTyped();

    if (node->PreferredType() != nullptr) {
        node->SetTsType(nullptr);
        node->SetPreferredType(nullptr);
    } else if (auto *tp = node->TsType(); tp == nullptr) {
        node->SetPreferredType(nullptr);
    } else if (ContainsTypeError(tp)) {
        node->SetTsType(nullptr);
        node->SetPreferredType(nullptr);
    } else {
        return;
    }
    if (IsExpression()) {
        AsExpression()->SetConditionValue(std::nullopt);
    }

    Iterate([&](auto *childNode) { childNode->CleanCheckInformation(); });
}

}  // namespace ark::es2panda::ir
