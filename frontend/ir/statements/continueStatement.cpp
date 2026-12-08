/**
 * Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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
#include "ir/expressions/identifier.h"
#include "ir/srcDump.h"
#include "ir/statements/continueStatement.h"
#include "ir/statements/labelledStatement.h"
#include "ir/statements/loopStatement.h"
#include "util/helpers.h"

namespace ark::es2panda::ir {
AstNode const *ContinueStatement::Target() const
{
    auto *destination = FindJumpDestination(this, Ident(), true);
    return destination != nullptr && destination->IsLabelledStatement()
               ? destination->AsLabelledStatement()->ContinueTarget()
               : destination;
}

void ContinueStatement::TransformChildren(const NodeTransformer &cb)
{
    if (ident_ != nullptr) {
        if (auto *transformedNode = cb(ident_); ident_ != transformedNode) {
            ident_->SetTransformedNode(transformedNode);
            ident_ = transformedNode->AsIdentifier();
        }
    }
}

void ContinueStatement::Iterate(const NodeTraverser &cb) const
{
    if (ident_ != nullptr) {
        cb(ident_);
    }
}

void ContinueStatement::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ContinueStatement"}, {"label", AstDumper::Nullish(ident_)}});
}

void ContinueStatement::Dump(ir::SrcDumper *dumper) const
{
    dumper->Add("continue");
    if (Ident() != nullptr) {
        dumper->Add(" ");
        Ident()->Dump(dumper);
    }
    dumper->Add(";");
}

ContinueStatement *ContinueStatement::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const ident = ident_ != nullptr ? ident_->Clone(allocator, nullptr) : nullptr;
    auto *const clone = util::NodeAllocator::ForceSetParent<ContinueStatement>(allocator, ident);
    ES2PANDA_ASSERT(clone != nullptr);

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());
    return clone;
}
}  // namespace ark::es2panda::ir
