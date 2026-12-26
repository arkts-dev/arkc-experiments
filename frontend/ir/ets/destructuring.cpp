/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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
#include "ir/expression.h"
#include "ir/srcDump.h"
#include "destructuring.h"

namespace ark::es2panda::ir {

void Destructuring::TransformChildren(const NodeTransformer &cb)
{
    for (auto *&element : VectorIterationGuard(elements_)) {
        element = TransformChild(element, cb)->AsExpression();
    }
}

void Destructuring::Iterate(const NodeTraverser &cb) const
{
    for (auto *expr : VectorIterationGuard(elements_)) {
        cb(expr);
    }
}

void Destructuring::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "Destructuring"}, {"elements", Elements()}});
}

void Destructuring::Dump(ir::SrcDumper *dumper) const
{
    dumper->Add("[");
    for (auto *param : Elements()) {
        param->Dump(dumper);
        if (param != Elements().back()) {
            dumper->Add(", ");
        }
    }
    dumper->Add("]");
}

Destructuring *Destructuring::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    ArenaVector<Expression *> varList(allocator->Adapter());
    varList.reserve(Elements().size());

    for (auto *const param : Elements()) {
        varList.emplace_back(param->Clone(allocator, nullptr)->AsExpression());
    }

    auto *const clone = allocator->New<Destructuring>(std::move(varList));
    clone->SetRange(Range());

    for (auto *param : clone->Elements()) {
        param->SetParent(clone);
    }

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    return clone;
}
}  // namespace ark::es2panda::ir
