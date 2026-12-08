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

#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/loopStatement.h"
#include "util/helpers.h"

#include <vector>

namespace ark::es2panda::ir {
AstNode const *FindJumpDestination(AstNode const *source, Identifier const *label, bool continues)
{
    for (auto *parent = source->Parent(); parent != nullptr; parent = parent->Parent()) {
        if (label != nullptr) {
            if (parent->IsLabelledStatement() && parent->AsLabelledStatement()->Ident()->Name() == label->Name()) {
                return parent;
            }
        } else if (parent->IsDoWhileStatement() || parent->IsWhileStatement() || parent->IsForUpdateStatement() ||
                   parent->IsForOfStatement() || (!continues && parent->IsSwitchStatement())) {
            return parent;
        }
    }
    return nullptr;
}

void LabelledStatement::TransformChildren(const NodeTransformer &cb)
{
    if (auto *transformedNode = cb(ident_); ident_ != transformedNode) {
        ident_->SetTransformedNode(transformedNode);
        ident_ = transformedNode->AsIdentifier();
    }

    if (auto *transformedNode = cb(body_); body_ != transformedNode) {
        body_->SetTransformedNode(transformedNode);
        body_ = transformedNode->AsStatement();
    }
}

void LabelledStatement::Iterate(const NodeTraverser &cb) const
{
    cb(ident_);
    cb(body_);
}

void LabelledStatement::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "LabelledStatement"}, {"label", ident_}, {"body", body_}});
}

void LabelledStatement::Dump(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(ident_ != nullptr);
    ident_->Dump(dumper);
    dumper->Add(":");
    dumper->Endl();
    body_->Dump(dumper);
}

// Cloning must preserve a lowered label's physical continuation without keeping
// a pointer into the original tree. The loop may be inside a generated wrapper,
// so rebinding the direct labelled body is insufficient. Follow the original
// target's child positions into the structurally identical cloned body; do not
// guess a continuation by searching for the first syntactic loop.
static LoopStatement const *CloneContinuation(Statement const *sourceBody, Statement *copyBody,
                                              LoopStatement const *target)
{
    if (target == nullptr) {
        return nullptr;
    }
    std::vector<size_t> positions;
    for (AstNode const *node = target; node != sourceBody; node = node->Parent()) {
        auto *parent = node->Parent();
        ES2PANDA_ASSERT(parent != nullptr);
        size_t position = 0;
        bool found = false;
        parent->Iterate([&](AstNode *child) {
            if (child == node) {
                found = true;
            } else if (!found) {
                ++position;
            }
        });
        ES2PANDA_ASSERT(found);
        positions.push_back(position);
    }
    AstNode *copy = copyBody;
    for (auto position = positions.rbegin(); position != positions.rend(); ++position) {
        AstNode *childCopy = nullptr;
        size_t index = 0;
        copy->Iterate([&](AstNode *child) {
            if (index++ == *position) {
                childCopy = child;
            }
        });
        ES2PANDA_ASSERT(childCopy != nullptr);
        copy = childCopy;
    }
    ES2PANDA_ASSERT(copy->Type() == target->Type());
    return static_cast<LoopStatement *>(copy->AsStatement());
}

LabelledStatement *LabelledStatement::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const ident = ident_->Clone(allocator, nullptr);
    auto *const body = body_->Clone(allocator, nullptr)->AsStatement();
    auto *const clone = util::NodeAllocator::ForceSetParent<LabelledStatement>(allocator, ident, body);

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetContinueTarget(CloneContinuation(body_, body, continueTarget_));
    clone->SetRange(Range());
    return clone;
}

}  // namespace ark::es2panda::ir
