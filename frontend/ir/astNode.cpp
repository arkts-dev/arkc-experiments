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
#include "ir/astNodeHelpers.h"
#include "ir/ets/module.h"
#include "ir/expressions/binaryExpression.h"
#include "parser/program/program.h"

namespace ark::es2panda::ir {

AstSourceRange::AstSourceRange(const lexer::SourceRange &range) noexcept
{
    const auto &start = range.start;
    const auto &end = range.end;
    auto *file = start.Program();
    if (file == end.Program() && !start.HasExplicitLine() && !end.HasExplicitLine()) {
        if (file == nullptr && start.index == 0 && end.index == 0) {
            return;
        }
        if (file != nullptr && file->SourceBase() != 0 && start.index <= end.index &&
            end.index <= file->SourceCode().size() && end.index - start.index < WIDE) {
            offset_ = file->SourceBase() + static_cast<uint32_t>(start.index);
            length_ = static_cast<uint16_t>(end.index - start.index);
            return;
        }
    }
    offset_ = EHeap::Sources().SaveRange(range);
    length_ = WIDE;
}

AstNode::AstNode(AstNode const &other)
{
    auto otherHistoryNode = other.AsMutable();
    sourceOffset_ = otherHistoryNode->sourceOffset_;
    bitFields_ = otherHistoryNode->bitFields_;

    if (otherHistoryNode->variable_ != nullptr) {
        variable_ = otherHistoryNode->variable_;
    }
    // boxing_unboxing_flags_ {};  leave default value!
}

template <bool PREORDER>
void AstNode::TransformDescendants(const NodeTransformer &rewrite, const NodeTraverser &after)
{
    // Flat sequences of operators can produce arbitrarily deep left spines.
    // Enter those edges iteratively and use the parent links to return from them.
    auto *node = this;
    while (node->IsBinaryExpression() && node->AsBinaryExpression()->Left()->IsBinaryExpression()) {
        auto *binary = node->AsBinaryExpression();
        auto *left = binary->Left();
        ES2PANDA_ASSERT(left->Parent() == binary);
        if constexpr (PREORDER) {
            auto *replacement = rewrite(left)->AsExpression();
            if (replacement != left) {
                binary->SetLeft(replacement);
                replacement->SetOriginalNode(left);
            }
        }
        node = binary->Left();
    }

    AstNode *completed = nullptr;
    for (;;) {
        node->TransformChildren(NodeTransformer([&](AstNode *child) {
            if (child != completed) {
                if constexpr (PREORDER) {
                    child = node->TransformChild(child, rewrite);
                }
                child->TransformDescendants<PREORDER>(rewrite, after);
            }
            if constexpr (PREORDER) {
                after(child);
                return child;
            } else {
                return node->TransformChild(child, rewrite);
            }
        }));
        if (node == this) {
            return;
        }
        completed = node;
        node = node->Parent();
    }
}

template void AstNode::TransformDescendants<true>(const NodeTransformer &, const NodeTraverser &);
template void AstNode::TransformDescendants<false>(const NodeTransformer &, const NodeTraverser &);

bool AstNode::IsProgram() const
{
    if (!IsModule() || Parent() != nullptr) {
        return false;
    }
    const auto *program = AsModule()->Program();
    // Each indexed declaration is a separate script root in its provider.
    return program != nullptr &&
           (program->Ast() == this || (program->Declarations() != nullptr && AsModule()->IsScript()));
}

const parser::Program *EnclosingModule(const AstNode *node) noexcept
{
    if (node == nullptr) {
        return nullptr;
    }
    while (node->Parent() != nullptr) {
        node = node->Parent();
    }
    return node->IsProgram() ? node->AsModule()->Program() : nullptr;
}

lexer::SourcePosition DiagnosticPosition(const AstNode *node) noexcept
{
    auto pos = node->Start();
    if (pos.Program() == nullptr) {
        pos.SetProgram(EnclosingModule(node));
    }
    return pos;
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
