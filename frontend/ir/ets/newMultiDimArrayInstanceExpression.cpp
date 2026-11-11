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

#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/srcDump.h"
#include "ir/typeNode.h"
#include "newMultiDimArrayInstanceExpression.h"
#include "checker/checker.h"

#include "checker/ets/typeRelationContext.h"

namespace ark::es2panda::ir {
void NewMultiDimArrayInstanceExpression::TransformChildren(const NodeTransformer &cb,
                                                           std::string_view const transformationName)
{
    if (auto *transformedNode = cb(typeReference_); typeReference_ != transformedNode) {
        typeReference_->SetTransformedNode(transformationName, transformedNode);
        typeReference_ = static_cast<TypeNode *>(transformedNode);
    }

    for (auto *&dim : dimensions_) {
        if (auto *transformedNode = cb(dim); dim != transformedNode) {
            dim->SetTransformedNode(transformationName, transformedNode);
            dim = transformedNode->AsExpression();
        }
    }
}

void NewMultiDimArrayInstanceExpression::Iterate(const NodeTraverser &cb) const
{
    cb(typeReference_);
    for (auto *dim : dimensions_) {
        cb(dim);
    }
}

void NewMultiDimArrayInstanceExpression::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "NewMultiDimArrayInstanceExpression"},
                 {"typeReference", typeReference_},
                 {"dimensions", dimensions_}});
}

void NewMultiDimArrayInstanceExpression::Dump(ir::SrcDumper *dumper) const
{
    dumper->Add("new ");
    ES2PANDA_ASSERT(typeReference_);
    typeReference_->Dump(dumper);
    for (auto dim : dimensions_) {
        dumper->Add("[");
        dim->Dump(dumper);
        dumper->Add("]");
    }
}

void NewMultiDimArrayInstanceExpression::ClearPreferredType()
{
    SetPreferredType(nullptr);
    SetTsType(nullptr);
}

void NewMultiDimArrayInstanceExpression::CleanCheckInformation()
{
    SetPreferredType(nullptr);
    SetTsType(nullptr);
    for (auto *dim : dimensions_) {
        dim->CleanCheckInformation();
    }
}

NewMultiDimArrayInstanceExpression::NewMultiDimArrayInstanceExpression(NewMultiDimArrayInstanceExpression const &other,
                                                                       ArenaAllocator *const allocator)
    : Expression(static_cast<Expression const &>(other)),
      dimensions_(allocator->Adapter()),
      signature_(other.signature_)
{
    typeReference_ = other.typeReference_->Clone(allocator, this);

    for (auto *const dimension : other.dimensions_) {
        dimensions_.emplace_back(dimension->Clone(allocator, this)->AsExpression());
    }
}

NewMultiDimArrayInstanceExpression *NewMultiDimArrayInstanceExpression::Clone(ArenaAllocator *const allocator,
                                                                              AstNode *const parent)
{
    auto *const clone = allocator->New<NewMultiDimArrayInstanceExpression>(*this, allocator);
    ES2PANDA_ASSERT(clone);
    if (parent != nullptr) {
        clone->SetParent(parent);
    }
    clone->SetRange(Range());
    return clone;
}

void NewMultiDimArrayInstanceExpression::SetPreferredTypeBasedOnFuncParam(checker::Checker *checker,
                                                                          checker::Type *param,
                                                                          checker::TypeRelationFlag flags)
{
    // NOTE (mmartin): This needs a complete solution
    if (PreferredType() != nullptr) {
        return;
    }
    if (!param->IsArrayType()) {
        return;
    }
    checker::Type *elementType = param->AsArrayType();

    for (size_t i = 0; i < dimensions_.size(); i++) {
        if (!elementType->IsArrayType()) {
            return;
        }
        elementType = elementType->AsArrayType()->ElementType();
    }
    auto assignCtx = checker::AssignmentContext(checker->Relation(), typeReference_, typeReference_->GetType(checker),
                                                elementType, typeReference_->Start(), std::nullopt, flags);
    if (assignCtx.IsAssignable()) {
        SetPreferredType(param);
    }
}
}  // namespace ark::es2panda::ir
