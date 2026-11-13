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
#include "ir/expression.h"
#include "returnStatement.h"

#include "ir/astDump.h"
#include "ir/srcDump.h"

namespace ark::es2panda::ir {
void ReturnStatement::TransformChildren(const NodeTransformer &cb)
{
    if (argument_ != nullptr) {
        if (auto *transformedNode = cb(argument_); argument_ != transformedNode) {
            argument_->SetTransformedNode(transformedNode);
            argument_ = transformedNode->AsExpression();
        }
    }
}

void ReturnStatement::Iterate(const NodeTraverser &cb) const
{
    if (argument_ != nullptr) {
        cb(argument_);
    }
}

void ReturnStatement::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ReturnStatement"}, {"argument", AstDumper::Nullish(argument_)}});
}

void ReturnStatement::Dump(ir::SrcDumper *dumper) const
{
    dumper->Add("return");
    if (argument_ != nullptr) {
        dumper->Add(" ");
        argument_->Dump(dumper);
    }
    dumper->Add(";");
}

void ReturnStatement::SetArgument(Expression *arg)
{
    argument_ = arg;
    if (argument_ != nullptr) {
        argument_->SetParent(this);
    }
}

ReturnStatement *ReturnStatement::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    ir::ReturnStatement *clone = allocator->New<ir::ReturnStatement>();
    if (clone != nullptr) {
        clone->SetParent(parent);
        if (argument_ != nullptr) {
            clone->SetArgument(argument_->Clone(allocator, clone)->AsExpression());
        }
        clone->returnType_ = returnType_;
        clone->SetRange(Range());
    }
    return clone;
}
}  // namespace ark::es2panda::ir
