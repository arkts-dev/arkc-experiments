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
#include "checker/checker.h"

#include "checker/types/ets/tupleType.h"

namespace ark::es2panda::ir {

void Tuple::TransformChildren(const NodeTransformer &cb, std::string_view const transformationName)
{
    for (auto *&it : GetTupleTypeAnnotationsList()) {
        if (auto *transformedNode = cb(it); it != transformedNode) {
            it->SetTransformedNode(transformationName, transformedNode);
            it = static_cast<TypeNode *>(transformedNode);
        }
    }

    TransformAnnotations(cb, transformationName);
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
                 {"annotations", AstDumper::Optional(Annotations())}});
}

void Tuple::Dump(ir::SrcDumper *const dumper) const
{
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





checker::Type *Tuple::GetHolderTypeForTuple(checker::Checker *const checker, ArenaVector<checker::Type *> &typeList)
{
    if (typeList.empty()) {
        return checker->GlobalObjectType();
    }

    const bool allElementsAreSame = std::all_of(typeList.begin(), typeList.end(), [&checker, &typeList](auto *element) {
        return checker->Relation()->IsIdenticalTo(typeList[0], element);
    });
    if (allElementsAreSame) {
        return typeList[0];
    }

    /* NOTE(gogabr): if we compute a union type, we'll lose smaller numeric types, so just return Object */
    return checker->GlobalAnyType();
}

checker::Type *Tuple::GetType(checker::Checker *const checker)
{
    if (TsType() != nullptr) {
        return TsType();
    }
    checker->CheckAnnotations(this);

    std::vector<checker::Type *> typeList {};

    bool isTypeError = false;
    for (auto *const typeAnnotation : GetTupleTypeAnnotationsList()) {
        auto checkedType = typeAnnotation->Check(checker);
        if (!isTypeError && checkedType->IsTypeError()) {
            isTypeError = true;
        }
        typeList.emplace_back(checkedType);
    }

    if (isTypeError) {
        return SetTsType(checker->GlobalTypeError());
    }

    return SetTsType(checker->CreateTupleType(std::move(typeList), IsReadonlyType()));
}

Tuple *Tuple::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = allocator->New<Tuple>(allocator, size_);
    ES2PANDA_ASSERT(clone != nullptr);

    clone->AddModifier(Modifiers());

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
