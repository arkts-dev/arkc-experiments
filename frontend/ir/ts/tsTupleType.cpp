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

#include "tsTupleType.h"
#include "checker/ETSchecker.h"

#include "compiler/core/ETSGen.h"
#include "compiler/core/pandagen.h"
#include "util/helpers.h"
#include "varbinder/scope.h"
#include "checker/types/ts/indexInfo.h"
#include "ir/astDump.h"
#include "ir/srcDump.h"
#include "ir/expressions/identifier.h"
#include "ir/ts/tsNamedTupleMember.h"

namespace ark::es2panda::ir {
void TSTupleType::TransformChildren(const NodeTransformer &cb, std::string_view const transformationName)
{
    for (auto *&it : VectorIterationGuard(elementTypes_)) {
        if (auto *transformedNode = cb(it); it != transformedNode) {
            it->SetTransformedNode(transformationName, transformedNode);
            it = static_cast<TypeNode *>(transformedNode);
        }
    }

    TransformAnnotations(cb, transformationName);
}

void TSTupleType::Iterate(const NodeTraverser &cb) const
{
    for (auto *it : VectorIterationGuard(elementTypes_)) {
        cb(it);
    }

    IterateAnnotations(cb);
}

void TSTupleType::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "TSTupleType"},
                 {"elementTypes", elementTypes_},
                 {"annotations", AstDumper::Optional(Annotations())}});
}

void TSTupleType::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);
    dumper->Add("TSTupleType");
}

void TSTupleType::Compile([[maybe_unused]] compiler::PandaGen *pg) const
{
    pg->GetAstCompiler()->Compile(this);
}

void TSTupleType::Compile(compiler::ETSGen *etsg) const
{
    etsg->GetAstCompiler()->Compile(this);
}

checker::VerifiedType TSTupleType::Check([[maybe_unused]] checker::ETSChecker *checker)
{
    return {this, checker->GetAnalyzer()->Check(this)};
}

TSTupleType *TSTupleType::Clone(ArenaAllocator *allocator, AstNode *parent)
{
    ArenaVector<TypeNode *> clonedElementTypes(allocator->Adapter());
    for (auto *elementType : elementTypes_) {
        clonedElementTypes.push_back(elementType->Clone(allocator, nullptr)->AsTypeNode());
    }

    auto *clone = allocator->New<TSTupleType>(std::move(clonedElementTypes), allocator);

    // Set parent relationships for cloned element types
    for (auto *elementType : clone->elementTypes_) {
        elementType->SetParent(clone);
    }

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());

    // Clone annotations if any
    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }

    return clone;
}
}  // namespace ark::es2panda::ir
