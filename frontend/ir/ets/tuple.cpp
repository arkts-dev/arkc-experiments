/**
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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
#include "tuple.h"

namespace ark::es2panda::ir {

void Tuple::TransformChildren(const NodeTransformer &cb)
{
    for (auto *&it : GetTupleTypeAnnotationsList()) {
        if (auto *transformedNode = cb(it); it != transformedNode) {
            it->SetTransformedNode(transformedNode);
            it = static_cast<TypeNode *>(transformedNode);
        }
    }

    TransformAnnotations(cb);
}

void Tuple::Iterate(const NodeTraverser &cb) const
{
    for (auto *const it : GetTupleTypeAnnotationsList()) {
        cb(it);
    }

    IterateAnnotations(cb);
}

void Tuple::Dump(ir::AstDumper *const dumper) const
{
    dumper->Add({{"type", "Tuple"},
                 {"types", AstDumper::Optional(typeAnnotationList_)},
                 {"readonly", AstDumper::Optional(HasAnyModifier(ModifierFlags::READONLY_PARAMETER))},
                 {"annotations", AstDumper::Optional(Annotations())}});
}

void Tuple::Dump(ir::SrcDumper *const dumper) const
{
    if (HasAnyModifier(ModifierFlags::READONLY_PARAMETER)) {
        dumper->Add("readonly ");
    }
    DumpAnnotations(dumper);
    dumper->Add("[");
    for (const auto *const typeAnnot : typeAnnotationList_) {
        typeAnnot->Dump(dumper);
        if (typeAnnot != typeAnnotationList_.back()) {
            dumper->Add(", ");
        }
    }
    dumper->Add("]");
}

Tuple *Tuple::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = allocator->New<Tuple>(allocator);
    ES2PANDA_ASSERT(clone != nullptr);

    clone->AddModifiers(Modifiers());

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    ArenaVector<TypeNode *> typeList(allocator->Adapter());
    for (auto *const type : typeAnnotationList_) {
        auto *const t = type->Clone(allocator, clone);
        typeList.push_back(t);
    }

    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }

    clone->SetTypeAnnotationsList(std::move(typeList));

    clone->SetRange(Range());
    return clone;
}

}  // namespace ark::es2panda::ir
