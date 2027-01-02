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

#include "ir/ts/tsTypeParameterInstantiation.h"
#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/srcDump.h"
#include "genericInstantiatedNode.h"

namespace ark::es2panda::ir {

void GenericInstantiatedNode::TransformChildren(const NodeTransformer &cb)
{
    expression_ = cb(expression_)->AsExpression();
    ES2PANDA_ASSERT(expression_->IsIdentifier() || expression_->IsMemberExpression());
    typeParams_ = cb(typeParams_)->AsTSTypeParameterInstantiation();
}

void GenericInstantiatedNode::Iterate(const NodeTraverser &cb) const
{
    cb(expression_);
    cb(typeParams_);
}

void GenericInstantiatedNode::Dump(ir::AstDumper *const dumper) const
{
    dumper->Add({{"type", "GenericInstantiatedNode"}, {"expression", expression_}, {"typeParams", typeParams_}});
}

void GenericInstantiatedNode::Dump(ir::SrcDumper *const dumper) const
{
    expression_->Dump(dumper);
    typeParams_->Dump(dumper);
}

GenericInstantiatedNode *GenericInstantiatedNode::Clone(ArenaAllocator *allocator, AstNode *parent)
{
    auto *const expressionClone =
        expression_ != nullptr ? expression_->Clone(allocator, nullptr)->AsExpression() : nullptr;
    auto *const typeParamsClone = typeParams_ != nullptr ? typeParams_->Clone(allocator, nullptr) : nullptr;
    auto *const clone = allocator->New<GenericInstantiatedNode>(expressionClone, typeParamsClone);
    ES2PANDA_ASSERT(clone);

    if (expressionClone != nullptr) {
        expressionClone->SetParent(clone);
    }

    if (typeParamsClone != nullptr) {
        typeParamsClone->SetParent(clone);
    }

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());
    return clone;
};

}  // namespace ark::es2panda::ir
