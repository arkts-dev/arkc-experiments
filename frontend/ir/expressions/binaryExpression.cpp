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
#include "binaryExpression.h"

#include "compiler/core/codeGen.h"

namespace ark::es2panda::ir {
void BinaryExpression::TransformChildren(const NodeTransformer &cb)
{
    if (auto *transformedNode = cb(left_); left_ != transformedNode) {
        left_->SetTransformedNode(transformedNode);
        left_ = transformedNode->AsExpression();
    }

    if (auto *transformedNode = cb(right_); right_ != transformedNode) {
        right_->SetTransformedNode(transformedNode);
        right_ = transformedNode->AsExpression();
    }
}

void BinaryExpression::Iterate(const NodeTraverser &cb) const
{
    cb(left_);
    cb(right_);
}

void BinaryExpression::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", IsLogical() ? "LogicalExpression" : "BinaryExpression"},
                 {"operator", operator_},
                 {"left", left_},
                 {"right", right_}});
}

void BinaryExpression::Dump(ir::SrcDumper *dumper) const
{
    ES2PANDA_ASSERT(left_ != nullptr);
    ES2PANDA_ASSERT(right_ != nullptr);
    dumper->Add("((");
    left_->Dump(dumper);
    dumper->Add(") ");
    dumper->Add(TokenToString(operator_));
    dumper->Add(" (");
    right_->Dump(dumper);
    dumper->Add("))");
}

void BinaryExpression::CompileOperands(compiler::CodeGen *etsg, compiler::VReg lhs) const
{
    // Comparison lowering has already selected each primitive operand's
    // representation. Converting both to the operation type would round long.
    const bool converted = (IsEquality() || IsOrderedComparison()) && operationType_->IsPrimitiveType();
    const bool stringOrdering = IsOrderedComparison() && operationType_->IsStringType();
    auto convert = [this, etsg, converted, stringOrdering](const Expression *operand) {
        if (stringOrdering) {
            // String ordering invokes compareTo. Check each concrete String
            // slot as its operand is evaluated, just like an ordinary call.
            etsg->ApplyConversion(operand, operationType_);
        } else if (!converted) {
            etsg->ApplyConversionCast(operand, operationType_);
        }
    };
    etsg->Compile(left_);
    if (operator_ != lexer::TokenType::KEYW_INSTANCEOF) {
        convert(left_);
    }
    etsg->StoreAccumulator(left_, lhs);
    etsg->Compile(right_);
    convert(right_);
}

BinaryExpression *BinaryExpression::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const left = left_ != nullptr ? left_->Clone(allocator, nullptr)->AsExpression() : nullptr;
    auto *const right = right_ != nullptr ? right_->Clone(allocator, nullptr)->AsExpression() : nullptr;
    auto *const clone = allocator->New<BinaryExpression>(left, right, operator_);
    ES2PANDA_ASSERT(clone);
    clone->SetRange(Range());

    if (operationType_ != nullptr) {
        clone->SetOperationType(operationType_);
    }

    if (right != nullptr) {
        right->SetParent(clone);
    }

    if (left != nullptr) {
        left->SetParent(clone);
    }

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    return clone;
}

void BinaryExpression::CleanCheckInformation()
{
    SetVariable(nullptr);
    SetPreferredType(nullptr);
    SetTsType(nullptr);
    if (left_ != nullptr) {
        left_->CleanCheckInformation();
    }
    if (right_ != nullptr) {
        right_->CleanCheckInformation();
    }
}
}  // namespace ark::es2panda::ir
