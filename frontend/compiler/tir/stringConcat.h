/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#ifndef ES2PANDA_COMPILER_TIR_STRING_CONCAT_H
#define ES2PANDA_COMPILER_TIR_STRING_CONCAT_H

#include "checker/types/type.h"
#include "ir/base/templateElement.h"
#include "ir/expressions/binaryExpression.h"
#include "ir/expressions/templateLiteral.h"

namespace ark::es2panda::tir {

inline bool IsStringAddition(ir::BinaryExpression const *expr)
{
    return expr->OperatorType() == lexer::TokenType::PUNCTUATOR_PLUS && expr->OperationType() != nullptr &&
           expr->OperationType()->IsStringType();
}

template <class Visitor>
bool VisitStringParts(ir::Expression const *expr, Visitor const &visit)
{
    if (expr->IsBinaryExpression()) {
        auto *binary = expr->AsBinaryExpression();
        ES2PANDA_ASSERT(IsStringAddition(binary));
        // A right-hand addition produces its own result before either
        // operand is converted. Only flatten the left side.
        auto *left = binary->Left();
        if (left->IsBinaryExpression() && IsStringAddition(left->AsBinaryExpression())) {
            return VisitStringParts(left, visit) && visit(binary->Right());
        }
        return visit(left) && visit(binary->Right());
    }

    auto *text = expr->AsTemplateLiteral();
    auto const &fragments = text->Quasis();
    auto const &values = text->Expressions();
    ES2PANDA_ASSERT(fragments.size() == values.size() + 1U || (fragments.empty() && values.empty()));
    for (size_t i = 0; i < fragments.size(); ++i) {
        if (!fragments[i]->Raw().Empty() && !visit(fragments[i])) {
            return false;
        }
        if (i < values.size() && !visit(values[i])) {
            return false;
        }
    }
    return true;
}

}  // namespace ark::es2panda::tir

#endif
