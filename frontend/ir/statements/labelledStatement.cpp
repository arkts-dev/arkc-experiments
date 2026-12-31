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
#include "util/helpers.h"

namespace ark::es2panda::ir {
static bool IsLoop(const AstNode *node)
{
    return node->IsDoWhileStatement() || node->IsWhileStatement() || node->IsForUpdateStatement() ||
           node->IsForOfStatement();
}

const Statement *LabelledStatement::ContinueTarget() const noexcept
{
    return IsLoop(body_) ? body_ : nullptr;
}

AstNode const *FindJumpDestination(AstNode const *source, Identifier const *label, bool continues)
{
    for (auto *parent = source->Parent(); parent != nullptr; parent = parent->Parent()) {
        if (label != nullptr) {
            if (parent->IsLabelledStatement() && parent->AsLabelledStatement()->Ident()->Name() == label->Name()) {
                return parent;
            }
        } else if (IsLoop(parent) || (!continues && parent->IsSwitchStatement())) {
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

LabelledStatement *LabelledStatement::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const ident = ident_->Clone(allocator, nullptr);
    auto *const body = body_->Clone(allocator, nullptr)->AsStatement();
    auto *const clone = util::NodeAllocator::ForceSetParent<LabelledStatement>(allocator, ident, body);

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());
    return clone;
}

}  // namespace ark::es2panda::ir
