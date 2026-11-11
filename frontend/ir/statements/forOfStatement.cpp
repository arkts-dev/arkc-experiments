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
#include "ir/ets/unionType.h"
#include "ir/srcDump.h"
#include "forOfStatement.h"
#include "checker/checker.h"

#include "checker/types/ets/tupleType.h"
#include "checker/types/ets/unionType.h"

namespace ark::es2panda::ir {

checker::Type *ForOfStatement::CreateUnionIteratorTypes(checker::Checker *checker, checker::UnionType *exprType)
{
    std::vector<checker::Type *> types {};

    for (checker::Type *&it : const_cast<ArenaVector<checker::Type *> &>(exprType->ConstituentTypes())) {
        if (it->IsStringType()) {
            types.emplace_back(checker->GlobalBuiltinStringType());
        } else if (it->IsObjectType()) {
            types.emplace_back(this->CheckIteratorMethodForObject(checker, it->AsObjectType()));
        } else if (it->IsArrayType()) {
            types.emplace_back(it->AsArrayType()->ElementType()->Clone(checker));
            types.back()->RemoveTypeFlag(checker::TypeFlag::CONSTANT);
        } else if (it->IsTupleType()) {
            types.emplace_back(checker->GlobalAnyType());
            it = it->AsTupleType()->GetWrapperType();
        } else {
            return checker->GlobalTypeError();
        }
    }

    return checker->CreateUnionType(std::move(types));
}

void ForOfStatement::TransformChildren(const NodeTransformer &cb, std::string_view transformationName)
{
    if (auto *transformedNode = cb(left_); left_ != transformedNode) {
        left_->SetTransformedNode(transformationName, transformedNode);
        left_ = transformedNode;
    }

    if (auto *transformedNode = cb(right_); right_ != transformedNode) {
        right_->SetTransformedNode(transformationName, transformedNode);
        right_ = transformedNode->AsExpression();
    }

    if (auto *transformedNode = cb(body_); body_ != transformedNode) {
        body_->SetTransformedNode(transformationName, transformedNode);
        body_ = transformedNode->AsStatement();
    }
}

void ForOfStatement::Iterate(const NodeTraverser &cb) const
{
    cb(left_);
    cb(right_);
    cb(body_);
}

void ForOfStatement::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "ForOfStatement"}, {"await", isAwait_}, {"left", left_}, {"right", right_}, {"body", body_}});
}

void ForOfStatement::Dump(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(left_ != nullptr);
    ES2PANDA_ASSERT(right_ != nullptr);
    dumper->Add("for ");
    if (isAwait_) {
        dumper->Add("await ");
    }
    dumper->Add("(");
    left_->Dump(dumper);
    dumper->Add(" of ");
    right_->Dump(dumper);
    dumper->Add(") {");
    if (body_ != nullptr) {
        dumper->IncrIndent();
        dumper->Endl();
        body_->Dump(dumper);
        dumper->DecrIndent();
        dumper->Endl();
    }
    dumper->Add("}");
}

ForOfStatement *ForOfStatement::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const left = left_ != nullptr ? left_->Clone(allocator, nullptr) : nullptr;
    auto *const right = right_ != nullptr ? right_->Clone(allocator, nullptr)->AsExpression() : nullptr;
    auto *const body = body_ != nullptr ? body_->Clone(allocator, nullptr)->AsStatement() : nullptr;
    auto *const clone = allocator->New<ForOfStatement>(left, right, body, isAwait_);
    ES2PANDA_ASSERT(clone != nullptr);

    if (left != nullptr) {
        left->SetParent(clone);
    }

    if (right != nullptr) {
        right->SetParent(clone);
    }

    if (body != nullptr) {
        body->SetParent(clone);
    }

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());
    return clone;
}

checker::Type *ForOfStatement::CheckIteratorMethodForObject(checker::Checker *checker, checker::ObjectType *sourceType)
{
    return checker->GetElementTypeOfIteratorMethod(sourceType, right_, true);
}

checker::Type *ForOfStatement::CheckIteratorMethod(checker::Checker *const checker)
{
    if (checker::Type *exprType = right_->Check(checker); exprType != nullptr) {
        if (exprType->IsObjectType()) {
            return CheckIteratorMethodForObject(checker, exprType->AsObjectType());
        }

        if (exprType->IsUnionType()) {
            return this->CreateUnionIteratorTypes(checker, exprType->AsUnionType());
        }
    }

    return checker->GlobalTypeError();
}
}  // namespace ark::es2panda::ir
