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
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/srcDump.h"
#include "ir/typeNode.h"
#include "tsTypeParameterInstantiation.h"

#include <algorithm>

namespace ark::es2panda::ir {
static Span<TypeNode *> AllocateSlots(size_t count)
{
    return count == 0 ? Span<TypeNode *> {} : Span<TypeNode *> {ArenaAllocator::New<TypeNode *[]>(count), count};
}

TSTypeParameterInstantiation::TSTypeParameterInstantiation(TypeArgumentView params)
    : Expression(AstNodeType::TS_TYPE_PARAMETER_INSTANTIATION), params_(AllocateSlots(params.size()))
{
    std::copy(params.begin(), params.end(), params_.begin());
}

TSTypeParameterInstantiation::TSTypeParameterInstantiation([[maybe_unused]] Tag const tag,
                                                           TSTypeParameterInstantiation const &other,
                                                           ArenaAllocator *const allocator)
    : Expression(static_cast<Expression const &>(other)), params_(AllocateSlots(other.params_.size()))
{
    for (size_t i = 0; i < params_.size(); ++i) {
        params_[i] = other.params_[i]->Clone(allocator, this);
    }
}

TSTypeParameterInstantiation *TSTypeParameterInstantiation::Clone(ArenaAllocator *const allocator,
                                                                  AstNode *const parent)
{
    auto *const clone = allocator->New<TSTypeParameterInstantiation>(Tag {}, *this, allocator);
    if (parent != nullptr) {
        clone->SetParent(parent);
    }
    clone->SetRange(range_.GetRange());
    return clone;
}

void TSTypeParameterInstantiation::TransformChildren(const NodeTransformer &cb)
{
    for (auto *&param : params_) {
        param = TransformChild(param, cb)->AsExpression()->AsTypeNode();
    }
}

void TSTypeParameterInstantiation::Iterate(const NodeTraverser &cb) const
{
    for (auto *it : params_) {
        cb(it);
    }
}

void TSTypeParameterInstantiation::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "TSTypeParameterInstantiation"}, {"params", params_}});
}

void TSTypeParameterInstantiation::Dump(ir::SrcDumper *dumper) const
{
    dumper->Add("<");
    for (size_t i = 0; i < params_.size(); ++i) {
        if (i != 0) {
            dumper->Add(", ");
        }
        params_[i]->Dump(dumper);
    }
    dumper->Add(">");
}

}  // namespace ark::es2panda::ir
