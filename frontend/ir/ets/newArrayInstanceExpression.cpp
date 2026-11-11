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
#include "ir/srcDump.h"
#include "ir/typeNode.h"
#include "newArrayInstanceExpression.h"

#include "checker/checker.h"
#include "checker/ets/typeRelationContext.h"

namespace ark::es2panda::ir {
void NewArrayInstanceExpression::TransformChildren(const NodeTransformer &cb, std::string_view const transformationName)
{
    if (auto *transformedNode = cb(typeReference_); typeReference_ != transformedNode) {
        typeReference_->SetTransformedNode(transformationName, transformedNode);
        typeReference_ = static_cast<TypeNode *>(transformedNode);
    }

    if (auto *transformedNode = cb(dimension_); dimension_ != transformedNode) {
        dimension_->SetTransformedNode(transformationName, transformedNode);
        dimension_ = transformedNode->AsExpression();
    }

    if (auto *transformedNode = cb(initializer_); initializer_ != transformedNode) {
        initializer_->SetTransformedNode(transformationName, transformedNode);
        initializer_ = transformedNode->AsExpression();
    }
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
    auto *const typeRef = typeReference_ != nullptr ? typeReference_->Clone(allocator, nullptr) : nullptr;
    auto *const dimension = dimension_ != nullptr ? dimension_->Clone(allocator, nullptr)->AsExpression() : nullptr;
    auto *const initializer =
        initializer_ != nullptr ? initializer_->Clone(allocator, nullptr)->AsExpression() : nullptr;
    auto *const clone = allocator->New<NewArrayInstanceExpression>(typeRef, dimension, initializer);
    ES2PANDA_ASSERT(clone);

    if (typeRef != nullptr) {
        typeRef->SetParent(clone);
    }

    if (dimension != nullptr) {
        dimension->SetParent(clone);
    }

    if (initializer != nullptr) {
        initializer->SetParent(clone);
    }

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->defaultConstructorSignature_ = defaultConstructorSignature_;
    clone->SetRange(Range());

    return clone;
}

void NewArrayInstanceExpression::ClearPreferredType()
{
    SetPreferredType(nullptr);
    SetTsType(nullptr);
}

void NewArrayInstanceExpression::CleanCheckInformation()
{
    SetPreferredType(nullptr);
    SetTsType(nullptr);
    if (dimension_ != nullptr) {
        dimension_->CleanCheckInformation();
    }
}

void NewArrayInstanceExpression::SetPreferredTypeBasedOnFuncParam(checker::Checker *checker, checker::Type *param,
                                                                  checker::TypeRelationFlag flags)
{
    // NOTE (mmartin): This needs a complete solution
    if (PreferredType() != nullptr) {
        return;
    }

    if (!param->IsArrayType()) {
        return;
    }

    auto *elementType = param->AsArrayType()->ElementType();

    auto assignCtx = checker::AssignmentContext(checker->Relation(), typeReference_, typeReference_->GetType(checker),
                                                elementType, typeReference_->Start(), std::nullopt, flags);
    if (assignCtx.IsAssignable()) {
        SetPreferredType(param);
    }
}
}  // namespace ark::es2panda::ir
