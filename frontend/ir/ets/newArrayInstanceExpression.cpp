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

#include "ir/ets/newArrayInstanceExpression.h"

#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/srcDump.h"
#include "ir/typeNode.h"
#include "util/nodeAllocator.h"

namespace ark::es2panda::ir {
void NewArrayInstanceExpression::TransformChildren(const NodeTransformer &cb)
{
    typeReference_ = cb(typeReference_)->AsExpression()->AsTypeNode();
    dimension_ = cb(dimension_)->AsExpression();
    initializer_ = cb(initializer_)->AsExpression();
}

void NewArrayInstanceExpression::Iterate(const NodeTraverser &cb) const
{
    cb(typeReference_);
    cb(dimension_);
    cb(initializer_);
}

void NewArrayInstanceExpression::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "NewArrayInstanceExpression"},
                 {"typeReference", typeReference_},
                 {"dimension", dimension_},
                 {"initializer", initializer_}});
}

void NewArrayInstanceExpression::Dump(ir::SrcDumper *dumper) const
{
    dumper->Add("new ");
    ES2PANDA_ASSERT(typeReference_);
    typeReference_->Dump(dumper);
    ES2PANDA_ASSERT(dimension_);
    dumper->Add("[");
    dimension_->Dump(dumper);
    dumper->Add("]");
    dumper->Add("(");
    initializer_->Dump(dumper);
    dumper->Add(")");
}

NewArrayInstanceExpression *NewArrayInstanceExpression::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = util::NodeAllocator::Alloc<NewArrayInstanceExpression>(
        allocator, typeReference_->Clone(allocator, nullptr), dimension_->Clone(allocator, nullptr)->AsExpression(),
        initializer_->Clone(allocator, nullptr)->AsExpression());
    ES2PANDA_ASSERT(clone);
    clone->SetParent(parent);
    clone->SetRange(Range());

    return clone;
}

}  // namespace ark::es2panda::ir
