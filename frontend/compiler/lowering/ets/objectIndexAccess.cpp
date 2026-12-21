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

#include "checker/checker.h"
#include "compiler/lowering/util.h"
#include "ir/astNode.h"
#include "ir/expression.h"
#include "ir/expressions/literals/numberLiteral.h"
#include "ir/expressions/memberExpression.h"
#include "objectIndexAccess.h"

#include <cstddef>
#include <string>

namespace ark::es2panda::compiler {
ir::Expression *CreateTupleAccess(public_lib::Context *ctx, ir::Expression *receiver, size_t index)
{
    return ctx->parser->CreateFormattedExpression("@@E1.$" + std::to_string(index), receiver);
}

static ir::AstNode *LowerTupleAccess(public_lib::Context *ctx, ir::MemberExpression *memberExpression)
{
    auto *checker = ctx->GetChecker();
    auto index = memberExpression->Property()->AsNumberLiteral()->Number().GetInt();
    auto *loweringResult = CreateTupleAccess(ctx, memberExpression->Object(), index);
    loweringResult->SetParent(memberExpression->Parent());
    loweringResult->SetRange(memberExpression->Property()->Range());

    auto *const varbinder = checker->Binder();
    auto *scope = NearestScope(memberExpression->Parent());
    auto bscope = varbinder::LexicalScope<varbinder::Scope>::Enter(varbinder, scope);
    CheckLoweredNode(varbinder, checker, loweringResult);

    return loweringResult;
}

bool ObjectIndexLowering::PerformForProgram(parser::Program *program)
{
    auto isTupleAccess = [checker = Context()->GetChecker()](ir::MemberExpression *member) {
        if (member->Kind() != ir::MemberExpressionKind::ELEMENT_ACCESS) {
            return false;
        }
        // Prefer the checked receiver, including narrowed and generic tuple types.
        auto *type = member->ReceiverType();
        if (type == nullptr) {
            type = checker->GetMemberLookupType(member->Object()->TsType());
        }
        return type->IsTupleType();
    };

    program->Ast()->TransformChildrenRecursivelyPostorder(
        [ctx = Context(), &isTupleAccess](ir::AstNode *node) -> ir::AstNode * {
            if (node->IsMemberExpression() && isTupleAccess(node->AsMemberExpression())) {
                return LowerTupleAccess(ctx, node->AsMemberExpression());
            }
            return node;
        });
    return true;
}

}  // namespace ark::es2panda::compiler
