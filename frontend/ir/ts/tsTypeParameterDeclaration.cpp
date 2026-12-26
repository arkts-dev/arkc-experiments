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
#include "tsTypeParameterDeclaration.h"

#include "ir/astDump.h"
#include "ir/srcDump.h"
#include "ir/ts/tsTypeParameter.h"

namespace ark::es2panda::ir {

void TSTypeParameterDeclaration::SetScope(varbinder::LocalScope *source)
{
    this->AsMutable<TSTypeParameterDeclaration>()->scope_ = source;
}

TSTypeParameterDeclaration *TSTypeParameterDeclaration::Clone(ArenaAllocator *allocator, AstNode *parent)
{
    ArenaVector<TSTypeParameter *> clonedParams(allocator->Adapter());
    clonedParams.reserve(Params().size());
    for (auto *param : Params()) {
        clonedParams.push_back(param->Clone(allocator, nullptr)->AsTSTypeParameter());
    }

    auto *clone = allocator->New<TSTypeParameterDeclaration>(std::move(clonedParams), RequiredParams());

    for (auto *param : clone->Params()) {
        param->SetParent(clone);
    }

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());
    return clone;
}

void TSTypeParameterDeclaration::TransformChildren(const NodeTransformer &cb)
{
    // A transform replaces its current slot only. The declaration's list
    // length and order are fixed at construction.
    for (auto *&param : VectorIterationGuard(params_)) {
        param = TransformChild(param, cb)->AsTSTypeParameter();
    }
}

void TSTypeParameterDeclaration::Iterate(const NodeTraverser &cb) const
{
    for (auto *it : VectorIterationGuard(Params())) {
        cb(it);
    }
}

void TSTypeParameterDeclaration::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "TSTypeParameterDeclaration"}, {"params", Params()}});
}

void TSTypeParameterDeclaration::Dump(ir::SrcDumper *dumper) const
{
    for (auto param : Params()) {
        param->Dump(dumper);
        if (param != Params().back()) {
            dumper->Add(", ");
        }
    }
}

}  // namespace ark::es2panda::ir
