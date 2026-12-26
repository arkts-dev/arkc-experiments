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
#include "ir/ets/module.h"
#include "ir/expression.h"
#include "parser/program/program.h"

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

bool AstNode::IsProgram() const
{
    if (!IsModule() || Parent() != nullptr) {
        return false;
    }
    const auto *program = AsModule()->Program();
    return program != nullptr && program->Ast() == this;
}

AstNode *AstNode::TransformChild(AstNode *child, const NodeTransformer &cb)
{
    auto *replacement = cb(child);
    if (replacement != child) {
        ES2PANDA_ASSERT(replacement != nullptr);
        if (child->Parent() == this) {
            child->SetParent(nullptr);
        }
        replacement->SetOriginalNode(child);
        replacement->SetParent(this);
    }
    return replacement;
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

}  // namespace ark::es2panda::ir
