/*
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
#include "ir/srcDump.h"
#include "ir/typeNode.h"
#include "unionType.h"

namespace ark::es2panda::ir {
void UnionType::TransformChildren(const NodeTransformer &cb)
{
    auto const &types = Types();
    for (size_t ix = 0; ix < types.size(); ix++) {
        if (auto *transformedNode = cb(types[ix]); types[ix] != transformedNode) {
            types[ix]->SetTransformedNode(transformedNode);
            SetValueTypes(static_cast<TypeNode *>(transformedNode), ix);
        }
    }

    TransformAnnotations(cb);
}

void UnionType::Iterate(const NodeTraverser &cb) const
{
    for (auto *it : VectorIterationGuard(Types())) {
        cb(it);
    }

    IterateAnnotations(cb);
}

void UnionType::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "UnionType"}, {"types", Types()}, {"annotations", AstDumper::Optional(Annotations())}});
}

void UnionType::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    dumper->Add("(");
    for (auto type : Types()) {
        type->Dump(dumper);
        if (type != Types().back()) {
            dumper->Add(" | ");
        }
    }
    dumper->Add(")");
}

UnionType *UnionType::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    ArenaVector<ir::TypeNode *> types(allocator->Adapter());
    for (auto *it : Types()) {
        auto *type = it->Clone(allocator, nullptr);
        types.push_back(type);
    }
    UnionType *const clone = allocator->New<ir::UnionType>(std::move(types), allocator);

    if (parent != nullptr) {
        clone->SetParent(parent);
    }
    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }
    clone->SetRange(Range());
    for (auto *it : clone->Types()) {
        it->SetParent(clone);
    }
    return clone;
}
}  // namespace ark::es2panda::ir
